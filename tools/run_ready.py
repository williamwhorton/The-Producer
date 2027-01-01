#!/usr/bin/env python3
"""On the trusted host, run one eligible assignment or opt in to continuous execution."""

import argparse
from datetime import datetime, timezone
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
    from .assignment_spec import UTC_TIMESTAMP
    from .sync_project_status import comment_status
else:
    import blocker
    import orchestrate as runner
    import queue_replenishment as queue
    import read_ready as board
    import ready_selection as selector
    from assignment_spec import UTC_TIMESTAMP
    from sync_project_status import comment_status


CLAIM_WAIT_SECONDS = 600


def utc_now():
    return datetime.now(timezone.utc).isoformat(timespec="seconds").replace("+00:00", "Z")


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
        if status == "In Progress":
            created = comment.get("created_at")
            if (type(comment.get("id")) is not int or comment["id"] < 1
                    or not isinstance(created, str) or not UTC_TIMESTAMP.fullmatch(created)
                    or comment.get("updated_at") != created):
                raise BoardError(f"#{issue}: the claim POST did not return a verifiable command identity")
            return {"id": comment["id"], "created_at": created}

    def require_claim_command(self, issue, command):
        # In Progress alone cannot establish that this attempt still owns the claim.
        confirmed = False
        for comment in board.issue_comments(issue):
            created = comment.get("created_at")
            updated = comment.get("updated_at")
            if comment.get("id") == command["id"]:
                confirmed = (selector.owner_login(comment.get("user"))
                             and comment.get("body") == "/status In Progress"
                             and created == updated == command["created_at"])
            elif selector.owner_login(comment.get("user")) and (
                comment_status(comment.get("body") or "") is not None
                or (comment.get("body") or "").strip() == "/assignment sync-v2"
            ):
                # A same-second competing command has ambiguous ordering.
                if (not isinstance(updated, str) or not UTC_TIMESTAMP.fullmatch(updated)
                        or updated >= command["created_at"]):
                    raise BoardError(f"#{issue}: a competing owner command may supersede the claim")
        if not confirmed:
            raise BoardError(f"#{issue}: the posted claim command is missing or changed")


def require_status(project, issue, expected, *, pending=None, wait_seconds=120, observe=None):
    # Bounded verification of one transition, not polling for queue work.
    deadline = time.monotonic() + wait_seconds
    while True:
        current = project.status(issue)
        if observe is not None:
            observe(current)
        if current == expected:
            if pending is not None and time.monotonic() >= deadline:
                raise BoardError(f"#{issue}: observed {current} after the {wait_seconds}s verification window; "
                                 "inspect Sync GitHub Project Status in Actions.", observed=current)
            print(f"Verified Project card: #{issue} is {expected}.", flush=True)
            return
        if pending is None or current != pending:
            raise BoardError(f"#{issue}: Project card is {current}, not {expected}; stop without another status write",
                             observed=current)
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise BoardError(f"#{issue}: Project card stayed {current}; expected {expected}. "
                             "Inspect Sync GitHub Project Status in Actions before taking further action.",
                             observed=current)
        time.sleep(min(3, remaining))


pilot_lock = runner.pilot_lock
refuse_active_work = runner.refuse_active_work


