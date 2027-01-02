import argparse
from contextlib import redirect_stderr, redirect_stdout
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, patch

from reviewer_stream_fixture import review_stream
from tools import queue_replenishment as queue, run_ready as pilot
from tools import orchestrate as runner, read_ready as board, ready_selection as selector


ISSUE, PR = 14, 51
BRANCH = "agent/issue-14-20261231t000000z-a1b2"
SHA = "a" * 40
REQUEST = "queue-v1-14-20261231T000000Z-a1b2c3"
ROOT = f"repos/{board.REPOSITORY}"
PR_URL = f"https://github.com/{board.REPOSITORY}/pull/{PR}"


def option(name, value):
    return dict(issue_field_name=name, data_type="single_select", single_select_option={"name": value})


def issue_metadata(number):
    data = dict(type="Task", priority="High", workstreams=["Infrastructure"], prerequisites=[])
    return (
        dict(number=number, html_url=f"https://github.com/{board.REPOSITORY}/issues/{number}",
             title="Private title fixture", state="open", type={"name": "Task"}, assignees=[],
             labels=[{"name": "agent:developer"}], issue_dependencies_summary={"total_blocked_by": 0},
             body=f"Developer assignment v2\n\n```assignment-v2\n{json.dumps(data)}\n```\n\nApproved scope."),
        [option("Priority", "High"), option("Workstream", "Infrastructure")], [],
    )


def card(number, status, *, archived=False, repo=board.REPOSITORY):
    return dict(id=str(number), type="ISSUE", isArchived=archived,
                fieldValueByName=None if status is None else {"optionId": status},
                content={"number": number, "repository": {"nameWithOwner": repo}})


