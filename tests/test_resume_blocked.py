import contextlib
import io
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import unittest
from unittest.mock import patch

from reviewer_stream_fixture import review_stream
from tools import resume_blocked as recovery


class RecoveryTests(unittest.TestCase):
    issue = 164
    branch = "agent/issue-164-retained"
    model = "openai/fixture#high"
    repo_url = f"https://github.com/{recovery.runner.REPOSITORY}"

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        root = Path(temp.name).resolve()
        self.repo = root / "The-Producer"
        self.dev = root / "The-Producer-agent-164-fixture"
        self.home = root / ".The-Producer-agent-runs"
        self.original = self.home / "issue-164"
        self.original.mkdir(parents=True)
        self.git(root, "init", "-b", "main", str(self.repo))
        self.git(self.repo, "config", "user.name", "Fixture")
        self.git(self.repo, "config", "user.email", "fixture@example.test")
        self.git(self.repo, "remote", "add", "origin", self.repo_url)
        (self.repo / "tracked").write_text("base\n")
        (self.repo / ".gitignore").write_text(".godot/\n")
        (self.repo / "AGENTS.md").write_text("trusted policy\n")
        self.git(self.repo, "add", "tracked", ".gitignore", "AGENTS.md")
        self.git(self.repo, "commit", "-m", "base")
        self.main_sha = self.git(self.repo, "rev-parse", "HEAD")
        self.git(self.repo, "worktree", "add", "-b", self.branch, str(self.dev))
        (self.dev / "committed").write_text("keep the previous commit\n")
        self.git(self.dev, "add", "committed")
        self.git(self.dev, "commit", "-m", "partial")
        self.head = self.git(self.dev, "rev-parse", "HEAD")
        (self.dev / "tracked").write_text("staged\n")
        self.git(self.dev, "add", "tracked")
        (self.dev / "tracked").write_text("unstaged\n")
        (self.dev / "untracked").write_text("keep the new file\n")
        self.details = dict(number=164, url=self.repo_url + "/issues/164", state="OPEN",
                            title="Recovery fixture", body='Developer assignment v2\n\n```assignment-v2\n'
                            '{"type":"Task","priority":"High","workstreams":["Infrastructure"],"prerequisites":[]}'
                            '\n```\n\nTest scope.')
        self.native = {**self.details, "state": "open", "html_url": self.details["url"],
                       "type": {"name": "Task"}, "assignees": [], "labels": ["agent:developer"],
                       "issue_dependencies_summary": {"total_blocked_by": 0}}
        self.fields = [
            {"issue_field_name": name, "data_type": "single_select", "single_select_option": {"name": value}}
            for name, value in (("Priority", "High"), ("Workstream", "Infrastructure"))
        ]
        self.blockers = []
        self.unpublished = False
        self.old_state = dict(issue=164, phase="blocked", branch=self.branch,
                              development_worktree=str(self.dev), model=self.model, approved_by_human=True,
                              title=self.details["title"], reason="OpenCode exited 1; inspect transcript.")
        self.write_original()
        (self.original / "developer-0.log").write_text("allowance exhausted\n")
        self.old_state_bytes = (self.original / "state.json").read_bytes()
        self.project = self
        self.number = 7
        self.card = "Blocked"
        self.status_writes = []
        self.comments = []
        self.remote_main = self.main_sha
        self.remote_branch = ""
        self.remote_url = self.repo_url
        self.local_remote = None
        self.pr_history = []
        self.open_prs = []
        self.linked_pr = None
        self.calls = []
        self.pr_sha = None
        self.verdict = "APPROVE"
        self.interrupt_build = False
        self.usage_failure = False
        self.fail_after_opening_pr = False
        self.pr_lookup_failure = False
        self.build_started = False
        self.hide_edit_after_build = False
        self.withdraw_on_claim = False
        self.change_pr_after_review = False
        self.original_command = recovery.runner.run_cmd

    def git(self, cwd, *command):
        return subprocess.check_output(["git", *command], cwd=cwd, text=True, stderr=subprocess.PIPE).strip()

    def write_original(self, **changes):
        (self.original / "state.json").write_text(json.dumps({**self.old_state, **changes}))

    def status(self, issue):
        self.assertEqual(issue, 164)
        return self.card

    def post(self, issue, status):
        self.assertEqual(issue, 164)
        self.status_writes.append(status)
        self.card = "Backlog" if self.withdraw_on_claim else status
        return {"id": len(self.status_writes), "created_at": "2026-12-31T12:00:00Z"}

    def require_claim_command(self, issue, command):
        self.assertEqual(issue, self.issue)
        self.assertEqual(command["id"], len(self.status_writes))

    def run_command(self, argv, cwd, **options):
        self.calls.append((argv, cwd))
        if argv[:3] == ["git", "--no-optional-locks", "ls-remote"] and self.local_remote is None:
            refs = f"{self.remote_main}\trefs/heads/main"
            if self.remote_branch:
                refs += f"\n{self.remote_branch}\trefs/heads/{self.branch}"
            return refs
        if argv[:4] == ["git", "--no-optional-locks", "remote", "get-url"]:
            return self.remote_url
        if argv == ["opencode", "models"]:
            return self.model.split("#")[0]
        if argv[:2] == ["opencode", "run"]:
            return "--standalone"
        return self.original_command(argv, cwd, **options)

    def get_pr(self, branch, issue, repo, *, require_evidence=True):
        self.assertEqual((branch, issue, repo), (self.branch, 164, self.repo))
        if self.pr_sha is None:
            raise recovery.runner.Blocked("Expected exactly one open PR for the issue worktree branch.")
        return {"number": 100, "url": self.repo_url + "/pull/100", "headRefName": self.branch,
                "headRefOid": self.pr_sha, "isCrossRepository": False}

    def github(self, context, *args):
        owner = {"login": recovery.board.OWNER}
        if args == ("--method", "GET", "user"):
            return owner
        self.assertEqual(args[:3], ("--method", "POST", f"repos/{recovery.board.REPOSITORY}/issues/164/comments"))
        body = args[4].removeprefix("body=")
        self.comments.append(body)
        return {"user": owner, "id": len(self.comments), "body": body,
                "issue_url": f"https://api.github.com/repos/{recovery.board.REPOSITORY}/issues/164"}

    def list_branch_prs(self, command, repo):
        if self.pr_lookup_failure and self.build_started:
            raise recovery.runner.Blocked("PR lookup failed")
        return self.pr_history

    def agent(self, command, cwd, log, timeout, *, on_start=None, stderr_path=None):
        role = command[command.index("--agent") + 1]
        self.calls.append((command, cwd))
        self.assertIn(self.model, command)
        if role == "build":
            on_start()
            self.build_started = True
            self.assertEqual(cwd, self.dev)
            self.assertEqual(self.card, "In Progress")
            self.assertEqual(self.git(cwd, "rev-parse", "HEAD"), self.head)
            self.assertEqual(self.git(cwd, "show", ":tracked"), "staged")
            self.assertEqual((cwd / "tracked").read_text(), "unstaged\n")
            self.assertEqual((cwd / "untracked").read_text(), "keep the new file\n")
            log.write_text("retained fixture output\n")
            if self.interrupt_build:
                raise KeyboardInterrupt("Agent stopped")
            if self.usage_failure:
                raise recovery.runner.Blocked("OpenCode exited 1; usage allowance exhausted")
            self.git(cwd, "add", "tracked", "untracked")
            self.git(cwd, "commit", "-m", "resume fixture")
            self.pr_sha = self.git(cwd, "rev-parse", "HEAD")
            self.pr_history = [{"number": 100}]
            if self.fail_after_opening_pr:
                raise recovery.runner.Blocked("OpenCode exited 1 after opening the PR")
            if self.hide_edit_after_build:
                self.git(cwd, "update-index", "--assume-unchanged", "tracked")
                (cwd / "tracked").write_text("outside the PR\n")
                self.assertEqual(self.git(cwd, "status", "--porcelain"), "")
            self.card = "In Review"
        else:
            self.assertEqual(role, "producer-reviewer")
            self.assertNotEqual(cwd, self.dev)
            self.assertEqual(self.git(cwd, "branch", "--show-current"), "")
            self.assertEqual(self.git(cwd, "rev-parse", "HEAD"), self.pr_sha)
            log.write_text(review_stream(self.verdict))
            if self.change_pr_after_review:
                self.pr_sha = self.main_sha
            return log.read_text()

    def cli(self, *args, read_prs=None):
        output = io.StringIO()
        with (
            patch.dict(os.environ, {"PROJECT_NUMBER": "7"}),
            patch.object(recovery.Path, "cwd", return_value=self.repo),
            patch.object(recovery.run_ready, "Project", return_value=self.project),
            patch.object(recovery.runner, "run_cmd", side_effect=self.run_command),
            patch.object(recovery.runner, "preflight", return_value=self.details),
            patch.object(recovery.runner, "issue_details", return_value=self.details),
            patch.object(recovery.runner, "existing_prs"),
            patch.object(recovery.runner, "json_cmd", side_effect=self.list_branch_prs),
            patch.object(recovery.runner, "pr_details", side_effect=self.get_pr),
            patch.object(recovery.runner, "fetch_pr_head", side_effect=lambda repo, pr: pr["headRefOid"]),
            patch.object(recovery.runner, "run_agent", side_effect=self.agent),
            patch.object(recovery.board, "ready_issue", return_value=(self.native, self.fields, self.blockers)),
            patch.object(recovery.board, "gh_json", side_effect=self.github),
              patch.object(recovery.board, "publication_revision",
                           return_value=None if self.unpublished else "current fixture publication"),
            patch.object(recovery.selector, "open_prs", return_value=self.open_prs, side_effect=read_prs),
            patch.object(recovery.selector, "issue_pr_exclusion", return_value=self.linked_pr),
            contextlib.redirect_stdout(output), contextlib.redirect_stderr(output),
        ):
            try:
                code = recovery.main(["164", "--model", self.model, *args])
            except KeyboardInterrupt:
                code = 130
        return code, output.getvalue()

    def preview(self):
        code, out = self.cli("--dry-run")
        self.assertEqual(code, 0, out)
        return re.search(r"Preview token: ([0-9a-f]{64})", out)[1]

    def test_armed_resume_uses_original_request_before_independent_review(self):
        self.number = 2
        request = {"request_id": "queue-v1-164-20261231T000000Z-a1b2c3"}
        self.write_original(queue_replenishment=request)

        def verify_signal(state_file, issue, pr, project):
            self.assertEqual(state_file, self.original / "state.json")
            self.assertEqual((issue, pr["number"], project), (self.issue, 100, 2))
            self.assertEqual(json.loads(state_file.read_text())["queue_replenishment"], request)
            self.assertFalse(any("producer-reviewer" in command for command, _ in self.calls))

        with patch.object(recovery.run_ready.queue, "signal", side_effect=verify_signal) as signal:
            token = self.preview()
            signal.assert_not_called()
            code, output = self.cli("--approve-resume", token)
            self.assertEqual(code, 0, output)
            signal.assert_called_once()

    def attempt_states(self):
        return [json.loads(path.read_text()) for path in sorted(self.home.glob("issue-164-resume-*/state.json"))]

    def reconciliation_states(self):
        return [json.loads(path.read_text()) for path in self.home.glob("issue-164-reconcile-*/state.json")]

    def publish_fixture_refs(self, *, issue_branch=True):
        self.local_remote = self.repo.parent / "remote.git"
        self.git(self.repo, "init", "--bare", str(self.local_remote))
        self.git(self.repo, "config", f"url.{self.local_remote}.insteadOf", self.repo_url)
        self.git(self.repo, "push", "origin", "main", *([self.branch] if issue_branch else []))

    def assert_reconciliation_refusal(self, main, path, contents):
        token, _ = self.reconciliation_preview()
        code, out = self.cli("--approve-reconcile", token)
        self.assertEqual(code, 2, out)
        self.assertIn(path, out)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD"), self.head)
        self.assertEqual((self.dev / path).read_text(), contents)
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def advance_main(self, name="upstream", contents="new main\n", *, publish=True):
        (self.repo / name).write_text(contents)
        self.git(self.repo, "add", name)
        self.git(self.repo, "commit", "-m", "advance main")
        if publish:
            self.git(self.repo, "push", "origin", "main")
        return self.git(self.repo, "rev-parse", "HEAD")

    def reconciliation_preview(self):
        code, out = self.cli("--reconcile-preview")
        self.assertEqual(code, 0, out)
        return re.search(r"Reconciliation token: ([0-9a-f]{64})", out)[1], out

    def assert_no_recovery_launch(self):
        self.assertFalse(self.build_started)
        self.assertEqual(self.status_writes, [])
        self.assertEqual(self.attempt_states(), [])
        self.assertEqual(self.comments, [])

    def assert_primary_untouched(self, sha):
        self.assertEqual(self.git(self.repo, "rev-parse", "HEAD"), sha)
        self.assertEqual(self.git(self.repo, "branch", "--show-current"), "main")
        self.assertEqual(self.git(self.repo, "status", "--porcelain"), "")

    def test_reconcile_clean_retained_branch_and_fresh_resume_preflight(self):
        old_token = self.preview()
        self.git(self.dev, "add", "tracked", "untracked")
        self.git(self.dev, "commit", "-m", "retain edits in history")
        retained = self.git(self.dev, "rev-parse", "HEAD")
        self.publish_fixture_refs()
        main = self.advance_main()
        self.assertIn("Current main advanced", self.cli("--dry-run")[1])
        index = Path(self.git(self.dev, "rev-parse", "--path-format=absolute", "--git-path", "index"))
        before = index.read_bytes(), index.stat().st_mtime_ns
        token, out = self.reconciliation_preview()
        for item in (self.branch, str(self.dev), retained, main, "merge commit", "Pending changes"):
            self.assertIn(item, out)
        self.assertEqual((index.read_bytes(), index.stat().st_mtime_ns), before)
        self.assertEqual(list(self.home.iterdir()), [self.original])
        self.assert_no_recovery_launch()
        self.assertIn("stale", self.cli("--approve-reconcile", old_token)[1])
        code, out = self.cli("--approve-reconcile", token)
        self.assertEqual(code, 0, out)
        self.assertIn("fresh standard --dry-run", out)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD^1"), retained)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD^2"), main)
        self.assertEqual(self.git(self.dev, "branch", "--show-current"), self.branch)
        self.assertEqual(self.git(self.dev, "show", "HEAD:untracked"), "keep the new file")
        self.assertIn(retained, self.git(self.dev, "ls-remote", "origin", self.branch))
        state, = self.reconciliation_states()
        self.assertEqual(state["phase"], "reconciled")
        self.assertEqual(state["reconciled_head"], self.git(self.dev, "rev-parse", "HEAD"))
        self.assertIn("stale", self.cli("--approve-resume", token)[1])
        self.assertNotIn(self.preview(), (old_token, token))
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def test_reconcile_staged_work_refuses_then_preserves_committed_unstaged_and_untracked(self):
        self.publish_fixture_refs()
        main = self.advance_main()
        code, out = self.cli("--reconcile-preview")
        self.assertEqual(code, 2, out)
        self.assertIn("MM tracked", out)
        self.assertIn("?? untracked", out)
        self.assertIn("diff --cached", out)
        self.assertNotIn("Reconciliation token:", out)
        self.assertEqual(self.git(self.dev, "show", ":tracked"), "staged")
        self.assertEqual((self.dev / "tracked").read_text(), "unstaged\n")
        self.assertEqual((self.dev / "untracked").read_text(), "keep the new file\n")
        self.assertEqual(self.reconciliation_states(), [])
        self.git(self.dev, "commit", "-m", "Preserve staged assignment work")
        token, out = self.reconciliation_preview()
        self.assertIn("\n M tracked", out)
        code, out = self.cli("--approve-reconcile", token)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.git(self.dev, "show", "HEAD:tracked"), "staged")
        self.assertEqual((self.dev / "tracked").read_text(), "unstaged\n")
        self.assertEqual((self.dev / "untracked").read_text(), "keep the new file\n")
        self.assertEqual(self.git(self.dev, "show", "HEAD:upstream"), "new main")
        self.preview()
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def test_reconcile_fast_forwards_unpublished_branch_with_dirty_work(self):
        # Publish only main; the retained commit forms its base in this fixture.
        self.git(self.repo, "merge", "--ff-only", self.branch)
        self.publish_fixture_refs(issue_branch=False)
        self.git(self.dev, "restore", "--staged", "tracked")
        main = self.advance_main()
        token, out = self.reconciliation_preview()
        self.assertIn("fast-forward", out)
        self.assertIn("Remote branch: (not published)", out)
        code, out = self.cli("--approve-reconcile", token)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD"), main)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD^"), self.head)
        self.assertEqual((self.dev / "tracked").read_text(), "unstaged\n")
        self.assertEqual((self.dev / "untracked").read_text(), "keep the new file\n")
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def test_reconcile_disables_modifying_post_merge_hook(self):
        self.git(self.dev, "restore", "--staged", "tracked")
        self.publish_fixture_refs()
        main = self.advance_main()
        hooks = self.repo.parent / "hooks"
        hooks.mkdir()
        hook = hooks / "post-merge"
        hook.write_text("#!/bin/sh\nprintf 'hook ran\\n' > untracked\n")
        hook.chmod(0o755)
        self.git(self.dev, "config", "core.hooksPath", str(hooks))

        token, _ = self.reconciliation_preview()
        code, out = self.cli("--approve-reconcile", token)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD^2"), main)
        self.assertEqual((self.dev / "tracked").read_text(), "unstaged\n")
        self.assertEqual((self.dev / "untracked").read_text(), "keep the new file\n")
        self.assertEqual(self.git(self.dev, "config", "core.hooksPath"), str(hooks))
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def test_reconcile_preserves_pending_paths_covered_by_new_ignore_rule(self):
        self.git(self.dev, "restore", "--staged", "tracked")
        (self.dev / "untracked link").symlink_to("untracked")
        self.publish_fixture_refs()
        main = self.advance_main(".gitignore", ".godot/\n/untracked*\n")

        token, out = self.reconciliation_preview()
        self.assertIn("?? untracked", out)
        code, out = self.cli("--approve-reconcile", token)
        self.assertEqual(code, 0, out)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD^2"), main)
        self.assertEqual(self.git(self.dev, "status", "--short", "--ignored"),
                         'M tracked\n!! untracked\n!! "untracked link"')
        self.assertEqual((self.dev / "untracked").read_text(), "keep the new file\n")
        self.assertEqual((self.dev / "untracked link").readlink(), Path("untracked"))
        state, = self.reconciliation_states()
        self.assertEqual(state["phase"], "reconciled")
        self.preview()
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def test_reconcile_detects_concurrent_edit_to_newly_ignored_pending_path(self):
        self.git(self.dev, "restore", "--staged", "tracked")
        self.publish_fixture_refs()
        main = self.advance_main(".gitignore", ".godot/\n/untracked\n")
        token, _ = self.reconciliation_preview()
        run_command = self.run_command

        def concurrent_edit(argv, cwd, **options):
            result = run_command(argv, cwd, **options)
            if cwd == self.dev and "--no-autostash" in argv:
                (self.dev / "untracked").write_text("concurrent edit\n")
            return result

        with patch.object(self, "run_command", side_effect=concurrent_edit):
            code, out = self.cli("--approve-reconcile", token)
        self.assertEqual(code, 2, out)
        self.assertIn("pending work changed during reconciliation", out)
        self.assertEqual((self.dev / "untracked").read_text(), "concurrent edit\n")
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD^2"), main)
        state, = self.reconciliation_states()
        self.assertEqual(state["phase"], "blocked")
        self.assertIs(state["merge_started"], True)
        audit, = self.home.glob("issue-164-reconcile-*/state.json")
        original_audit = audit.read_bytes()
        for mode in (("--dry-run",), ("--approve-resume", token)):
            code, out = self.cli(*mode)
            self.assertEqual(code, 2, out)
            self.assertIn("Unresolved reconciliation", out)
            self.assertIn(str(audit), out)
            self.assertNotIn("Preview token:", out)
            self.assertEqual(audit.read_bytes(), original_audit)
        # Simulate the owner's resolution: restore the intended contents and archive the audit intact.
        (self.dev / "untracked").write_text("keep the new file\n")
        archived = audit.parent.rename(audit.parent.with_name(audit.parent.name + "-owner-resolved"))
        self.preview()
        self.assertEqual((archived / "state.json").read_bytes(), original_audit)
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def test_reconcile_interrupted_after_git_merge_blocks_resume(self):
        self.git(self.dev, "restore", "--staged", "tracked")
        self.publish_fixture_refs()
        main = self.advance_main()
        token, _ = self.reconciliation_preview()
        run_command = self.run_command

        def interrupted_merge(argv, cwd, **options):
            result = run_command(argv, cwd, **options)
            if cwd == self.dev and "--no-autostash" in argv:
                # Simulate a process ending before it can record a terminal phase.
                raise SystemExit(1)
            return result

        with patch.object(self, "run_command", side_effect=interrupted_merge), self.assertRaises(SystemExit):
            self.cli("--approve-reconcile", token)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD^2"), main)
        audit, = self.home.glob("issue-164-reconcile-*/state.json")
        original_audit = audit.read_bytes()
        state = json.loads(original_audit)
        self.assertEqual(state["phase"], "reconciling")
        self.assertIs(state["merge_started"], True)
        code, out = self.cli("--dry-run")
        self.assertEqual(code, 2, out)
        self.assertIn("Unresolved reconciliation", out)
        self.assertIn(str(audit), out)
        self.assertNotIn("Preview token:", out)
        self.assertEqual(audit.read_bytes(), original_audit)
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def test_reconcile_conflict_preserves_retained_evidence_and_blocks_resume(self):
        self.git(self.dev, "commit", "-m", "retain staged change")
        retained = self.git(self.dev, "rev-parse", "HEAD")
        # Isolate the committed conflict from the pending untracked work.
        (self.dev / "tracked").write_text("staged\n")
        self.publish_fixture_refs()
        main = self.advance_main("tracked", "conflicting main\n")
        token, _ = self.reconciliation_preview()
        code, out = self.cli("--approve-reconcile", token)
        self.assertEqual(code, 2, out)
        self.assertIn("CONFLICT", out)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD"), retained)
        self.assertEqual(self.git(self.dev, "ls-files", "--unmerged"), "")
        self.assertEqual(self.git(self.dev, "show", ":tracked"), "staged")
        self.assertEqual((self.dev / "tracked").read_text(), "staged\n")
        self.assertEqual((self.dev / "untracked").read_text(), "keep the new file\n")
        self.assertIn("Current main advanced", self.cli("--dry-run")[1])
        state, = self.reconciliation_states()
        self.assertEqual(state["phase"], "blocked")
        self.assertIn("CONFLICT", state["reason"])
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def test_reconcile_rechecks_edits_after_git_plans_merge(self):
        self.git(self.dev, "restore", "--staged", "tracked")
        self.publish_fixture_refs()
        main = self.advance_main()
        token, _ = self.reconciliation_preview()
        run_command = self.run_command

        def concurrent_edit(argv, cwd, **options):
            result = run_command(argv, cwd, **options)
            if argv[:3] == ["git", "--no-optional-locks", "merge-tree"]:
                (self.dev / "untracked").write_text("concurrent edit\n")
            return result

        with patch.object(self, "run_command", side_effect=concurrent_edit):
            code, out = self.cli("--approve-reconcile", token)
        self.assertEqual(code, 2, out)
        self.assertIn("changed before merge", out)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD"), self.head)
        self.assertEqual((self.dev / "untracked").read_text(), "concurrent edit\n")
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def test_reconcile_refuses_overlapping_unstaged_edit_even_with_autostash_configured(self):
        self.git(self.dev, "restore", "--staged", "tracked")
        self.git(self.dev, "config", "merge.autostash", "true")
        self.publish_fixture_refs()
        main = self.advance_main("tracked", "new tracked data\n")
        self.assert_reconciliation_refusal(main, "tracked", "unstaged\n")
        self.assertEqual(self.git(self.dev, "stash", "list"), "")

    def test_reconcile_refuses_untracked_collision(self):
        self.git(self.dev, "restore", "--staged", "tracked")
        self.publish_fixture_refs()
        main = self.advance_main("untracked", "upstream file\n")
        self.assert_reconciliation_refusal(main, "untracked", "keep the new file\n")

    def test_reconcile_refuses_ignored_collision(self):
        self.git(self.dev, "restore", "--staged", "tracked")
        self.publish_fixture_refs()
        (self.dev / ".godot").mkdir()
        (self.dev / ".godot/cache").write_text("retained ignored data\n")
        self.advance_main(".gitignore", "")
        (self.repo / ".godot").mkdir()
        main = self.advance_main(".godot/cache", "upstream cache\n")
        self.assert_reconciliation_refusal(main, ".godot/cache", "retained ignored data\n")

    def test_reconcile_diagnoses_missing_and_divergent_published_branch(self):
        self.publish_fixture_refs()
        # A separate clone pushes an issue branch with a commit missing locally.
        other = self.repo.parent / "other"
        self.git(self.repo, "clone", "-b", self.branch, str(self.local_remote), str(other))
        self.git(other, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.test",
                 "commit", "--allow-empty", "-m", "remote-only commit")
        self.git(other, "push", "origin", self.branch)
        self.git(self.dev, "commit", "-m", "retained-only commit")
        self.assertIn("missing locally", self.cli("--reconcile-preview")[1])
        self.git(self.repo, "fetch", "origin", self.branch)
        self.assertEqual(self.git(self.dev, "merge-base", "HEAD", f"origin/{self.branch}"), self.head)
        self.assertIn("Published branch", self.cli("--reconcile-preview")[1])
        self.assertIn("is not a verified ancestor", self.cli("--dry-run")[1])
        self.assertEqual(self.reconciliation_states(), [])
        self.assert_no_recovery_launch()

    def test_reconcile_diagnoses_primary_main_ahead(self):
        self.publish_fixture_refs()
        main = self.advance_main(publish=False)
        self.assert_primary_main_refusal(main, "ahead of GitHub main", "local commits")

    def test_reconcile_diagnoses_primary_main_behind_and_divergent(self):
        self.publish_fixture_refs()
        other = self.repo.parent / "other"
        self.git(self.repo, "clone", "-b", "main", str(self.local_remote), str(other))
        self.git(other, "-c", "user.name=Fixture", "-c", "user.email=fixture@example.test",
                 "commit", "--allow-empty", "-m", "remote main advances")
        self.git(other, "push", "origin", "main")

        self.assert_primary_main_refusal(self.main_sha, "not available locally", "git fetch origin main")
        self.git(self.repo, "fetch", "origin", "main")
        self.assert_primary_main_refusal(self.main_sha, "behind GitHub main", "git pull --ff-only origin main")
        main = self.advance_main(publish=False)
        self.assert_primary_main_refusal(main, "diverged from GitHub main", "both histories")

    def assert_primary_main_refusal(self, main, diagnostic, advice):
        code, out = self.cli("--reconcile-preview")
        self.assertEqual(code, 2, out)
        self.assertIn(diagnostic, out)
        self.assertIn(advice, out)
        if advice != "git pull --ff-only origin main":
            self.assertNotIn("git pull", out)
        self.assertNotIn("Reconciliation token:", out)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD"), self.head)
        self.assertEqual(self.reconciliation_states(), [])
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)

    def test_reconcile_stale_preview_lock_and_changed_policy(self):
        self.git(self.dev, "restore", "--staged", "tracked")
        self.publish_fixture_refs()
        self.advance_main()
        token, _ = self.reconciliation_preview()
        with recovery.runner.pilot_lock(self.home):
            self.assertIn("local lock", self.cli("--approve-reconcile", token)[1])
            self.assertIn("local lock", self.cli("--reconcile-preview")[1])
        (self.dev / "untracked").write_text("new contents\n")
        self.assertIn("stale", self.cli("--approve-reconcile", token)[1])
        token, _ = self.reconciliation_preview()
        self.advance_main("upstream", "a second advancement\n")
        self.assertIn("stale", self.cli("--approve-reconcile", token)[1])
        token, _ = self.reconciliation_preview()
        (self.dev / "AGENTS.md").write_text("local policy edit\n")
        self.assertIn("policy", self.cli("--approve-reconcile", token)[1])
        (self.dev / "AGENTS.md").write_text("trusted policy\n")
        main = self.advance_main("AGENTS.md", "new trusted policy\n")
        self.assertIn("policy", self.cli("--reconcile-preview")[1])
        self.assertIn("policy", self.cli("--approve-reconcile", token)[1])
        self.assertEqual(self.reconciliation_states(), [])
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD"), self.head)
        self.assert_no_recovery_launch()
        self.assert_primary_untouched(main)
        self.assert_artifacts_retained()

    def assert_artifacts_retained(self):
        self.assertEqual((self.original / "state.json").read_bytes(), self.old_state_bytes)
        self.assertEqual((self.original / "developer-0.log").read_text(), "allowance exhausted\n")
        self.assertTrue(self.dev.is_dir())
        for argv, _ in self.calls:
            self.assertFalse(set(argv[:4]) & {"clean", "reset", "stash", "rebase", "remove"}, argv)

    def test_dirty_preview_is_read_only_and_same_branch_handoff_preserves_work(self):
        index = Path(self.git(self.dev, "rev-parse", "--path-format=absolute", "--git-path", "index"))
        before = (index.read_bytes(), index.stat().st_mtime_ns)
        token = self.preview()
        self.assertEqual((index.read_bytes(), index.stat().st_mtime_ns), before)
        self.assertEqual(list(self.home.iterdir()), [self.original])
        self.assertEqual(self.status_writes, [])
        self.assertEqual(self.cli("--approve-resume", token)[0], 0)
        self.assertEqual(self.status_writes, ["In Progress"])
        state, = self.attempt_states()
        self.assertEqual(state["phase"], "ready_for_human_acceptance")
        self.assertEqual(state["authorized_head"], self.head)
        self.assertEqual(state["branch"], self.branch)
        self.assertEqual(state["head_sha"], self.pr_sha)
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD^"), self.head)
        self.assertEqual(self.git(self.dev, "show", "HEAD:untracked"), "keep the new file")
        self.assert_artifacts_retained()

    def test_repeat_usage_failure_and_interruption_keep_original_and_require_new_preview(self):
        token = self.preview()
        self.usage_failure = True
        self.assertEqual(self.cli("--approve-resume", token)[0], 1)
        self.assertEqual(self.card, "Blocked")
        self.assertEqual(self.cli("--approve-resume", token)[0], 2)
        self.interrupt_build = True
        self.assertEqual(self.cli("--approve-resume", self.preview())[0], 130)
        self.assertEqual(self.status_writes, ["In Progress", "Blocked", "In Progress"])
        body, = self.comments
        self.assertIn("OpenCode exited with code 1.", body)
        self.assertIn("Verified Project status transition to **Blocked**", body)
        self.assertIn("issue-164-resume-", body)
        self.assertNotIn("/pull/100", body)
        first, second = self.attempt_states()
        self.assertIn("usage allowance", first["reason"])
        self.assertEqual(second["reason"], "Agent stopped")
        self.assertEqual(first["phase"], second["phase"], "blocked")
        self.assertEqual(self.git(self.dev, "rev-parse", "HEAD"), self.head)
        self.assertEqual((self.dev / "untracked").read_text(), "keep the new file\n")
        self.assert_artifacts_retained()

    def test_build_failure_after_opening_pr_preserves_card_for_pr_workflow(self):
        self.fail_after_opening_pr = True
        code, out = self.cli("--approve-resume", self.preview())
        self.assertNotEqual(code, 0, out)
        self.assertEqual(self.pr_history, [{"number": 100}])
        self.assertEqual(self.card, "In Progress", out)
        self.assertIn("PR recovery", out)
        self.assertEqual(self.status_writes, ["In Progress"])
        body, = self.comments
        self.assertIn("Project status preserved: **In Progress**", body)
        self.assertIn(self.repo_url + "/pull/100", body)
        self.assertEqual(self.attempt_states()[0]["phase"], "blocked")
        self.assert_artifacts_retained()

    def test_failed_pr_lookup_preserves_card_after_build_failure(self):
        self.pr_lookup_failure = True
        self.usage_failure = True
        code, out = self.cli("--approve-resume", self.preview())
        self.assertNotEqual(code, 0, out)
        self.assertEqual(self.card, "In Progress", out)
        self.assertIn("PR lookup failed", out)
        self.assertIn("PR recovery", out)
        self.assertEqual(self.status_writes, ["In Progress"])
        self.assert_artifacts_retained()

    def test_post_claim_incomplete_pr_links_reports_without_another_status_write(self):
        token = self.preview()
        open_prs = recovery.selector.open_prs
        # The live preflight and claim recheck pass; the post-claim recheck fails.
        incomplete_pr = {"number": 101, "closingIssuesReferences": {"pageInfo": {"hasNextPage": True}}}
        pages = iter(([], [], [incomplete_pr]))

        def read_prs(_read):
            connection = {"nodes": next(pages), "pageInfo": {"hasNextPage": False}}
            return open_prs(lambda *args: {"data": {"repository": {"pullRequests": connection}}})

        code, out = self.cli("--approve-resume", token, read_prs=read_prs)

        self.assertEqual(code, 2, out)
        self.assertIn("PR #101: closing issue links could not be fully verified", out)
        self.assertEqual(self.status_writes, ["In Progress"])
        self.assertEqual(self.card, "In Progress")
        self.assertFalse(self.build_started)
        self.assertEqual(self.comments, [])
        self.assertIn("no confirmed Build start", out)
        claim = json.loads(recovery.runner.claim_record_path(self.home, self.issue).read_text())
        self.assertEqual(claim["last_observed_status"], "In Progress")
        self.assertTrue(claim["verified_at"])
        self.assertIsNone(claim["build_started_at"])
        state, = self.attempt_states()
        self.assertEqual(state["reason"], "PR #101: closing issue links could not be fully verified")
        self.assert_artifacts_retained()

    def test_index_flags_refuse_preview_and_existing_authorization(self):
        path = self.dev / "committed"
        original = path.read_text()
        token = self.preview()
        for flag in ("assume-unchanged", "skip-worktree"):
            with self.subTest(flag=flag):
                self.git(self.dev, "update-index", f"--{flag}", path.name)
                path.write_text("hidden retained edit\n")
                self.assertNotIn(path.name, self.git(self.dev, "status", "--porcelain"))
                self.assertNotIn(path.name, self.git(self.dev, "diff", "--name-only"))
                for mode in (("--dry-run",), ("--approve-resume", token)):
                    code, out = self.cli(*mode)
                    self.assertEqual(code, 2, out)
                    self.assertIn("index flags", out)
                    self.assertIn(path.name, out)
                self.assertEqual(path.read_text(), "hidden retained edit\n")
                path.write_text(original)
                self.git(self.dev, "update-index", f"--no-{flag}", path.name)
        self.assertEqual(self.status_writes, [])
        self.assertEqual(self.attempt_states(), [])

    def test_index_flags_after_build_prevent_review_and_preserve_edit(self):
        self.hide_edit_after_build = True
        code, out = self.cli("--approve-resume", self.preview())
        self.assertEqual(code, 1, out)
        self.assertIn("index flags", out)
        self.assertEqual(self.card, "In Review")
        self.assertEqual(self.status_writes, ["In Progress"])
        state, = self.attempt_states()
        self.assertEqual(state["phase"], "blocked")
        self.assertEqual(state["head_sha"], self.pr_sha)
        self.assertFalse(any("--agent" in argv and "producer-reviewer" in argv for argv, _ in self.calls))
        self.assertEqual((self.dev / "tracked").read_text(), "outside the PR\n")
        self.assert_artifacts_retained()

    def test_stale_or_conflicting_state_and_remote_refuse(self):
        for replacement in ({"phase": "developing"}, {"issue": 163}, {"model": "openai/other"},
                            {"branch": "agent/issue-163-other"}, {"branch": "agent/issue-164-missing"},
                            {"development_worktree": str(self.repo)}, {"pr": "previous PR"}):
            with self.subTest(replacement=replacement):
                self.write_original(**replacement)
                self.assertEqual(self.cli("--dry-run")[0], 2)
        self.write_original()
        for field, value in (("remote_main", "b" * 40), ("remote_branch", "a" * 40),
                             ("remote_url", "https://github.com/foreign/repo"),
                             ("pr_history", [{"number": 42}]), ("open_prs", [({"headRefName": self.branch,
                                                                              "number": 42}, set())]),
                             ("linked_pr", "existing linked cross-repository PR")):
            with self.subTest(field=field), patch.object(self, field, value):
                self.assertEqual(self.cli("--dry-run")[0], 2)
        self.git(self.repo, "worktree", "add", "--detach",
                 str(self.repo.parent / "The-Producer-review-164-competing"), self.main_sha)
        self.assertEqual(self.cli("--dry-run")[0], 2)
        self.assertEqual(self.status_writes, [])
        self.assertEqual(self.attempt_states(), [])

    def test_lock_active_process_and_stale_preview_stop_before_claim(self):
        token = self.preview()
        with recovery.runner.pilot_lock(self.home):
            self.assertIn("local lock", self.cli("--approve-resume", token)[1])
            self.assertIn("local lock", self.cli("--dry-run")[1])
        with patch.object(recovery.runner, "worktree_in_use", return_value=True):
            self.assertIn("active process", self.cli("--dry-run")[1])
        (self.dev / "untracked").write_text("edited since preview\n")
        self.assertIn("stale", self.cli("--approve-resume", token)[1])
        self.assertEqual(self.attempt_states(), [])
        self.assertEqual(self.status_writes, [])

    def test_prerequisite_approval_and_board_refusals(self):
        self.native["body"] = self.details["body"] = self.details["body"].replace('"prerequisites":[]', '"prerequisites":[42]')
        self.native["issue_dependencies_summary"]["total_blocked_by"] = 1
        self.blockers.append({"number": 42, "html_url": self.repo_url + "/issues/42", "state": "open"})
        self.assertIn("prerequisite is open", self.cli("--dry-run")[1])
        self.blockers.clear()
        self.native["body"] = self.details["body"] = self.details["body"].replace('"prerequisites":[42]', '"prerequisites":[]')
        self.native["issue_dependencies_summary"]["total_blocked_by"] = 0
        self.unpublished = True
        self.assertIn("no current owner-authorized", self.cli("--dry-run")[1])
        self.unpublished = False
        self.card = "Ready"
        self.assertIn("Ready, not Blocked", self.cli("--dry-run")[1])
        self.assertEqual(self.attempt_states(), [])
        self.card = "Blocked"
        self.withdraw_on_claim = True
        self.assertEqual(self.cli("--approve-resume", self.preview())[0], 2)
        self.assertEqual(self.status_writes, ["In Progress"])
        self.assertFalse(any(argv[:2] == ["opencode", "run"] and "--agent" in argv for argv, _ in self.calls))

    def test_review_of_changed_pr_head_cannot_handoff(self):
        self.change_pr_after_review = True
        code, out = self.cli("--approve-resume", self.preview())
        self.assertEqual(code, 1, out)
        self.assertIn("verdict is stale", out)
        self.assertEqual(self.card, "In Review")
        self.assertEqual(self.attempt_states()[0]["phase"], "blocked")
        self.assert_artifacts_retained()