def run_one(args, project, recheck, execute, *, claim_from="Ready", verify_before_block=None,
            continuous=False, claim_wait_seconds=CLAIM_WAIT_SECONDS, run_home=None,
            replenish_selection=None):
    issue = args.issue
    if run_home is None:
        repo = Path(args.repo)
        run_home = repo.parent / f".{repo.name}-agent-runs"
    path = runner.claim_record_path(run_home, issue)
    intent = None
    started = False

    def record(**fields):
        runner.write_state(path, **fields)
        intent.update(fields)

    def observe(current):
        record(last_observed_status=current, last_observed_at=utc_now())

    def build_started():
        nonlocal started
        record(build_started_at=utc_now())
        started = True

    def claim(number):
        nonlocal intent
        if number != issue or intent is not None:
            raise BoardError(f"#{issue}: refusing a mismatched or duplicate claim")
        runner.require_reconciled_claim(run_home, number)
        last_eligible = (replenish_selection is not None
                         and queue.last_eligible_at_claim(number, project.number, replenish_selection))
        result = recheck(number)
        if result.eligible != [number]:
            print("\n".join(result.lines), file=sys.stderr)
            raise BoardError(f"#{number} is no longer eligible; no replacement assignment will be started.")
        require_status(project, number, claim_from)
        # Existing confirmed-start evidence can only be replaced by a fresh
        # attempt under the single-run lock, and is retained as history.
        if path.exists():
            path.rename(path.with_name(f"{path.stem}-history-{runner.secrets.token_hex(8)}.json"))
        run_home.mkdir(parents=True, exist_ok=True)
        now = utc_now()
        intent = dict(issue=number, project=project.number, transition_from=claim_from,
                      transition_to="In Progress", intent_at=now, command=None, verified_at=None,
                      build_started_at=None, last_observed_status=claim_from, last_observed_at=now)
        runner.write_state(path, **intent)
        print(f"#{issue}: claim intent recorded at {path}.", flush=True)
        record(command=project.post(number, "In Progress"))
        require_status(project, number, "In Progress", pending=claim_from,
                       wait_seconds=claim_wait_seconds, observe=observe)
        project.require_claim_command(number, intent["command"])
        record(verified_at=utc_now())
        return runner.ClaimLaunch(build_started, last_eligible)

    def verify_status(number, expected, *, pending=None):
        # The PR-open event owns In Review. Never replay a status command if
        # that event is lost; leave the artifacts for the owner to reconcile.
        if expected == "In Progress" and not started:
            if number != issue or intent is None or intent["verified_at"] is None:
                raise BoardError(f"#{issue}: there is no verified claim from this invocation")
            project.require_claim_command(number, intent["command"])
            return require_status(project, number, expected, observe=observe)
        require_status(project, number, expected, pending=pending)

    try:
        callbacks = dict(claim=claim, verify_status=verify_status)
        if replenish_selection is not None:
            callbacks["before_review"] = lambda state, pr: queue.signal(state, issue, pr, project.number)
        result = execute(args, **callbacks)
        if result != 0:
            raise runner.Blocked(f"Single-issue runner exited {result}; inspect its state and transcripts.")
        if not started:
            raise BoardError(f"#{issue}: runner returned without a confirmed Build start")
    except runner.ReviewUnableToVerify as error:
        if not started:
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
        if started:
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
        if not started:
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
                project.require_claim_command(issue, intent["command"])
                current = None
                require_status(project, issue, "In Progress")
                attempted_block = True
                project.post(issue, "Blocked")
                require_status(project, issue, "Blocked", pending="In Progress")
                disposition = "Verified Project status transition to **Blocked**."
            else:
                disposition = blocker.preserved_status(current)
                print(f"#{issue}: preserving Project status {current}; owner triage required.", file=sys.stderr)
        except (BoardError, board.ReadError, OSError) as status_error:
            disposition = ("The Project status transition to Blocked could not be verified."
                           if attempted_block else blocker.preserved_status(
                               getattr(status_error, "observed", None) or current))
            blocker.publish(issue, error, disposition)
            raise
        blocker.publish(issue, error, disposition)
        return 1
    finally:
        if intent is not None and not started:
            error = sys.exc_info()[1]
            reason = str(error) or "Claim interrupted or Build start not confirmed."
            try:
                if path.is_file():
                    record(stop_reason=reason)
            except (OSError, ValueError):
                print(f"#{issue}: could not update claim evidence at {path}.", file=sys.stderr)
            command = intent["command"]
            identity = (f"command #{command['id']} posted at {command['created_at']}"
                        if command else "command write unconfirmed")
            print(f"#{issue}: {claim_from} → In Progress; intent {intent['intent_at']}; {identity}; "
                  f"last observed {intent['last_observed_status']}; no confirmed Build start. {reason}\n"
                  f"Inspect the card and Actions with tools/run_ready.py --reconcile-claim {issue}. "
                  f"Evidence: {path}. Do not replay the command.", file=sys.stderr)
    return 0


def require_main(repo):
    branch = runner.run_cmd(["git", "branch", "--show-current"], repo)
    if branch != runner.BASE_BRANCH:
        raise runner.Blocked(f"Live Ready runs require the primary checkout on {runner.BASE_BRANCH}; "
                             f"found {branch or 'detached HEAD'}.")


