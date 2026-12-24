import contextlib
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

from tools import blocker, orchestrate as runner


class BlockerCommentTests(unittest.TestCase):
    def setUp(self):
        self.posts = []
        self.owner = {"login": blocker.board.OWNER}
        self.identity = self.owner
        self.issue_url = f"https://api.github.com/repos/{blocker.board.REPOSITORY}/issues/229"
        self.pr = f"https://github.com/{blocker.board.REPOSITORY}/pull/900"
        self.response_changes = {}
        self.output = self.enterContext(contextlib.redirect_stdout(io.StringIO()))
        self.errors = self.enterContext(contextlib.redirect_stderr(io.StringIO()))
        self.enterContext(patch.object(blocker.board, "gh_json", side_effect=self.github))

    def github(self, context, *args):
        if args == ("--method", "GET", "user"):
            return self.identity
        self.assertEqual(args[:3],
                         ("--method", "POST", f"repos/{blocker.board.REPOSITORY}/issues/229/comments"))
        self.assertEqual(args[3], "-f")
        body = args[4].removeprefix("body=")
        self.posts.append(body)
        return {"user": self.owner, "id": 123, "body": body, "issue_url": self.issue_url,
                **self.response_changes}

    def error(self, message, attempt="1", pr=None):
        error = runner.Blocked(message)
        error.runner_failure = runner.Failure(
            "reviewing", Path(f"/home/private-user/issue-229-review-{attempt}/state.json"), pr)
        return error

    def test_supervised_reports_preserved_status_and_verified_pr(self):
        with (patch.object(blocker.board, "configured_project", return_value=7),
              patch.object(blocker.board, "project_issues",
                           return_value=("Project", "url", {"In Review": [229]}))):
            blocker.report_supervised(229, self.error("PR head changed during review.", pr=self.pr))
        body, = self.posts
        self.assertIn("Project status preserved: **In Review**", body)
        self.assertIn("PR: " + self.pr, body)
        self.assertIn("The PR head changed", body)
        self.assertNotIn("/status", body)

    def test_redacts_exception_output_paths_urls_and_credentials_but_retains_local_reason(self):
        secret = "unstructured-secret ghp_123x Bearer AAbbCc https://username:pass@example.test"
        raw = f"git failed (exit 128): {secret}\n/home/private-user/full-transcript.log"
        error = runner.Blocked(raw)
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "issue-229" / "state.json"
            path.parent.mkdir()
            runner.write_state(path, phase="developing", pr=self.pr + "?secret=" + secret)
            runner.record_failure(path, error)
            self.assertEqual(json.loads(path.read_text())["reason"], raw)
            blocker.publish(229, error, blocker.preserved_status("In Review"))
        body, = self.posts
        self.assertIn("The host's git command failed (exit 128).", body)
        self.assertIn("`issue-229/state.json`", body)
        for value in (secret, "private-user", "full-transcript.log", "example.test", "PR:"):
            self.assertNotIn(value, body)

    def test_duplicate_in_same_attempt_is_skipped_after_unverified_response(self):
        self.response_changes = {"issue_url": self.issue_url + "0"}
        first = self.error("The first failure")
        blocker.publish(229, first, blocker.preserved_status("In Review"))
        blocker.publish(229, first, blocker.preserved_status("In Review"))
        self.assertEqual(len(self.posts), 1)
        self.assertIn("could not publish or verify", self.errors.getvalue())
        self.assertNotIn("verified owner-authored", self.output.getvalue())
        self.response_changes.clear()
        blocker.publish(229, self.error("The same failure in another attempt", attempt="2"),
                        blocker.preserved_status("In Review"))
        self.assertEqual(len(self.posts), 2)
        self.assertIn("issue-229-review-2/state.json", self.posts[1])
        self.assertIn("verified owner-authored", self.output.getvalue())

    def test_foreign_identity_cannot_create_a_comment(self):
        self.identity = {"login": "not-the-owner"}
        blocker.publish(229, self.error("Failure"), blocker.preserved_status(None))
        self.assertEqual(self.posts, [])
        self.assertIn("not authenticated as the repository owner", self.errors.getvalue())

    def test_nonzero_agent_exit_identifies_usage_limit_without_sharing_transcript(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            log = folder / "developer-0.log"
            script = ("print('Permission denied in an earlier tool call'); "
                      "print(\"You've hit your usage limit; account-specific detail\"); "
                      "raise SystemExit(1)")
            with self.assertRaisesRegex(runner.Blocked, "ChatGPT usage limit reached") as caught:
                runner.run_agent([sys.executable, "-c", script], folder, log, 10)
            self.assertIn("account-specific detail", log.read_text())
            blocker.publish(229, caught.exception, "Verified Project status transition to **Blocked**.")
        body, = self.posts
        self.assertIn("ChatGPT usage limit reached", body)
        self.assertNotIn("Permission denied", body)
        self.assertNotIn("account-specific detail", body)

    def test_earlier_quota_text_does_not_override_a_different_terminal_error(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            script = ("print(\"You've hit your usage limit\"); "
                      "print('Later operation failed for an unrelated reason'); raise SystemExit(1)")
            with self.assertRaisesRegex(runner.Blocked, "OpenCode exited 1"):
                runner.run_agent([sys.executable, "-c", script], folder, folder / "developer-0.log", 10)
