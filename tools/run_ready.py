#!/usr/bin/env python3
"""On the trusted host, run one eligible assignment or opt in to continuous execution."""

import argparse
import json
from pathlib import Path
import re
import signal
import sys
import time

if __name__ == "__main__":
    # A read-only CLI preview should not create local import cache files.
    sys.dont_write_bytecode = True

if __package__:
    from . import blocker, queue_replenishment as queue
    from . import orchestrate as runner, read_ready as board, ready_selection as selector
else:
    import blocker
    import orchestrate as runner
    import queue_replenishment as queue
    import read_ready as board
    import ready_selection as selector


class BoardError(runner.Blocked):
    """Uncertain or withdrawn board authorization: do not write another status."""

    def __init__(self, message, *, observed=None):
        super().__init__(message)
        self.observed = observed


class Project:
    def __init__(self, number):
        self.number = number

    def status(self, issue):
        try:
            return blocker.project_status(self.number, issue)
        except (board.ReadError, AttributeError, KeyError, TypeError) as error:
            raise BoardError(f"Could not verify Project status for #{issue}: {error}") from error

    def post(self, issue, status):
        # Same owner-only issue comment consumed by project-status-sync.yml.
        body = f"/status {status}"
        comment = board.gh_json(
            f"#{issue} {body}", "--method", "POST",
            f"repos/{board.REPOSITORY}/issues/{issue}/comments", "-f", f"body={body}",
        )
        if (not isinstance(comment, dict) or not selector.owner_login(comment.get("user"))
                or comment.get("body") != body):
            raise BoardError(f"#{issue}: could not verify the posted owner command {body!r}")


def require_status(project, issue, expected, *, pending=None):
    # Bounded verification of one transition, not polling for queue work.
    deadline = time.monotonic() + 120
    while True:
        current = project.status(issue)
        if current == expected:
            print(f"Verified Project card: #{issue} is {expected}.", flush=True)
            return
        if pending is None or current != pending:
            raise BoardError(f"#{issue}: Project card is {current}, not {expected}; stop without another status write",
                             observed=current)
        if time.monotonic() >= deadline:
            raise BoardError(f"#{issue}: Project card stayed {current}; expected {expected}. "
                             "Inspect Sync GitHub Project Status in Actions before taking further action.",
                             observed=current)
        time.sleep(3)


pilot_lock = runner.pilot_lock
refuse_active_work = runner.refuse_active_work