class SignalTests(unittest.TestCase):
    def setUp(self):
        temp = self.enterContext(tempfile.TemporaryDirectory())
        self.state = Path(temp) / "state.json"
        runner.write_state(self.state, issue=ISSUE, branch=BRANCH, development_worktree="/home/private",
                           **{queue.STATE_KEY: {"request_id": REQUEST}})
        self.pr = dict(number=PR, url=PR_URL, headRefOid=SHA, isCrossRepository=False)
        self.remote_pr = dict(number=PR, state="open", draft=False, merged=False, body=f"Closes #{ISSUE}",
                              user={"login": board.OWNER}, labels=[],
                              head=dict(repo={"full_name": board.REPOSITORY}, ref=BRANCH, sha=SHA),
                              base=dict(repo={"full_name": board.REPOSITORY}, ref="main"))
        self.comments = []
        self.events = []
        self.cards = [card(24, "Backlog"), card(21, "Ready"), card(ISSUE, "In Review"),
                      card(22, None), card(17, "Done", archived=True), card(19, "Ready", repo="else/where")]
        self.records = {n: issue_metadata(n) for n in (ISSUE, 17, 20, 21, 22, 24)}
        missing, fields, _ = self.records[22]
        missing.update(type=None, labels=[], issue_dependencies_summary={})
        fields[:] = [option("Workstream", "test-secret /home/private")]
        self.records[21][0]["labels"] = []
        self.records[17][0]["state"] = "closed"
        self.records[24][0]["issue_dependencies_summary"]["total_blocked_by"] = 2
        self.records[24][2].extend([
            dict(number=20, html_url=f"https://github.com/{board.REPOSITORY}/issues/20", state="open"),
            dict(number=17, html_url=f"https://github.com/{board.REPOSITORY}/issues/17",
                 state="closed", state_reason="completed"),
        ])
        self.native_links = {ISSUE}
        self.incomplete = False
        self.timeout_after_post = False
        self.invalid_label = False
        self.invalid_receipt = False
        self.stderr, self.stdout = io.StringIO(), io.StringIO()
        self.enterContext(redirect_stderr(self.stderr))
        self.enterContext(redirect_stdout(self.stdout))
        self.enterContext(patch.object(board, "gh_json", side_effect=self.github))
        self.enterContext(patch.object(board, "ready_issue", side_effect=self.records.__getitem__))
        self.enterContext(patch.object(board, "issue_comments", side_effect=lambda n: list(self.comments)))
        self.enterContext(patch.object(selector, "publication_exclusion", return_value=None))
        self.enterContext(patch.object(selector, "local_work", return_value={ISSUE: "run", 20: "retained"}))
        self.enterContext(patch.object(selector, "accepted_closure", return_value=None))

    def github(self, context, *args, **kwargs):
        self.events.append(context)
        if context == "Replenishment identity":
            return {"login": board.OWNER}
        if context == "Replenishment PR":
            return self.remote_pr
        if context == "Project #2":
            self.assertIn(f"query={board.COMPLETE_PROJECT_QUERY}", args)
            return [{"data": {"user": {"projectV2": {
                "field": {"options": [{"id": value, "name": value} for value in queue.STATUSES]},
                "items": {"totalCount": len(self.cards) + int(self.incomplete),
                          "pageInfo": {"hasNextPage": False}, "nodes": self.cards},
            }}}}]
        if context == "Open pull requests":
            links = [{"number": n, "repository": {"nameWithOwner": board.REPOSITORY}} for n in self.native_links]
            return {"data": {"repository": {"pullRequests": {"pageInfo": {"hasNextPage": False}, "nodes": [
                {"number": PR, "headRefName": BRANCH, "isDraft": False,
                 "closingIssuesReferences": {"nodes": links, "pageInfo": {"hasNextPage": False}}},
            ]}}}}
        if context.startswith("Linked pull requests for"):
            return {"data": {"repository": {"issue": {"closedByPullRequestsReferences": {"nodes": []}}}}}
        if context == "Apply Ready replenishment label":
            self.assertEqual(args, ("--method", "POST", f"{ROOT}/issues/{PR}/labels",
                                    "-f", "labels[]=queue:replenish"))
            if not self.invalid_label:
                self.remote_pr["labels"].append({"name": queue.LABEL})
            return self.remote_pr["labels"]
        if context == "Create Ready replenishment comment":
            self.assertIn({"name": queue.LABEL}, self.remote_pr["labels"])
            self.assertEqual(args[:4], ("--method", "POST", f"{ROOT}/issues/{PR}/comments", "-f"))
            self.assertIn("body_sha256", json.loads(self.state.read_text())[queue.STATE_KEY])
            comment = dict(id=99, user={"login": board.OWNER}, body=args[4].removeprefix("body="),
                           issue_url=f"https://api.github.com/{ROOT}/issues/{PR}")
            self.comments.append(comment)
            if self.timeout_after_post:
                raise board.ReadError("timeout after GitHub accepted write")
            return dict(comment, user={"login": "unexpected"}) if self.invalid_receipt else comment
        if context == "Read back Ready replenishment comment":
            self.assertEqual(args, (f"{ROOT}/issues/comments/99",))
            return self.comments[0]
        self.fail(f"Unexpected API call: {context}")

    def signal(self):
        queue.signal(self.state, ISSUE, self.pr, queue.PROJECT)

    def assert_no_write(self):
        self.assertNotIn("Apply Ready replenishment label", self.events)
        self.assertNotIn("Create Ready replenishment comment", self.events)

    def test_ordered_complete_signal_and_verified_receipt(self):
        self.signal()
        [comment] = self.comments
        lines = comment["body"].splitlines()
        self.assertEqual(len(lines), 4)
        self.assertEqual(lines[:2], [queue.HEADER, "```queue-replenish-v1"])
        self.assertEqual(lines[3], "```")
        self.assertNotRegex(comment["body"], r"/home/|test-secret|Private title fixture|Closes")
        payload = json.loads(lines[2])
        self.assertEqual((payload["request_id"], payload["project_number"], payload["repository"],
                          payload["issue_number"], payload["pr_number"], payload["eligible_ready"]),
                         (REQUEST, 2, board.REPOSITORY, ISSUE, PR, []))
        self.assertRegex(payload["captured_at"], r"^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ$")
        self.assertEqual(payload["board_order"], "native_project_position")
        self.assertEqual(payload["archived_issue_numbers"], [17])
        rows = payload["board_cards"]
        self.assertEqual([row["issue_number"] for row in rows], [24, 21, ISSUE, 22, 17])
        self.assertEqual(rows[0], dict(issue_number=24, status="Backlog", type="Task", priority="High",
                                      workstreams=["Infrastructure"], prerequisites=[17, 20],
                                      accepted_prerequisites=[17], open_pr=False,
                                      local_run_blocked=False, publication_pending=True))
        self.assertEqual(rows[2], dict(issue_number=ISSUE, status="In Review", type="Task", priority="High",
                                      workstreams=["Infrastructure"], prerequisites=[],
                                      accepted_prerequisites=[], open_pr=True,
                                      local_run_blocked=True, publication_pending=False))
        for field in ("status", "priority", "type", "workstreams", "prerequisites", "accepted_prerequisites"):
            self.assertIsNone(rows[3][field])
        self.assertEqual(self.events.count("Project #2"), 1)
        self.assertLess(self.events.index("Apply Ready replenishment label"),
                        self.events.index("Create Ready replenishment comment"))
        self.assertEqual(self.events[-1], "Read back Ready replenishment comment")
        self.assertEqual(json.loads(self.state.read_text())[queue.STATE_KEY]["comment_id"], 99)
        self.signal()
        self.assertEqual(len(self.comments), 1)

    def test_new_eligible_ready_suppresses_signal(self):
        self.records[21] = issue_metadata(21)
        self.signal()
        self.assert_no_write()
        self.assertIn("eligible work is available", self.stdout.getvalue())

    def test_incomplete_or_failed_board_read_suppresses_signal(self):
        self.incomplete = True
        self.signal()
        with patch.object(board, "project_pages", side_effect=board.ReadError("failed API")):
            self.signal()
        with patch.object(selector, "select", side_effect=selector.SelectionError("failed selection")):
            self.incomplete = False
            self.signal()
        self.assert_no_write()
        self.assertIn("complete live board", self.stderr.getvalue())

    def test_rejects_wrong_author_fork_unlinked_stale_or_unavailable_pr(self):
        for change in ({"user": {"login": "another-user"}}, {"state": "closed"},
                       {"head": {"repo": {"full_name": "someone/fork"}}}):
            with self.subTest(change=change), patch.dict(self.remote_pr, change):
                self.signal()
                self.assert_no_write()
        self.native_links.clear()
        self.signal()
        self.assert_no_write()
        with patch.object(queue, "verified_pr", side_effect=board.ReadError("lookup failed")):
            self.signal()
        self.assert_no_write()

    def test_wrong_actor_or_unclaimed_card_suppresses_signal(self):
        with patch.object(board, "gh_json", return_value={"login": "another-user"}):
            self.signal()
        self.assert_no_write()
        self.cards[2] = card(ISSUE, "Backlog")
        self.signal()
        self.assert_no_write()

    def test_label_read_back_required_before_comment(self):
        self.invalid_label = True
        self.signal()
        self.assertIn("Apply Ready replenishment label", self.events)
        self.assertNotIn("Create Ready replenishment comment", self.events)
        self.assertIn("check owner label setup", self.stderr.getvalue())

    def test_label_without_comment_does_not_count_as_delivery(self):
        self.remote_pr["labels"] = [{"name": queue.LABEL}]
        self.signal()
        self.assertEqual(len(self.comments), 1)
        self.assertNotIn("Apply Ready replenishment label", self.events)

    def test_comment_uncertainty_never_reposts_even_with_empty_read_back(self):
        self.timeout_after_post = True
        self.signal()
        self.assertIn("comment receipt", self.stderr.getvalue())
        comment = self.comments.pop()
        self.signal()
        self.assertEqual(self.events.count("Create Ready replenishment comment"), 1)
        self.comments.append(comment)
        self.signal()
        self.assertEqual(self.events.count("Create Ready replenishment comment"), 1)
        request = json.loads(self.state.read_text())[queue.STATE_KEY]
        self.assertEqual((request["request_id"], request["comment_id"]), (REQUEST, 99))

    def test_wrong_comment_author_is_not_a_verified_receipt(self):
        self.invalid_receipt = True
        self.signal()
        self.assertNotIn("comment_id", json.loads(self.state.read_text())[queue.STATE_KEY])
        self.assertIn("comment receipt", self.stderr.getvalue())