def reconcile_claim(repo, project, issue):
    """Report evidence for owner triage; never issue a command or dispatch."""
    run_home = repo.parent / f".{repo.name}-agent-runs"
    path = runner.claim_record_path(run_home, issue)
    build_confirmed = False
    try:
        intent = json.loads(path.read_text())
    except FileNotFoundError:
        print(f"#{issue}: no current claim record; whether Build started is unknown.")
    else:
        print(f"Claim evidence at {path}:\n{json.dumps(intent, indent=2, sort_keys=True)}")
        if not isinstance(intent, dict) or (intent.get("issue"), intent.get("project")) != (issue, project.number):
            raise runner.Blocked("Claim evidence does not match this issue and Project.")
        build_confirmed = bool(intent.get("build_started_at"))
        print("Build start confirmed." if build_confirmed else "No confirmed Build start.")

    local = selector.local_work().get(issue)
    refs = runner.run_cmd(["git", "for-each-ref", "--format=%(refname:short)", "refs/heads/agent"], repo)
    branches = [ref for ref in refs.splitlines() if selector.branch_issue(ref) == issue]
    print(f"Local runner evidence: {local or '(no current run or registered worktree found)'}")
    print(f"Local assignment branches: {', '.join(branches) or '(none found)'}")
    for history in sorted(run_home.glob(f"{path.stem}-history-*.json")):
        print(f"Historical claim evidence (not authorization): {history}")
    for history in sorted(run_home.glob(f"issue-{issue}-history-*")):
        print(f"Historical run evidence (not authorization): {history}")
    linked = selector.issue_pr_exclusion(board.gh_json, issue)
    prs = [f"#{pr['number']}" for pr, links in selector.open_prs(board.gh_json)
           if issue in links or selector.branch_issue(pr["headRefName"]) == issue]
    print(f"Open PR evidence: {linked or ', '.join(prs) or '(none found)'}")
    current = project.status(issue)
    print(f"Current native Project status: {current}")
    if current == "Done":
        print("Preserve Done; do not reopen it for claim reconciliation.")
    elif build_confirmed or local or branches or linked or prs:
        print("Preserve retained work. Use owner-supervised retained-worktree recovery or existing PR review.")
    else:
        print("No current work found by this check. Inspect Actions, issue comments, historical artifacts "
              "and other hosts before deciding whether the claim never started. Only the owner can confirm "
              "a return to Ready.")
    return 0


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--model", help="explicit OpenAI model ID from OpenCode")
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--dry-run", action="store_true", help="show one read-only snapshot without agents")
    mode.add_argument("--continuous", action="store_true", help="keep processing approved Ready work until stopped")
    mode.add_argument("--reconcile-claim", type=int, metavar="ISSUE", help="inspect a claim and retained work, read-only")
    parser.add_argument("--poll-seconds", type=int, help="continuous idle interval in seconds (1–3600, default 60)")
    parser.add_argument("--claim-wait-seconds", type=int,
                        help=f"In Progress verification window (1–1800, default {CLAIM_WAIT_SECONDS})")
    parser.add_argument("--expect-issue", type=int, help="refuse a different issue than the one you prepared")
    parser.add_argument("--replenish-ready", action="store_true",
                        help="opt in to the last-assignment PR signal for Project 2")
    args = parser.parse_args(argv)
    if args.reconcile_claim is not None:
        if args.reconcile_claim < 1 or any(value is not None for value in (
            args.model, args.expect_issue, args.poll_seconds, args.claim_wait_seconds,
        )):
            parser.error("--reconcile-claim requires a positive issue number and no launch options")
    elif args.model is None:
        parser.error("provide --model for Ready selection or execution")
    if args.claim_wait_seconds is not None and (args.dry_run or not 1 <= args.claim_wait_seconds <= 1800):
        parser.error("--claim-wait-seconds requires a live run and must be between 1 and 1800")
    if args.continuous and args.expect_issue is not None:
        parser.error("--expect-issue cannot be combined with --continuous; use it with a single assignment or preview")
    if args.poll_seconds is not None and (not args.continuous or not 1 <= args.poll_seconds <= 3600):
        parser.error("--poll-seconds requires --continuous and must be between 1 and 3600")
    try:
        project_number = board.configured_project()
    except ValueError as error:
        parser.error(str(error))
    if args.replenish_ready and (args.dry_run or args.reconcile_claim is not None
                                 or project_number != queue.PROJECT):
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
        repo = Path.cwd()
        trees = runner.registered_worktrees(repo)
        if not trees or trees[0]["path"] != repo:
            checkout = " on main" if not args.dry_run and args.reconcile_claim is None else ""
            raise runner.Blocked(f"Run from the primary The-Producer repository root{checkout}, not a linked worktree.")
        origin = runner.run_cmd(["git", "remote", "get-url", "origin"], repo)
        if not re.search(rf"github\.com[:/]{re.escape(board.REPOSITORY)}(?:\.git)?$", origin, re.I):
            raise runner.Blocked(f"Origin is not {board.REPOSITORY}.")
        run_home = repo.parent / f".{repo.name}-agent-runs"
        if args.reconcile_claim is not None:
            with pilot_lock(run_home, read_only=True):
                return reconcile_claim(repo, Project(project_number), args.reconcile_claim)
        model = runner.require_model(args.model)
        if not args.dry_run:
            require_main(repo)
        if args.dry_run:
            issue = snapshot()
            if issue is not None:
                print(f"DRY RUN: would claim #{issue} for model {model}. No writes or agent sessions.")
            return 0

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
                               claim_wait_seconds=args.claim_wait_seconds or CLAIM_WAIT_SECONDS,
                               replenish_selection=select_issues if args.replenish_ready else None)
                if code or not args.continuous:
                    return code
    except (runner.Blocked, board.ReadError, selector.SelectionError, OSError, ValueError) as error:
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