def run_one(args, project, recheck, execute, *, claim_from="Ready", verify_before_block=None,
            continuous=False, replenish_selection=None):
    issue = args.issue
    claimed = False

    def claim(number):
        nonlocal claimed
        last_eligible = (replenish_selection is not None
                         and queue.last_eligible_at_claim(number, project.number, replenish_selection))
        result = recheck(number)
        if result.eligible != [number]:
            print("\n".join(result.lines), file=sys.stderr)
            raise BoardError(f"#{number} is no longer eligible; no replacement assignment will be started.")
        require_status(project, number, claim_from)
        project.post(number, "In Progress")
        require_status(project, number, "In Progress", pending=claim_from)
        claimed = True
        return last_eligible

    def verify_status(number, expected, *, pending=None):
        # The PR-open event owns In Review. Never replay a status command if
        # that event is lost; leave the artifacts for the owner to reconcile.
        require_status(project, number, expected, pending=pending)

    try:
        callbacks = dict(claim=claim, verify_status=verify_status)
        if replenish_selection is not None:
            callbacks["before_review"] = lambda state, pr: queue.signal(state, issue, pr, project.number)
        result = execute(args, **callbacks)
        if result != 0:
            raise runner.Blocked(f"Single-issue runner exited {result}; inspect its state and transcripts.")
    except runner.ReviewUnableToVerify as error:
        if not claimed:
            raise
        try:
            require_status(project, issue, "In Review", pending="In Progress")
        except (BoardError, board.ReadError, OSError) as status_error:
            blocker.publish(issue, error, blocker.preserved_status(getattr(status_error, "observed", None)))
            raise
        comment_id = blocker.publish(issue, error, blocker.preserved_status("In Review"))
        print(f"#{issue}: UNABLE_TO_VERIFY; {error}", file=sys.stderr)
        if not continuous or comment_id is None:
            return 1
        failure = error.runner_failure
        repo = Path(args.repo)
        # Recheck after publication: the card or PR may have changed while
        # waiting for the board or writing the diagnostic.
        require_status(project, issue, "In Review")
        error.require_same_pr(runner.pr_details(error.branch, issue, repo))
        try:
            state = json.loads(failure.state_file.read_text())
        except (OSError, ValueError) as exc:
            raise runner.Blocked(f"#{issue}: could not read retained review state; owner triage required.") from exc
        if (state.get("phase"), state.get("last_verdict"), state.get("pr"), state.get("head_sha")) != (
            "blocked", "UNABLE_TO_VERIFY", error.pr_url, error.head_sha,
        ):
            raise runner.Blocked(f"#{issue}: could not verify retained terminal review state; owner triage required.")
        refuse_active_work(repo, failure.state_file.parent.parent)
        runner.write_state(failure.state_file, owner_triage_comment_id=comment_id)
        print(f"Tabled #{issue} for owner triage: {error.pr_url} at {error.head_sha}; "
              "UNABLE_TO_VERIFY, Project In Review. Refreshing the Ready queue.", flush=True)
        return 0
    except (BoardError, selector.SelectionError) as error:
        if claimed:
            if isinstance(error, BoardError):
                current = error.observed
            else:
                # Failed eligibility verification cannot authorize another status write.
                try:
                    current = project.status(issue)
                except (BoardError, board.ReadError, OSError):
                    current = None
            blocker.publish(issue, error, blocker.preserved_status(current))
        raise
    except (runner.Blocked, board.ReadError, OSError) as error:
        if not claimed:
            raise
        print(f"Runner failed for #{issue}: {error}. Inspect retained state/logs, PR and worktrees; do not retry automatically.",
              file=sys.stderr)
        attempted_block = False
        current = None
        try:
            current = project.status(issue)
            if current == "In Progress" and verify_before_block is not None:
                verify_before_block(issue)
                current = project.status(issue)
            if current == "In Progress":
                attempted_block = True
                project.post(issue, "Blocked")
                require_status(project, issue, "Blocked", pending="In Progress")
                disposition = "Verified Project status transition to **Blocked**."
            else:
                disposition = blocker.preserved_status(current)
                print(f"#{issue}: preserving Project status {current}; owner triage required.", file=sys.stderr)
        except (BoardError, board.ReadError, OSError):
            disposition = ("The Project status transition to Blocked could not be verified."
                           if attempted_block else blocker.preserved_status(current))
            blocker.publish(issue, error, disposition)
            raise
        blocker.publish(issue, error, disposition)
        return 1
    return 0