class ClaimTests(unittest.TestCase):
    def test_only_single_eligible_at_claim_arms_the_hook(self):
        for eligible in ([ISSUE], [ISSUE, 21], [], board.ReadError("API failed")):
            with self.subTest(eligible=eligible), tempfile.TemporaryDirectory() as temp:
                project = Mock(spec=pilot.Project, number=2)
                project.status.side_effect = ["Ready", "In Progress", "In Progress"]
                project.post.return_value = {"id": 42, "created_at": "2026-12-31T12:00:00Z"}
                args = argparse.Namespace(issue=ISSUE, repo=str(Path(temp) / "repo"))
                recheck = Mock(return_value=selector.Selection([ISSUE], []))

                def execute(_args, *, claim, verify_status, before_review):
                    launch = claim(ISSUE)
                    self.assertIsInstance(launch, runner.ClaimLaunch)
                    self.assertEqual(launch.last_eligible, eligible == [ISSUE])
                    verify_status(ISSUE, "In Progress")
                    launch()
                    return 0

                selection = (Mock(side_effect=eligible) if isinstance(eligible, Exception)
                             else Mock(return_value=selector.Selection(eligible, [])))
                with (patch.object(board, "project_issues", return_value=("Board", "url", {"Ready": [ISSUE, 21]})),
                      redirect_stdout(io.StringIO()), redirect_stderr(io.StringIO())):
                    self.assertEqual(pilot.run_one(args, project, recheck, execute, replenish_selection=selection), 0)
                recheck.assert_called_once_with(ISSUE)
                project.post.assert_called_once_with(ISSUE, "In Progress")
                record = runner.claim_record_path(Path(temp) / ".repo-agent-runs", ISSUE)
                self.assertTrue(json.loads(record.read_text())["build_started_at"])

    def test_before_review_hook_requires_valid_pr_and_retains_id(self):
        for has_pr, armed in ((True, True), (True, False), (False, True)):
            with self.subTest(has_pr=has_pr, armed=armed), tempfile.TemporaryDirectory() as temp:
                repo = Path(temp) / "repo"
                repo.mkdir()
                args = argparse.Namespace(repo=str(repo), issue=ISSUE, model="openai/test", retry_blocked=False,
                                          dry_run=False, approve_issue=True, timeout_minutes=1)
                calls = []
                checkout = dict(number=PR, url=PR_URL, headRefOid=SHA)
                ir = Mock(side_effect=[checkout, checkout] if has_pr else runner.Blocked("no valid PR"))

                def agent(*_args, on_start=None, stderr_path=None):
                    if on_start is not None:
                        on_start()
                    calls.append("agent")
                    return review_stream("REVIEW_VERDICT: APPROVE")

                def hook(state, pr):
                    self.assertIs(pr, checkout)
                    request_id = json.loads(state.read_text())[queue.STATE_KEY]["request_id"]
                    self.assertRegex(request_id, rf"^queue-v1-{ISSUE}-\d{{8}}T\d{{6}}Z-[0-9a-f]{{6}}$")
                    calls.append("signal")

                with (patch.object(runner, "preflight", return_value={"title": "Assignment"}),
                      patch.object(runner, "run_cmd", return_value=SHA),
                      patch.object(runner, "verify_checkout"),
                      patch.object(runner, "verify_assignment"),
                      patch.object(runner, "run_agent", side_effect=agent),
                      patch.object(runner, "pr_details", ir),
                      patch.object(runner, "prepare_review_checks"),
                      patch.object(runner, "cleanup_worktrees", return_value=([], [])),
                      redirect_stdout(io.StringIO())):
                    if has_pr:
                        self.assertEqual(runner.orchestrate(args, claim=lambda _: runner.ClaimLaunch(lambda: calls.append("started"), armed),
                                                          before_review=hook), 0)
                        self.assertEqual(calls, ["started", "agent"] + (["signal"] if armed else []) + ["agent"])
                    else:
                        with self.assertRaisesRegex(runner.Blocked, "no valid PR"):
                            runner.orchestrate(args, claim=lambda _: runner.ClaimLaunch(lambda: calls.append("started"), armed),
                                                          before_review=hook)
                        self.assertEqual(calls, ["started", "agent"])
