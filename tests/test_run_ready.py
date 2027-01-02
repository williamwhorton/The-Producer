import argparse
import io
import json
import os
import select
import signal
import subprocess
import sys
from contextlib import redirect_stderr, redirect_stdout
from pathlib import Path
import tempfile
import threading
import unittest
from unittest.mock import Mock, call, patch

from reviewer_stream_fixture import response_stream, review_response, review_stream
from tools import run_ready as pilot
from tools.ready_selection import Selection


class PilotTests(unittest.TestCase):
    def setUp(self):
        self.enterContext(patch.object(pilot.runner, "verify_assignment"))
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name) / "The-Producer"
        self.run_home = self.repo.parent / ".The-Producer-agent-runs"
        self.project = Mock(spec=pilot.Project)
        self.project.number = 7
        self.project.post.return_value = {"id": 42, "created_at": "2026-12-31T12:00:00Z"}
        self.selection = Mock(side_effect=[Selection([14, 15], ["Next issue: #14"]),
                                          Selection([14], ["Next issue: #14"])])
        self.execute = Mock(side_effect=self.fake_runner)
        self.identity = Mock(return_value={"login": pilot.board.OWNER})
        self.comments = []
        self.comment_failure = None
        self.comment_response = {}
        self.board_read = Mock(return_value=("Board", "board-url", {"Ready": [14, 15]}))
        self.branch = "main"
        self.stdout, self.stderr = io.StringIO(), io.StringIO()

    def github(self, context, *args):
        if args == ("--method", "GET", "user"):
            return self.identity(context, *args)
        self.assertEqual(args[:3], ("--method", "POST", f"repos/{pilot.board.REPOSITORY}/issues/14/comments"))
        self.assertEqual(args[3], "-f")
        body = args[4].removeprefix("body=")
        self.comments.append(body)
        if self.comment_failure:
            raise self.comment_failure
        return {"id": 42, "user": {"login": pilot.board.OWNER}, "body": body,
                "issue_url": f"https://api.github.com/repos/{pilot.board.REPOSITORY}/issues/14",
                **self.comment_response}

    def fake_runner(self, args, *, claim, verify_status):
        self.assertEqual((args.model, args.approve_issue, args.retry_blocked),
                         ("openai/test", True, False))
        launch = claim(args.issue)
        verify_status(args.issue, "In Progress")
        launch()
        print("one fake Build + independent Reviewer")
        verify_status(args.issue, "In Review", pending="In Progress")
        return 0

    def run_cli(self, *args, number="7", with_signals=False):
        def git(argv, _repo):
            if argv == ["git", "branch", "--show-current"]:
                return self.branch
            if argv == ["git", "for-each-ref", "--format=%(refname:short)", "refs/heads/agent"]:
                return ""
            self.assertEqual(argv, ["git", "remote", "get-url", "origin"])
            return "https://github.com/" + pilot.board.REPOSITORY

        with (patch.dict(os.environ, {"PROJECT_NUMBER": number}),
              patch.object(pilot.Path, "cwd", return_value=self.repo),
              patch.object(pilot.runner, "registered_worktrees", return_value=[{"path": self.repo}]),
              patch.object(pilot.runner, "run_cmd", side_effect=git),
              patch.object(pilot.board, "project_issues", self.board_read),
              patch.object(pilot.board, "gh_json", side_effect=self.github),
              patch.object(pilot.selector, "select", self.selection),
              patch.object(pilot, "Project", return_value=self.project),
              patch.object(pilot.runner, "orchestrate", self.execute),
              redirect_stdout(self.stdout), redirect_stderr(self.stderr)):
            argv = list(args) if "--reconcile-claim" in args else ["--model", "openai/test", *args]
            if with_signals:
                with patch.object(pilot.sys, "argv", ["run_ready.py", *argv]):
                    return pilot.cli()
            return pilot.main(argv)

    def test_no_live_work_takes_lock_without_claim_or_dispatch(self):
        self.selection.side_effect = [Selection([], ["No eligible work."])]
        self.assertEqual(self.run_cli(), 0)
        self.assertIn("No eligible work.", self.stdout.getvalue())
        self.execute.assert_not_called()
        self.identity.assert_not_called()
        self.project.post.assert_not_called()
        self.assertTrue((self.run_home / "ready-pilot.lock").is_file())

    def test_empty_startup_with_replenishment_enabled_cannot_signal(self):
        self.selection.side_effect = [Selection([], ["No eligible work."])]
        with patch.object(pilot.queue, "signal") as signal:
            self.assertEqual(self.run_cli("--replenish-ready", number="2"), 0)
        signal.assert_not_called()
        self.execute.assert_not_called()
        self.project.post.assert_not_called()
        self.board_read.assert_called_once_with(2)

    def test_dry_run_has_no_writes_or_sessions(self):
        self.branch = "agent/issue-14"
        self.assertEqual(self.run_cli("--dry-run", "--expect-issue", "14"), 0)
        self.assertIn("would claim #14", self.stdout.getvalue())
        self.execute.assert_not_called()
        self.identity.assert_not_called()
        self.project.post.assert_not_called()
        self.assertFalse(self.run_home.exists())
        self.board_read.assert_called_once_with(7)

    def test_expected_issue_does_not_override_ranking(self):
        self.assertEqual(self.run_cli("--expect-issue", "15"), 1)
        self.execute.assert_not_called()
        self.project.post.assert_not_called()

    def test_one_issue_claim_verified_before_build_and_handoff(self):
        self.project.status.side_effect = ["Ready", "Ready", "In Progress",
                                           "In Progress", "In Progress", "In Review"]
        with patch.object(pilot.time, "sleep"):
            self.assertEqual(self.run_cli("--expect-issue", "14"), 0)
        self.execute.assert_called_once()
        self.project.post.assert_called_once_with(14, "In Progress")
        self.assertEqual([entry.args[0] for entry in self.selection.call_args_list], [[14, 15], [14]])
        out = self.stdout.getvalue()
        self.assertLess(out.index("is In Progress"), out.index("one fake Build"))
        self.assertLess(out.index("one fake Build"), out.index("is In Review"))

    def test_recheck_refusal_does_not_fall_through_to_second_issue(self):
        self.selection.side_effect = [Selection([14, 15], []), Selection([], ["WAIT #14: prerequisite open"])]
        self.assertEqual(self.run_cli(), 1)
        self.assertIn("WAIT #14", self.stderr.getvalue())
        self.assertNotIn("one fake Build", self.stdout.getvalue())
        self.project.post.assert_not_called()
        self.execute.assert_called_once()
        self.assertEqual(self.comments, [])

    def test_owner_withdrawal_before_claim_does_not_post(self):
        self.project.status.return_value = "Backlog"
        self.assertEqual(self.run_cli(), 1)
        self.assertIn("Backlog, not Ready", self.stderr.getvalue())
        self.project.post.assert_not_called()

    def test_withdrawal_or_error_after_claim_comment_stops_without_more_writes(self):
        for observed in ("Backlog", pilot.BoardError("Project API unavailable")):
            with self.subTest(observed=observed):
                path = pilot.runner.claim_record_path(self.run_home, 14)
                if path.exists():
                    path.rename(path.with_suffix(".fixture-history"))
                self.selection.side_effect = [Selection([14], []), Selection([14], [])]
                self.project.post.reset_mock()
                self.project.status.side_effect = ["Ready", observed]
                self.assertEqual(self.run_cli(), 1)
                self.project.post.assert_called_once_with(14, "In Progress")
                self.assertNotIn("one fake Build", self.stdout.getvalue())
                self.assertEqual(self.claim_record()["last_observed_status"],
                                 observed if isinstance(observed, str) else "Ready")
                self.assertIsNone(self.claim_record()["build_started_at"])

    def test_claim_transition_timeout_never_starts_build(self):
        self.project.status.return_value = "Ready"
        with patch.object(pilot.time, "monotonic", side_effect=[0, 0, 601]):
            self.assertEqual(self.run_cli(), 1)
        self.assertIn("stayed Ready", self.stderr.getvalue())
        self.assertNotIn("one fake Build", self.stdout.getvalue())
        self.assertIn("no confirmed Build start", self.stderr.getvalue())
        self.assertEqual(self.claim_record()["last_observed_status"], "Ready")
        self.assertIsNone(self.claim_record()["verified_at"])
        self.assertEqual(self.claim_record()["command"]["id"], 42)
        # The workflow changed the card after exit. Neither that change nor a
        # later Ready read clears the unresolved command in the local journal.
        self.project.status.return_value = "In Progress"
        self.check_reconciliation("Current native Project status: In Progress", "No confirmed Build start.")
        self.project.status.return_value = "Ready"
        self.selection.side_effect = [Selection([14], [])]
        self.assertEqual(self.run_cli(), 1)
        self.project.post.assert_called_once_with(14, "In Progress")
        self.assertIn("unresolved claim", self.stderr.getvalue())

    def claim_record(self):
        return json.loads(pilot.runner.claim_record_path(self.run_home, 14).read_text())

    def test_claim_delayed_past_legacy_deadline_starts_once(self):
        self.project.status.side_effect = ["Ready", "Ready", "Ready", "In Progress", "In Progress", "In Review"]
        with (patch.object(pilot.time, "monotonic", side_effect=[0, 0, 120, 123, 126, 127, 128, 129]),
              patch.object(pilot.time, "sleep")):
            self.assertEqual(self.run_cli(), 0)
        claim = self.claim_record()
        self.assertEqual(claim["command"]["id"], 42)
        self.assertTrue(claim["verified_at"])
        self.assertTrue(claim["build_started_at"])
        self.project.post.assert_called_once_with(14, "In Progress")
        self.assertEqual(self.stdout.getvalue().count("one fake Build"), 1)

    def test_claim_read_returning_in_progress_after_configured_window_stops(self):
        self.project.status.side_effect = ["Ready", "In Progress"]
        with patch.object(pilot.time, "monotonic", side_effect=[0, 0, 6]):
            self.assertEqual(self.run_cli("--claim-wait-seconds", "5"), 1)
        self.assertEqual(self.claim_record()["last_observed_status"], "In Progress")
        self.assertIsNone(self.claim_record()["verified_at"])
        self.assertIsNone(self.claim_record()["build_started_at"])
        self.assertIn("after the 5s verification window", self.stderr.getvalue())

    def test_claim_interrupted_during_comment_write_is_not_retried(self):
        self.project.status.return_value = "Ready"

        def interrupt(*_args):
            intent = self.claim_record()
            self.assertIsNone(intent["command"])
            self.assertEqual(intent["transition_from"], "Ready")
            signal.raise_signal(signal.SIGTERM)

        self.project.post.side_effect = interrupt
        self.assertEqual(self.run_cli(with_signals=True), 130)
        self.assertEqual(self.claim_record()["last_observed_status"], "Ready")
        self.assertIsNone(self.claim_record()["build_started_at"])
        self.assertIn("command write unconfirmed", self.stderr.getvalue())
        self.project.post.assert_called_once_with(14, "In Progress")

    def test_claim_post_api_timeout_stays_ambiguous(self):
        self.project.status.return_value = "Ready"
        self.project.post.side_effect = pilot.board.ReadError("POST timed out")
        self.assertEqual(self.run_cli(), 1)
        self.assertIsNone(self.claim_record()["command"])
        self.assertIsNone(self.claim_record()["build_started_at"])
        self.assertIn("POST timed out", self.claim_record()["stop_reason"])
        self.project.post.assert_called_once_with(14, "In Progress")

    def test_claim_with_superseding_command_before_build_stops(self):
        self.project.status.side_effect = ["Ready", "In Progress"]
        self.project.require_claim_command.side_effect = [
            None, pilot.BoardError("a competing owner command may supersede the claim"),
        ]
        self.assertEqual(self.run_cli(), 1)
        self.assertTrue(self.claim_record()["verified_at"])
        self.assertIsNone(self.claim_record()["build_started_at"])
        self.project.post.assert_called_once_with(14, "In Progress")

    def test_claim_reconciliation_reports_retained_work_and_open_pr(self):
        self.project.status.return_value = "In Progress"
        self.check_reconciliation("retained work", "existing local run issue-14", "#90",
                                  local={14: "existing local run issue-14"}, prs=[
                                      ({"number": 90, "headRefName": "agent/issue-14-test"}, set()),
                                  ])

    def test_claim_reconciliation_no_state_does_not_assume_abandonment(self):
        self.project.status.return_value = "In Progress"
        with (patch.object(pilot.selector, "local_work", return_value={}),
              patch.object(pilot.selector, "issue_pr_exclusion", return_value=None),
              patch.object(pilot.selector, "open_prs", return_value=[])):
            self.assertEqual(self.run_cli("--reconcile-claim", "14"), 0, self.stderr.getvalue())
        self.assertIn("whether Build started is unknown", self.stdout.getvalue())
        self.assertIn("Only the owner can confirm", self.stdout.getvalue())
        self.identity.assert_not_called()
        self.project.post.assert_not_called()
        self.execute.assert_not_called()
        self.assertFalse(self.run_home.exists())

    def check_reconciliation(self, *expected, local=None, prs=()):
        identity_calls = self.identity.call_count
        post_calls = self.project.post.call_count
        with (patch.object(pilot.selector, "local_work", return_value=local or {}),
              patch.object(pilot.selector, "issue_pr_exclusion", return_value=None),
              patch.object(pilot.selector, "open_prs", return_value=prs),
              patch.object(pilot.runner, "run_cmd", return_value=""),
              redirect_stdout(self.stdout)):
            self.assertEqual(pilot.reconcile_claim(self.repo, self.project, 14), 0)
        for text in expected:
            self.assertIn(text, self.stdout.getvalue())
        self.assertEqual(self.identity.call_count, identity_calls)
        self.assertEqual(self.project.post.call_count, post_calls)
        self.assertEqual(self.comments, [])

    def test_review_transition_lost_is_not_replayed(self):
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Progress"]
        with patch.object(pilot.time, "monotonic", side_effect=[0, 0, 0, 0, 0, 121]):
            self.assertEqual(self.run_cli(), 1)
        self.assertIn("stayed In Progress; expected In Review", self.stderr.getvalue())
        self.project.post.assert_called_once_with(14, "In Progress")

    def run_real_runner_offline(self, pr, verdict, *, board_error=None):
        self.repo.mkdir()
        args = argparse.Namespace(issue=14, repo=str(self.repo), model="openai/test",
                                  dry_run=False, approve_issue=True, retry_blocked=False,
                                  timeout_minutes=2)
        def agent_result(_argv, _cwd, transcript, _timeout, *, on_start=None, stderr_path=None):
            if on_start is not None:
                on_start()
            return ("Implemented" if transcript.name == "developer-0.log"
                    else review_stream(verdict))

        with (patch.object(pilot.runner, "preflight", return_value={"title": "Prototype"}),
              patch.object(pilot.runner, "run_cmd", return_value="a" * 40),
              patch.object(pilot.runner, "verify_checkout"),
              patch.object(pilot.runner, "prepare_review_checks"),
              patch.object(pilot.runner, "pr_details", side_effect=pr),
              patch.object(pilot.runner, "run_agent", side_effect=agent_result) as agent,
              patch.object(pilot.runner, "cleanup_worktrees") as cleanup,
              patch.object(pilot.board, "gh_json", side_effect=self.github),
              patch.object(pilot.time, "sleep"),
              redirect_stdout(self.stdout), redirect_stderr(self.stderr)):
            def run():
                return pilot.run_one(args, self.project, lambda n: Selection([n], []),
                                     pilot.runner.orchestrate)

            if board_error:
                with self.assertRaisesRegex(pilot.BoardError, board_error):
                    run()
            else:
                self.assertEqual(run(), 1)
            self.assertEqual([entry.args[2].name for entry in agent.call_args_list],
                             ["developer-0.log", "review-0.log"])
            cleanup.assert_not_called()
        return json.loads((self.run_home / "issue-14/state.json").read_text())

    def test_handoff_rechecks_pr_head_after_the_board_wait(self):
        pr = {"number": 90, "url": "https://github.com/williamwhorton/The-Producer/pull/90",
              "headRefOid": "a" * 40}
        statuses = iter(["Ready", "In Progress", "In Progress", "In Progress",
                         "In Review", "In Review"])

        def status(issue):
            current = next(statuses)
            if current == "In Review":
                pr["headRefOid"] = "b" * 40
            return current

        self.project.status.side_effect = status
        state = self.run_real_runner_offline(lambda *_: dict(pr), "APPROVE")
        self.assertEqual((state["phase"], state["head_sha"]), ("blocked", "a" * 40))
        self.assertIn("verdict is stale", state["reason"])
        self.assertNotIn("READY FOR YOUR ACCEPTANCE", self.stdout.getvalue())
        self.project.post.assert_called_once_with(14, "In Progress")
        body, = self.comments
        self.assertIn("Project status preserved: **In Review**", body)
        self.assertIn("verdict", state["reason"])
        self.assertIn(pr["url"], body)
        self.assertIn("**Host runner failure — reviewing**", body)

    def test_withdrawn_card_stops_correction_without_another_status_write(self):
        pr = {"number": 90, "url": "https://github.com/williamwhorton/The-Producer/pull/90",
              "headRefOid": "a" * 40}
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "Backlog"]

        state = self.run_real_runner_offline(lambda *_: dict(pr), "REQUEST_CHANGES",
                                             board_error="Backlog, not In Review")
        self.assertEqual(state["phase"], "blocked")
        self.assertIn("Backlog, not In Review", state["reason"])
        self.project.post.assert_called_once_with(14, "In Progress")

    def test_failed_runner_marks_blocked_only_while_still_in_progress(self):
        def fail(args, *, claim, verify_status):
            claim(args.issue)()
            raise pilot.runner.Blocked("Build permission denied")

        self.execute.side_effect = fail
        for status, expected in [("In Progress", [call(14, "In Progress"), call(14, "Blocked")]),
                                 ("In Review", [call(14, "In Progress")]),
                                 ("Backlog", [call(14, "In Progress")]),
                                 (pilot.BoardError("API failed"), [call(14, "In Progress")])]:
            with self.subTest(status=status):
                self.comments.clear()
                self.selection.side_effect = [Selection([14], []), Selection([14], [])]
                self.project.post.reset_mock()
                self.project.status.side_effect = ["Ready", "In Progress", status, "In Progress", "Blocked"]
                self.assertEqual(self.run_cli(), 1)
                self.assertEqual(self.project.post.call_args_list, expected)
                self.assertIn("Build permission denied", self.stderr.getvalue())
                body, = self.comments
                self.assertNotIn("/status", body)
                if status == "In Progress":
                    self.assertIn("Verified Project status transition to **Blocked**", body)
                elif isinstance(status, pilot.BoardError):
                    self.assertIn("current status could not be verified", body)
                else:
                    self.assertIn(f"Project status preserved: **{status}**", body)

    def test_unverified_blocked_transition_does_not_claim_success(self):
        def fail(args, *, claim, verify_status):
            claim(args.issue)()
            raise pilot.runner.Blocked("ChatGPT usage limit reached.")

        self.execute.side_effect = fail
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Progress", "Backlog"]
        self.assertEqual(self.run_cli(), 1)
        self.assertEqual(self.project.post.call_args_list, [call(14, "In Progress"), call(14, "Blocked")])
        body, = self.comments
        self.assertIn("ChatGPT usage limit reached.", body)
        self.assertIn("transition to Blocked could not be verified", body)
        self.assertNotIn("Verified Project status transition", body)

    def test_comment_failure_reports_both_failures_without_retry_or_extra_status_write(self):
        def fail(args, *, claim, verify_status):
            claim(args.issue)()
            raise pilot.runner.Blocked("ChatGPT usage limit reached.")

        self.execute.side_effect = fail
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Progress", "Blocked"]
        self.comment_failure = pilot.board.ReadError("creation timed out")
        self.assertEqual(self.run_cli(), 1)
        self.assertEqual(len(self.comments), 1)
        self.execute.assert_called_once()
        self.assertEqual(self.project.post.call_args_list, [call(14, "In Progress"), call(14, "Blocked")])
        self.assertIn("ChatGPT usage limit reached.", self.stderr.getvalue())
        self.assertIn("could not publish or verify the blocker comment: creation timed out", self.stderr.getvalue())

    def test_api_and_non_owner_auth_fail_without_dispatch(self):
        self.selection.side_effect = pilot.board.ReadError("GitHub authentication failed")
        self.assertEqual(self.run_cli("--dry-run"), 1)
        self.assertIn("authentication failed", self.stderr.getvalue())
        self.selection.side_effect = [Selection([14], [])]
        self.identity.return_value = {"login": "non-owner"}
        self.assertEqual(self.run_cli(), 1)
        self.assertIn("require gh authentication as", self.stderr.getvalue())
        self.execute.assert_not_called()
        self.project.post.assert_not_called()

    def test_configuration_fails_before_api(self):
        with self.assertRaises(SystemExit) as failure:
            self.run_cli(number="")
        self.assertEqual(failure.exception.code, 2)
        self.selection.assert_not_called()
        self.execute.assert_not_called()

    def test_lock_contention_and_unfinished_run_refuse_dispatch(self):
        with pilot.pilot_lock(self.run_home):
            self.assertEqual(self.run_cli(), 1)
        self.assertIn("holds the local lock", self.stderr.getvalue())
        entry = self.run_home / "issue-99"
        entry.mkdir()
        (entry / "state.json").write_text('{"phase": "developing"}')
        self.assertEqual(self.run_cli(), 1)
        self.assertIn("Active or unfinished run", self.stderr.getvalue())
        self.execute.assert_not_called()
        self.project.post.assert_not_called()

    def test_continuous_refreshes_independent_work_then_waits_for_human_merge(self):
        merged = False
        self.board_read.side_effect = [
            ("Board", "board-url", {"Ready": numbers})
            for numbers in ([14, 15, 16], [15, 16], [16], [16], [])
        ]

        def select(numbers, *_):
            if numbers == [16] and not merged:
                return Selection([], ["WAIT #16: prerequisite #14 has not been accepted"])
            return Selection([n for n in numbers if n != 16 or merged], ["Selection snapshot"])

        def idle(seconds):
            nonlocal merged
            self.assertEqual(seconds, 1)
            with self.assertRaisesRegex(pilot.runner.Blocked, "holds the local lock"):
                with pilot.pilot_lock(self.run_home):
                    self.fail("overlapping Ready run acquired the lock")
            if merged:
                raise KeyboardInterrupt
            self.assertEqual([c.args[0].issue for c in self.execute.call_args_list], [14, 15])
            merged = True

        self.selection.side_effect = select
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Review"] * 3
        with (patch.object(pilot.time, "sleep", side_effect=idle) as sleep,
              patch.object(pilot, "pilot_lock", wraps=pilot.pilot_lock) as lock,
              patch.object(pilot, "refuse_active_work", wraps=pilot.refuse_active_work) as active):
            self.assertEqual(self.run_cli("--continuous", "--poll-seconds", "1"), 130)
            self.assertEqual(lock.call_count, 3)  # one session plus the two refused probes
            self.assertEqual(active.call_count, 5)
            self.assertEqual(sleep.call_count, 2)
        self.assertEqual([c.args[0].issue for c in self.execute.call_args_list], [14, 15, 16])
        self.assertEqual(self.board_read.call_count, 5)
        self.assertIn("WAIT #16", self.stdout.getvalue())
        with pilot.pilot_lock(self.run_home):
            pass  # Released on interrupt.

    def install_unable_to_verify_fixture(self, *, reviewer=None,
                                         handoff_head=None, active_run=False, fail_state=False):
        """Run the real orchestrator and queue loop with stubbed external operations."""
        self.repo.mkdir()
        self.sha = "a" * 40
        self.state_dir = self.run_home / "issue-14"
        orchestrate = pilot.runner.orchestrate
        self.agent_logs = []
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Review", "In Review"]

        def pr_details(branch, issue, repo):
            self.assertEqual(issue, 14)
            self.assertEqual(repo, self.repo)
            return {"number": 90, "url": f"https://github.com/{pilot.board.REPOSITORY}/pull/90",
                    "headRefName": branch, "isCrossRepository": False,
                    "headRefOid": handoff_head if self.comments and handoff_head else self.sha}

        def execute(args, **callbacks):
            if args.issue != 14:
                return self.fake_runner(args, **callbacks)

            def command(argv, cwd, **kwargs):
                if argv[:3] == ["git", "worktree", "add"]:
                    Path(argv[-2]).mkdir()
                return self.sha

            def agent(argv, cwd, transcript, timeout, *, on_start=None, stderr_path=None):
                if on_start is not None:
                    on_start()
                text = "Implemented"
                if transcript.name == "review-0.log":
                    text = reviewer if reviewer is not None else review_stream("UNABLE_TO_VERIFY")
                transcript.write_text(text)
                self.agent_logs.append(transcript)
                if transcript.name == "review-0.log" and active_run:
                    other = self.run_home / "issue-99"
                    other.mkdir()
                    (other / "state.json").write_text('{"phase": "developing"}')
                return text

            write_state = pilot.runner.write_state

            def save_state(path, **fields):
                if fail_state and fields.get("phase") == "blocked":
                    raise OSError("state could not be saved")
                write_state(path, **fields)

            with (patch.object(pilot.runner, "preflight", return_value={"title": "Prototype"}),
                  patch.object(pilot.runner, "run_cmd", side_effect=command),
                  patch.object(pilot.runner, "verify_checkout"),
                  patch.object(pilot.runner, "prepare_review_checks"),
                  patch.object(pilot.runner, "write_state", side_effect=save_state),
                  patch.object(pilot.runner, "run_agent", side_effect=agent),
                  patch.object(pilot.runner, "cleanup_worktrees", side_effect=AssertionError("unexpected cleanup"))):
                return orchestrate(args, **callbacks)

        self.execute.side_effect = execute
        return self.enterContext(patch.object(pilot.runner, "pr_details", side_effect=pr_details))

    def assert_tabled_artifacts(self, *, isolated):
        state = json.loads((self.state_dir / "state.json").read_text())
        self.assertEqual((state["phase"], state["last_verdict"], state["head_sha"]),
                         ("blocked", "UNABLE_TO_VERIFY", self.sha))
        self.assertTrue(Path(state["development_worktree"]).is_dir())
        self.assertTrue(Path(state["review_worktree"]).is_dir())
        self.assertEqual([p.name for p in self.agent_logs], ["developer-0.log", "review-0.log"])
        self.assertEqual(self.agent_logs[1].read_text(), review_stream("UNABLE_TO_VERIFY"))
        self.assertEqual(state.get("owner_triage_comment_id"), 42 if isolated else None)
        body, = self.comments
        self.assertIn(state["pr"], body)
        self.assertIn("`issue-14/state.json`", body)
        self.assertIn("Project status preserved: **In Review**", body)
        self.assertNotIn("READY FOR YOUR ACCEPTANCE", self.stdout.getvalue())

    def test_unable_to_verify_continuous_selects_independent_work_and_idles_with_dependent_waiting(self):
        lookup = self.install_unable_to_verify_fixture()
        self.project.status.side_effect = [*self.project.status.side_effect,
                                           "Ready", "In Progress", "In Progress", "In Review"]
        self.board_read.side_effect = [
            ("Board", "board-url", {"Ready": numbers}) for numbers in ([14, 15, 16], [15, 16], [16])
        ]
        real_select = pilot.selector.select
        prerequisite = {"number": 14, "state": "open",
                        "html_url": f"https://github.com/{pilot.board.REPOSITORY}/issues/14"}

        def select(numbers, read_issue, read, read_comments):
            return real_select(numbers, lambda n: (
                {"number": n, "title": f"Work {n}"}, {}, [prerequisite] if n == 16 else [],
            ), read, read_comments)

        self.selection.side_effect = select
        with (patch.object(pilot.selector, "exclusion", return_value=None),
              patch.object(pilot.selector, "publication_exclusion", return_value=None),
              patch.object(pilot.selector, "native_option", return_value="High"),
              patch.object(pilot.selector, "open_prs", return_value=[]),
              patch.object(pilot.selector, "local_work", return_value={}),
              patch.object(pilot.selector, "issue_pr_exclusion", return_value=None),
              patch.object(pilot.time, "sleep", side_effect=KeyboardInterrupt) as idle):
            self.assertEqual(self.run_cli("--continuous", "--poll-seconds", "1"), 130)
        self.assert_tabled_artifacts(isolated=True)
        self.assertEqual(lookup.call_count, 3)
        idle.assert_called_once_with(1)
        self.assertEqual([c.args[0].issue for c in self.execute.call_args_list], [14, 15])
        self.assertEqual(self.project.post.call_args_list, [call(14, "In Progress"), call(15, "In Progress")])
        self.assertIn('WAIT #16 "Work 16": #14: prerequisite is open', self.stdout.getvalue())
        self.assertIn("Tabled #14", self.stdout.getvalue())
        self.assertIn("Idle:", self.stdout.getvalue())

    def test_unable_to_verify_single_exits_nonzero_with_owner_triage(self):
        lookup = self.install_unable_to_verify_fixture()
        self.assertEqual(self.run_cli(), 1)
        self.assert_tabled_artifacts(isolated=False)
        self.assertEqual(lookup.call_count, 2)
        self.board_read.assert_called_once_with(7)
        self.project.post.assert_called_once_with(14, "In Progress")

    def assert_unable_to_verify_stops_on_unverified_comment(self):
        self.install_unable_to_verify_fixture()
        self.assertEqual(self.run_cli("--continuous"), 1)
        self.board_read.assert_called_once_with(7)
        self.project.post.assert_called_once_with(14, "In Progress")
        self.assert_tabled_artifacts(isolated=False)
        self.assertNotIn("Tabled #14", self.stdout.getvalue())

    def test_unable_to_verify_stops_on_failed_comment(self):
        self.comment_failure = pilot.board.ReadError("creation failed")
        self.assert_unable_to_verify_stops_on_unverified_comment()

    def test_unable_to_verify_stops_on_missing_comment_id(self):
        self.comment_response = {"id": None}
        self.assert_unable_to_verify_stops_on_unverified_comment()

    def test_unable_to_verify_stops_on_stale_pr_after_comment(self):
        self.install_unable_to_verify_fixture(handoff_head="b" * 40)
        self.assertEqual(self.run_cli("--continuous"), 1)
        self.assert_tabled_artifacts(isolated=False)
        self.assertIn("verdict is stale", self.stderr.getvalue())
        self.board_read.assert_called_once_with(7)

    def test_unable_to_verify_stops_on_ambiguous_verdict(self):
        self.install_unable_to_verify_fixture(
            reviewer=response_stream(review_response("UNABLE_TO_VERIFY") + review_response("APPROVE")))
        self.assertEqual(self.run_cli("--continuous"), 1)
        self.board_read.assert_called_once_with(7)
        self.assertIn("Expected exactly one JSON object", self.stderr.getvalue())
        state = json.loads((self.state_dir / "state.json").read_text())
        self.assertNotIn("last_verdict", state)

    def test_unable_to_verify_stops_on_uncertain_card_after_comment(self):
        self.install_unable_to_verify_fixture()
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Review",
                                           pilot.BoardError("Project API unavailable")]
        self.assertEqual(self.run_cli("--continuous"), 1)
        self.assert_tabled_artifacts(isolated=False)
        self.project.post.assert_called_once_with(14, "In Progress")
        self.board_read.assert_called_once_with(7)

    def test_unable_to_verify_stops_if_local_run_is_still_active(self):
        self.install_unable_to_verify_fixture(active_run=True)
        self.assertEqual(self.run_cli("--continuous"), 1)
        self.assert_tabled_artifacts(isolated=False)
        self.assertIn("Active or unfinished run", self.stderr.getvalue())
        self.board_read.assert_called_once_with(7)

    def test_unable_to_verify_stops_if_terminal_state_write_fails(self):
        self.install_unable_to_verify_fixture(fail_state=True)
        self.assertEqual(self.run_cli("--continuous"), 1)
        self.assertIn("could not verify retained terminal review state", self.stderr.getvalue())
        self.board_read.assert_called_once_with(7)

    def test_continuous_stops_after_nonzero_runner_exit(self):
        def quota_failure(args, *, claim, verify_status):
            claim(args.issue)()
            return 9

        self.execute.side_effect = quota_failure
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Progress", "Blocked"]
        self.assertEqual(self.run_cli("--continuous"), 1)
        self.board_read.assert_called_once_with(7)
        self.execute.assert_called_once()
        self.assertEqual(self.project.post.call_args_list, [call(14, "In Progress"), call(14, "Blocked")])

    def test_continuous_stops_on_api_error_refreshing_after_handoff(self):
        self.board_read.side_effect = [self.board_read.return_value, pilot.board.ReadError("API unavailable")]
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Review"]
        self.assertEqual(self.run_cli("--continuous"), 1)
        self.assertIn("API unavailable", self.stderr.getvalue())
        self.execute.assert_called_once()
        self.project.post.assert_called_once_with(14, "In Progress")

    def run_cleanup_failure_after_verified_handoff(self, error, expected_exit):
        self.repo.mkdir()
        self.board_read.side_effect = [self.board_read.return_value,
                                       ("Board", "board-url", {"Ready": [15]})]
        self.selection.side_effect = [Selection([14, 15], []), Selection([14], []),
                                      Selection([15], [])]
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Review", "In Review"]
        state_path = self.run_home / "issue-14/state.json"
        sha = "a" * 40
        pr = {"number": 90, "url": "https://github.com/williamwhorton/The-Producer/pull/90",
              "headRefOid": sha}
        orchestrate = pilot.runner.orchestrate
        agent = Mock(side_effect=["Implemented", review_stream("APPROVE")])

        def command(argv, cwd, **kwargs):
            if argv[:3] == ["gh", "pr", "list"]:
                raise error
            self.assertEqual(argv[0], "git")
            return "" if "status" in argv else sha

        def execute(args, **callbacks):
            if args.issue != 14:
                self.fail(f"dispatched #{args.issue} after cleanup failure")

            def trees(_):
                state = json.loads(state_path.read_text())
                return [{"path": Path(state["development_worktree"]), "branch": state["branch"]}]

            with (patch.object(pilot.runner, "preflight", return_value={"title": "Prototype"}),
                  patch.object(pilot.runner, "run_cmd", side_effect=command),
                  patch.object(pilot.runner, "registered_worktrees", side_effect=trees),
                  patch.object(pilot.runner, "worktree_in_use", return_value=False),
                  patch.object(pilot.runner, "verify_checkout"),
                  patch.object(pilot.runner, "prepare_review_checks"),
                  patch.object(pilot.runner, "pr_details", return_value=pr),
                  patch.object(pilot.runner, "run_agent", agent)):
                return orchestrate(args, **callbacks)

        self.execute.side_effect = execute
        self.assertEqual(self.run_cli("--continuous"), expected_exit)
        self.execute.assert_called_once()
        self.assertEqual(agent.call_count, 2)
        self.board_read.assert_called_once_with(7)
        self.project.post.assert_called_once_with(14, "In Progress")
        state = json.loads(state_path.read_text())
        self.assertEqual((state["phase"], state["head_sha"]), ("ready_for_human_acceptance", sha))
        self.assertEqual(state["pr"], pr["url"])
        self.assertEqual(state["last_verdict"], "APPROVE")
        return state

    def test_continuous_stops_on_cleanup_api_error_after_verified_handoff(self):
        state = self.run_cleanup_failure_after_verified_handoff(
            pilot.runner.Blocked("gh failed: API unavailable during cleanup"), 1)
        self.assertIn("API unavailable during cleanup", state["cleanup_pending"][0])
        self.assertIn("API unavailable during cleanup", self.stderr.getvalue())

    def test_continuous_preserves_verified_handoff_if_cleanup_is_interrupted(self):
        self.run_cleanup_failure_after_verified_handoff(KeyboardInterrupt(), 130)

    def test_continuous_rechecks_new_unfinished_local_state_after_handoff(self):
        def execute(*args, **kwargs):
            result = self.fake_runner(*args, **kwargs)
            entry = self.run_home / "issue-99"
            entry.mkdir()
            (entry / "state.json").write_text('{"phase": "developing"}')
            return result

        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Review"]
        self.execute.side_effect = execute
        self.assertEqual(self.run_cli("--continuous"), 1)
        self.assertIn("Active or unfinished run", self.stderr.getvalue())
        self.board_read.assert_called_once_with(7)
        self.execute.assert_called_once()

    def test_continuous_idle_sigterm_exits_before_refresh(self):
        self.selection.side_effect = [Selection([], ["No eligible work."])]
        before = signal.getsignal(signal.SIGTERM)
        with patch.object(pilot.time, "sleep", side_effect=lambda _: signal.raise_signal(signal.SIGTERM)) as idle:
            self.assertEqual(self.run_cli("--continuous", with_signals=True), 130)
        idle.assert_called_once_with(60)
        self.assertIs(signal.getsignal(signal.SIGTERM), before)
        self.board_read.assert_called_once_with(7)
        self.execute.assert_not_called()
        self.project.post.assert_not_called()

    def test_idle_continuous_lock_refuses_default_live_empty_queue_but_not_preview(self):
        self.board_read.return_value = ("Board", "board-url", {"Ready": []})
        self.selection.side_effect = [Selection([], ["No eligible work."])] * 3

        def idle(_):
            self.assertEqual(self.run_cli(), 1)
            self.assertIn("holds the local lock", self.stderr.getvalue())
            self.assertEqual(self.run_cli("--dry-run"), 0)
            self.assertEqual(self.board_read.call_args_list, [call(7), call(7)])
            raise KeyboardInterrupt

        with patch.object(pilot.time, "sleep", side_effect=idle):
            self.assertEqual(self.run_cli("--continuous"), 130)
        self.identity.assert_called_once()
        self.execute.assert_not_called()
        self.project.status.assert_not_called()
        self.project.post.assert_not_called()

    def test_sigterm_during_agent_preparation_prevents_spawn(self):
        self.repo.mkdir()
        state_dir = self.run_home / "issue-14"
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress"]
        orchestrate = pilot.runner.orchestrate

        def prepare(_cwd):
            signal.raise_signal(signal.SIGTERM)

        def command(argv, _cwd, **_kwargs):
            if argv[:3] == ["git", "worktree", "add"]:
                Path(argv[5]).mkdir()

        def execute(args, **callbacks):
            with (patch.object(pilot.runner, "preflight", return_value={"title": "Prototype"}),
                  patch.object(pilot.runner, "run_cmd", side_effect=command),
                  patch.object(pilot.runner, "verify_checkout")):
                return orchestrate(args, **callbacks)

        self.execute.side_effect = execute
        with (patch.object(pilot.runner, "agent_environment", side_effect=prepare) as prep,
              patch.object(pilot.runner.subprocess, "Popen", side_effect=AssertionError("unexpected spawn")) as spawn,
              patch.object(pilot.runner, "cleanup_worktrees") as cleanup):
            code = self.run_cli("--continuous", with_signals=True)
        cleanup.assert_not_called()
        spawn.assert_not_called()
        self.assertEqual(code, 130)
        self.execute.assert_called_once()
        self.board_read.assert_called_once_with(7)
        self.assertEqual(self.project.status.call_count, 3)
        self.project.post.assert_called_once_with(14, "In Progress")
        state = json.loads((state_dir / "state.json").read_text())
        self.assertEqual(state["phase"], "blocked")
        self.assertIn("Inspect the Project card", state["reason"])
        self.assertNotIn("pr", state)
        dev = Path(state["development_worktree"])
        prep.assert_called_once_with(dev)
        self.assertTrue(dev.is_dir())
        self.assertTrue((state_dir / "developer-0.log").is_file())

        # Archive still refuses a surviving checkout, even after an empty PR lookup.
        with (patch.object(pilot.runner, "json_cmd", return_value=[]) as lookup,
              patch.object(pilot.runner, "registered_worktrees", return_value=[]),
              patch.object(pilot.runner, "cleanup_worktrees", return_value=(0, []))):
            with self.assertRaisesRegex(pilot.runner.Blocked, "Previous run worktree still exists"):
                pilot.runner.archive_blocked_run(self.repo, 14, state_dir)
            dev.rmdir()  # Stand-in checkout, after the owner has verified it is safe.
            archive = pilot.runner.archive_blocked_run(self.repo, 14, state_dir)
        self.assertIn(state["branch"], lookup.call_args.args[0])
        self.assertFalse(state_dir.exists())
        self.assertEqual(json.loads((archive / "state.json").read_text()), state)
        self.assertTrue((archive / "developer-0.log").is_file())

    def test_sigterm_during_agent_start_stops_the_child_and_session(self):
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "Blocked"]
        popen = subprocess.Popen
        children = []
        log = self.repo / "stand-in-agent.log"
        self.repo.mkdir()

        def start_and_interrupt(*args, **kwargs):
            process = popen(*args, **kwargs)
            children.append(process)
            signal.raise_signal(signal.SIGTERM)
            return process

        def execute(args, *, claim, verify_status):
            launch = claim(args.issue)
            pilot.runner.run_agent(
                [sys.executable, "-c", "import threading; threading.Event().wait()"],
                self.repo, log, 5, on_start=launch,
            )
            self.fail("interrupted agent returned normally")

        self.execute.side_effect = execute
        with patch.object(pilot.runner.subprocess, "Popen", side_effect=start_and_interrupt):
            self.assertEqual(self.run_cli("--continuous", with_signals=True), 130)
        self.assertEqual(len(children), 1)
        self.assertIsNotNone(children[0].poll())
        self.assertTrue(log.exists())
        self.assertIn("Agent stopped", self.stderr.getvalue())
        self.board_read.assert_called_once_with(7)
        self.project.post.assert_called_once_with(14, "In Progress")

    def run_with_descendant_holding_transcript(self, *, interrupt):
        self.repo.mkdir()
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress", "In Progress", "In Progress", "Blocked"]
        orchestrate = pilot.runner.orchestrate
        popen, join, killpg = subprocess.Popen, threading.Thread.join, os.killpg
        children, pumps = [], []
        script = ("import os, signal\n"
                  "if os.fork() == 0:\n"
                  "    signal.pause()\n"
                  "else:\n"
                  "    print('stand-in leader exiting', flush=True)\n")

        def spawn(_argv, **kwargs):
            child = popen([sys.executable, "-c", script], **kwargs)
            children.append(child)
            return child

        def drain(pump, *, timeout):
            if not pumps:
                pumps.append(pump)
                self.assertEqual(children[0].returncode, 0)
                self.assertTrue(pump.is_alive(), "descendant must still hold stdout after leader exit")
                if interrupt:
                    signal.raise_signal(signal.SIGTERM)
                return join(pump, timeout=0.01)  # Exercise expiry without the full production wait.
            return join(pump, timeout=timeout)

        def command(argv, _cwd, **_kwargs):
            if argv[:3] == ["git", "worktree", "add"]:
                Path(argv[5]).mkdir()

        def execute(args, **callbacks):
            with (patch.object(pilot.runner, "preflight", return_value={"title": "Prototype"}),
                  patch.object(pilot.runner, "run_cmd", side_effect=command),
                  patch.object(pilot.runner, "verify_checkout")):
                return orchestrate(args, **callbacks)

        self.execute.side_effect = execute
        try:
            with (patch.object(pilot.runner.subprocess, "Popen", side_effect=spawn),
                  patch.object(threading.Thread, "join", autospec=True, side_effect=drain),
                  patch.object(pilot.runner.os, "killpg", wraps=killpg) as shutdown,
                  patch.object(pilot.runner, "pr_details",
                               side_effect=pilot.runner.Blocked("No verified PR")) as pr):
                code = self.run_cli("--continuous", with_signals=True)
            self.assertEqual(shutdown.call_args_list, [call(children[0].pid, signal.SIGTERM),
                                                       call(children[0].pid, signal.SIGKILL)])
            self.assertFalse(pumps[0].is_alive(), "group shutdown must release the transcript pipe")
            self.assertTrue(children[0].stdout.closed)
        finally:
            # Do not leave a stand-in behind if the regression fails.
            if children and (not pumps or pumps[0].is_alive()):
                try:
                    killpg(children[0].pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                children[0].wait(timeout=5)
                if pumps:
                    join(pumps[0], timeout=2)
                children[0].stdout.close()

        self.assertEqual(code, 130 if interrupt else 1)
        self.execute.assert_called_once()
        self.board_read.assert_called_once_with(7)
        state_dir = self.run_home / "issue-14"
        state = json.loads((state_dir / "state.json").read_text())
        self.assertEqual(state["phase"], "blocked")
        self.assertTrue(Path(state["development_worktree"]).is_dir())
        self.assertIn("stand-in leader exiting", (state_dir / "developer-0.log").read_text())
        if interrupt:
            pr.assert_not_called()
            self.assertEqual(self.comments, [])
            self.assertIn("Inspect the Project card", state["reason"])
            self.project.post.assert_called_once_with(14, "In Progress")
        else:
            pr.assert_called_once()
            body, = self.comments
            self.assertIn("The OpenCode transcript did not finish draining", body)
            self.assertIn("transcript drain timed out", state["reason"])
            self.assertEqual(self.project.post.call_args_list, [call(14, "In Progress"), call(14, "Blocked")])

    def test_sigterm_during_transcript_drain_stops_group_and_session(self):
        self.run_with_descendant_holding_transcript(interrupt=True)

    def test_transcript_drain_expiry_stops_group_and_session(self):
        self.run_with_descendant_holding_transcript(interrupt=False)

    def test_first_sigterm_during_timeout_grace_kills_and_reaps_before_exit(self):
        self.repo.mkdir()
        self.project.status.side_effect = ["Ready", "In Progress", "In Progress"]
        orchestrate = pilot.runner.orchestrate
        popen, wait, killpg = subprocess.Popen, subprocess.Popen.wait, os.killpg
        children = []
        script = ("import signal\n"
                  "signal.signal(signal.SIGTERM, signal.SIG_IGN)\n"
                  "print('stand-in ignoring SIGTERM', flush=True)\n"
                  "while True: signal.pause()\n")

        def spawn(_argv, **kwargs):
            child = popen([sys.executable, "-c", script], **kwargs)
            children.append(child)
            # Wait for SIG_IGN to be installed before the runner starts timing out.
            self.assertTrue(select.select([child.stdout], [], [], 5)[0])
            return child

        def wait_with_stop(child, timeout=None):
            if timeout == 5:  # The first stop arrives inside the shutdown grace wait.
                signal.raise_signal(signal.SIGTERM)
            return wait(child, timeout=0.01 if timeout is not None else 5)

        def command(argv, _cwd, **_kwargs):
            if argv[:3] == ["git", "worktree", "add"]:
                Path(argv[5]).mkdir()

        def execute(args, **callbacks):
            with (patch.object(pilot.runner, "preflight", return_value={"title": "Prototype"}),
                  patch.object(pilot.runner, "run_cmd", side_effect=command),
                  patch.object(pilot.runner, "verify_checkout")):
                return orchestrate(args, **callbacks)

        self.execute.side_effect = execute
        try:
            with (patch.object(pilot.runner.subprocess, "Popen", side_effect=spawn),
                  patch.object(popen, "wait", autospec=True, side_effect=wait_with_stop) as waits,
                  patch.object(pilot.runner.os, "killpg", wraps=killpg) as shutdown,
                  patch.object(pilot.runner, "pr_details", side_effect=AssertionError("unexpected PR lookup")) as pr):
                code = self.run_cli("--continuous", with_signals=True)
            self.assertEqual(len(children), 1)
            child = children[0]
            self.assertEqual(shutdown.call_args_list, [call(child.pid, signal.SIGTERM),
                                                       call(child.pid, signal.SIGKILL)])
            self.assertEqual(waits.call_args_list, [call(child, timeout=3600), call(child, timeout=5), call(child)])
            self.assertEqual(child.returncode, -signal.SIGKILL)  # No poll/wait to reap it in the test.
            self.assertTrue(child.stdout.closed)
        finally:
            for child in children:
                if child.returncode is None:
                    child.kill()
                    wait(child, timeout=5)
                child.stdout.close()

        self.assertEqual(code, 130)
        self.execute.assert_called_once()
        self.board_read.assert_called_once_with(7)
        self.project.post.assert_called_once_with(14, "In Progress")
        pr.assert_not_called()
        state_dir = self.run_home / "issue-14"
        state = json.loads((state_dir / "state.json").read_text())
        self.assertEqual(state["phase"], "blocked")
        self.assertIn("Inspect the Project card", state["reason"])
        self.assertTrue(Path(state["development_worktree"]).is_dir())
        self.assertIn("stand-in ignoring SIGTERM", (state_dir / "developer-0.log").read_text())

    def test_continuous_rechecks_branch_after_idle(self):
        self.selection.side_effect = [Selection([], ["No eligible work."])]

        def change_branch(_):
            self.branch = "agent/issue-14"

        with patch.object(pilot.time, "sleep", side_effect=change_branch):
            self.assertEqual(self.run_cli("--continuous"), 1)
        self.assertIn("require the primary checkout on main; found agent/issue-14", self.stderr.getvalue())
        self.board_read.assert_called_once_with(7)
        self.execute.assert_not_called()

    def test_live_non_main_refused_before_board_or_active_process_checks(self):
        self.branch = "agent/issue-14"
        with patch.object(pilot, "refuse_active_work") as active:
            self.assertEqual(self.run_cli(), 1)
        self.assertIn("require the primary checkout on main", self.stderr.getvalue())
        self.board_read.assert_not_called()
        active.assert_not_called()

    def test_invalid_continuous_options_fail_before_board_reads(self):
        for args in (("--continuous", "--dry-run"), ("--continuous", "--expect-issue", "14"),
                     ("--poll-seconds", "1"), ("--continuous", "--poll-seconds", "0"),
                     ("--continuous", "--poll-seconds", "3601")):
            with self.subTest(args=args), self.assertRaises(SystemExit) as failure:
                self.run_cli(*args)
            self.assertEqual(failure.exception.code, 2)
        self.board_read.assert_not_called()
        self.execute.assert_not_called()

    def test_status_read_requires_one_unambiguous_card(self):
        project = pilot.Project(7)
        with patch.object(pilot.board, "project_issues", return_value=("Board", "url", {"In Progress": [14]})):
            self.assertEqual(project.status(14), "In Progress")
            with self.assertRaises(pilot.BoardError):
                project.status(15)
        with patch.object(pilot.board, "project_issues", return_value=("Board", "url",
                                                                      {"In Progress": [14], "Ready": [14]})):
            with self.assertRaises(pilot.BoardError):
                project.status(14)

    def test_status_write_uses_exact_existing_owner_command(self):
        body = "/status In Progress"
        comment = {"body": body, "user": {"login": pilot.board.OWNER}, "id": 42,
                   "created_at": "2026-12-31T12:00:00Z", "updated_at": "2026-12-31T12:00:00Z"}
        with patch.object(pilot.board, "gh_json", return_value=comment) as request:
            pilot.Project(7).post(14, "In Progress")
        self.assertEqual(request.call_args.args[1:],
                         ("--method", "POST", f"repos/{pilot.board.REPOSITORY}/issues/14/comments", "-f", f"body={body}"))

    def test_claim_command_must_still_exist_and_have_no_competing_owner_command(self):
        timestamp = "2026-12-31T12:00:00Z"
        command = {"id": 42, "created_at": timestamp}
        comment = {**command, "updated_at": timestamp, "body": "/status In Progress",
                   "user": {"login": pilot.board.OWNER}}
        competing = {**comment, "id": 43, "body": "/status Backlog"}
        project = pilot.Project(7)
        with patch.object(pilot.board, "issue_comments", return_value=[comment]):
            project.require_claim_command(14, command)
        for comments in ([], [{**comment, "body": "/status Ready"}], [comment, competing]):
            with self.subTest(comments=comments), patch.object(pilot.board, "issue_comments", return_value=comments):
                with self.assertRaises(pilot.BoardError):
                    project.require_claim_command(14, command)