def require_main(repo):
    branch = runner.run_cmd(["git", "branch", "--show-current"], repo)
    if branch != runner.BASE_BRANCH:
        raise runner.Blocked(f"Live Ready runs require the primary checkout on {runner.BASE_BRANCH}; "
                             f"found {branch or 'detached HEAD'}.")


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", required=True, help="explicit OpenAI model ID from OpenCode")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="show one read-only snapshot without agents")
    mode.add_argument("--continuous", action="store_true", help="keep processing approved Ready work until stopped")
    parser.add_argument("--poll-seconds", type=int, help="continuous idle interval in seconds (1–3600, default 60)")
    parser.add_argument("--expect-issue", type=int, help="refuse a different issue than the one you prepared")
    parser.add_argument("--replenish-ready", action="store_true",
                        help="opt in to the last-assignment PR signal for Project 2")
    args = parser.parse_args(argv)
    if args.continuous and args.expect_issue is not None:
        parser.error("--expect-issue cannot be combined with --continuous; use it with a single assignment or preview")
    if args.poll_seconds is not None and (not args.continuous or not 1 <= args.poll_seconds <= 3600):
        parser.error("--poll-seconds requires --continuous and must be between 1 and 3600")
    try:
        project_number = board.configured_project()
    except ValueError as error:
        parser.error(str(error))
    if args.replenish_ready and (args.dry_run or project_number != queue.PROJECT):
        parser.error("--replenish-ready requires a live Project 2 run")

    def select_issues(numbers):
        return selector.select(numbers, board.ready_issue, board.gh_json, board.issue_comments)

    def snapshot():
        _, url, cards = board.project_issues(project_number)
        result = select_issues(cards["Ready"])
        issue = result.eligible[0] if result.eligible else None
        if issue is not None and args.expect_issue is not None and args.expect_issue != issue:
            raise runner.Blocked(f"Expected #{args.expect_issue}, but selector recommends #{issue}.")
        if issue is not None:
            print(f"Project: {url}", flush=True)
        print("\n".join(result.lines), flush=True)
        return issue

    try:
        model = runner.require_model(args.model)
        repo = Path.cwd()
        trees = runner.registered_worktrees(repo)
        if not trees or trees[0]["path"] != repo:
            checkout = " on main" if not args.dry_run else ""
            raise runner.Blocked(f"Run from the primary The-Producer repository root{checkout}, not a linked worktree.")
        origin = runner.run_cmd(["git", "remote", "get-url", "origin"], repo)
        if not re.search(rf"github\.com[:/]{re.escape(board.REPOSITORY)}(?:\.git)?$", origin, re.I):
            raise runner.Blocked(f"Origin is not {board.REPOSITORY}.")
        if not args.dry_run:
            require_main(repo)
        if args.dry_run:
            issue = snapshot()
            if issue is not None:
                print(f"DRY RUN: would claim #{issue} for model {model}. No writes or agent sessions.")
            return 0

        run_home = repo.parent / f".{repo.name}-agent-runs"
        with pilot_lock(run_home):
            if not args.continuous:
                issue = snapshot()
                if issue is None:
                    return 0
            if not selector.owner_login(board.gh_json("GitHub pilot identity", "--method", "GET", "user")):
                raise runner.Blocked(f"Status commands require gh authentication as {board.OWNER}.")
            project = Project(project_number)
            poll_seconds = args.poll_seconds or 60
            while True:
                require_main(repo)
                refuse_active_work(repo, run_home)
                if args.continuous:
                    issue = snapshot()
                    if issue is None:
                        print(f"Idle: checking Ready again in {poll_seconds} seconds (Ctrl+C to stop).", flush=True)
                        time.sleep(poll_seconds)
                        continue
                invocation = argparse.Namespace(repo=str(repo), issue=issue, model=model, approve_issue=True,
                                                retry_blocked=False, dry_run=False, timeout_minutes=60)
                code = run_one(invocation, project, lambda n: select_issues([n]), runner.orchestrate,
                               continuous=args.continuous,
                               replenish_selection=select_issues if args.replenish_ready else None)
                if code or not args.continuous:
                    return code
    except (runner.Blocked, board.ReadError, selector.SelectionError, OSError) as error:
        print(f"run_ready: {error}", file=sys.stderr)
        return 1
    except (AttributeError, KeyError, TypeError):
        print("run_ready: unexpected GitHub API or local state shape; inspect before proceeding", file=sys.stderr)
        return 1
    except KeyboardInterrupt as error:
        detail = f" ({error})" if str(error) else ""
        print(f"run_ready: interrupted{detail}; inspect the Project card and retained artifacts before proceeding",
              file=sys.stderr)
        return 130


def cli(entrypoint=None):
    # One interrupt unwinds the session. Repeated signals must not interrupt
    # the child-group shutdown, artifact recording, or lock release.
    stopped = False

    def stop(_signum, _frame):
        nonlocal stopped
        if not stopped:
            stopped = True
            raise KeyboardInterrupt

    handlers = {sig: signal.signal(sig, stop) for sig in (signal.SIGINT, signal.SIGTERM)}
    try:
        return (entrypoint or main)()
    except KeyboardInterrupt:
        return 130
    finally:
        for sig, previous in handlers.items():
            signal.signal(sig, previous)


if __name__ == "__main__":
    sys.exit(cli())
