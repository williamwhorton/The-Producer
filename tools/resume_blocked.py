#!/usr/bin/env python3
"""Supervise one owner-authorized Build attempt in a retained blocked worktree."""

import argparse
import datetime as dt
import hashlib
import json
from pathlib import Path
import re
import secrets
import stat
import sys

if __name__ == "__main__":
    sys.dont_write_bytecode = True

if __package__:
    from . import orchestrate as runner, read_ready as board, ready_selection as selector, run_ready
else:
    import orchestrate as runner
    import read_ready as board
    import ready_selection as selector
    import run_ready


POLICY_PATHS = (".opencode", "opencode.json", "opencode.jsonc", "AGENTS.md")
ORIGIN_URL = rf"(?:https://github\.com/|ssh://git@github\.com/|git@github\.com:){re.escape(runner.REPOSITORY)}(?:\.git)?"
SHA = r"[0-9a-f]{40}"


def git(repo, *args):
    return runner.run_cmd(["git", "--no-optional-locks", *args], repo)


def untracked_snapshot(dev):
    # Use NUL-delimited paths, including names with leading spaces or newlines.
    paths = runner.run_cmd(["git", "--no-optional-locks", "ls-files", "--others",
                            "--exclude-standard", "-z"], dev, strip_output=False)
    files = []
    for name in paths.split("\0")[:-1]:
        path = dev / name
        mode = path.lstat().st_mode
        if stat.S_ISLNK(mode):
            value = str(path.readlink())
        elif stat.S_ISREG(mode):
            digest = hashlib.sha256()
            with path.open("rb") as handle:
                for chunk in iter(lambda: handle.read(1024 * 1024), b""):
                    digest.update(chunk)
            value = digest.hexdigest()
        else:
            raise runner.Blocked(f"Cannot snapshot untracked special file or nested checkout: {name!r}")
        files.append((name, mode, value))
    return files


def blocked_state(directory, issue, model):
    file = directory / "state.json"
    if directory.is_symlink() or not file.is_file() or file.is_symlink():
        raise runner.Blocked(f"Missing or unsafe state file: {file}")
    try:
        state = json.loads(file.read_text())
    except ValueError as error:
        raise runner.Blocked(f"Invalid state file: {file}") from error
    if (not isinstance(state, dict) or type(state.get("issue")) is not int or state["issue"] != issue
            or state.get("phase") != "blocked" or state.get("approved_by_human") is not True
            or state.get("model") != model or not selector.valid_name(state.get("reason"))):
        raise runner.Blocked(f"Expected authorized blocked state for #{issue} and the same model: {file}")
    if any(state.get(key) for key in ("pr", "head_sha", "review_worktree", "review_worktrees", "last_verdict")):
        raise runner.Blocked("Retained state indicates a PR or review; use the existing PR recovery path.")
    return state


def retained_run(run_home, issue, model):
    original = run_home / f"issue-{issue}"
    states = [original, *sorted(run_home.glob(f"issue-{issue}-resume-*"))]
    branch, dev, evidence = None, None, None
    history = []
    for directory in states:
        state = blocked_state(directory, issue, model)
        if directory == original:
            branch = state.get("branch")
            if not isinstance(branch, str) or selector.branch_issue(branch) != issue:
                raise runner.Blocked("Retained branch does not identify the assigned issue.")
            path = state.get("development_worktree")
            if not isinstance(path, str) or path != str(Path(path).resolve()):
                raise runner.Blocked("Retained state lacks a canonical absolute worktree path.")
            dev = Path(path)
        if state.get("branch") != branch or state.get("development_worktree") != str(dev):
            raise runner.Blocked(f"Conflicting retained identity in {directory}.")
        log = directory / "developer-0.log"
        if log.is_symlink() or (log.exists() and not log.is_file()):
            raise runner.Blocked(f"Unsafe failure transcript: {log}")
        if log.is_file() and log.stat().st_size:
            evidence = log
        history.append(state)
    if evidence is None:
        raise runner.Blocked("No retained Build transcript to inspect; reconcile the failure manually.")
    return branch, dev, states[-1], evidence, history


def approved_scope(repo, issue):
    details = runner.issue_details(issue, repo)
    native, fields, blockers = board.ready_issue(issue)
    url = f"https://github.com/{runner.REPOSITORY}/issues/{issue}"
    if (details["url"] != url or native["html_url"] != url or native["number"] != issue
            or any(native[key] != details[key] for key in ("title", "body"))):
        raise runner.Blocked("GitHub issue identity or scope could not be verified across reads.")
    reason = selector.exclusion(native, fields, blockers)
    if reason:
        raise runner.Blocked(f"#{issue} is not authorized for implementation: {reason}")
    links = {blocker.get("html_url") for blocker in blockers}
    if len(links) != len(blockers) or url in links:
        raise runner.Blocked(f"#{issue}: ambiguous or self-referencing native prerequisites.")
    waits = selector.dependency_waits(blockers, board.gh_json, {})
    if waits:
        raise runner.Blocked("; ".join(f"{label}: {reason}" for (_, label), reason in waits.items()))
    return (details, native["type"]["name"], selector.native_option(fields, "Priority"),
            selector.native_options(fields, "Workstream", allow_multiple=True), sorted(links))


def refuse_prs(repo, issue, branch):
    runner.existing_prs(issue, repo)
    history = runner.json_cmd(["gh", "pr", "list", "--repo", runner.REPOSITORY,
                               "--state", "all", "--head", branch, "--json", "number"], repo)
    if history != []:
        raise runner.Blocked("The retained branch has a PR or could not be verified; use PR recovery.")
    for pr, links in selector.open_prs(board.gh_json):
        if issue in links or selector.branch_issue(pr["headRefName"]) == issue:
            raise runner.Blocked(f"Competing PR #{pr['number']}; use the existing PR recovery path.")
    reason = selector.issue_pr_exclusion(board.gh_json, issue)
    if reason:
        raise runner.Blocked(reason)


def refuse_hidden_index_entries(dev):
    entries = runner.run_cmd(["git", "--no-optional-locks", "ls-files", "-v", "-z"],
                             dev, strip_output=False)
    # ls-files -v uses S for skip-worktree and lowercase tags for assume-unchanged.
    for entry in entries.split("\0"):
        if entry and (entry[0] == "S" or entry[0].islower()):
            raise runner.Blocked(f"Retained index flags can hide changes to {entry[2:]!r}; "
                                 "inspect and reconcile the checkout before continuing.")


def checkout_snapshot(repo, issue, branch, dev):
    if dev.parent != repo.parent or not re.fullmatch(
            rf"{re.escape(repo.name)}-agent-{issue}-.+", dev.name):
        raise runner.Blocked("Retained development worktree is outside the runner's assigned paths.")
    ref = f"refs/heads/{branch}"
    git(repo, "check-ref-format", ref)
    trees = runner.registered_worktrees(repo)
    matching = []
    for tree in trees:
        other = tree["path"]
        if (selector.branch_issue(tree.get("branch", "").removeprefix("refs/heads/")) == issue
                or other == dev or (other.parent == repo.parent and re.fullmatch(
                    rf"{re.escape(repo.name)}-(?:agent|review|issue)-{issue}(?:-.+)?", other.name))):
            matching.append(tree)
    if (len(matching) != 1 or matching[0]["path"] != dev or matching[0].get("branch") != ref
            or {"locked", "prunable"} & matching[0].keys()):
        raise runner.Blocked("Expected exactly the registered, available development worktree; "
                             "reconcile competing, stale or mismatched checkouts.")
    if runner.worktree_in_use(dev):
        raise runner.Blocked(f"An active process is using {dev}.")
    runner.verify_checkout(dev, expected_branch=branch)
    common_dir = ("rev-parse", "--path-format=absolute", "--git-common-dir")
    if git(dev, *common_dir) != git(repo, *common_dir):
        raise runner.Blocked("The retained checkout belongs to a different Git repository.")
    head = git(dev, "rev-parse", "HEAD")
    if not re.fullmatch(SHA, head) or matching[0].get("HEAD") != head:
        raise runner.Blocked("Retained HEAD changed or could not be verified.")
    for operation in ("MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD", "BISECT_START", "rebase-apply",
                      "rebase-merge", "sequencer", "index.lock"):
        if Path(git(dev, "rev-parse", "--path-format=absolute", "--git-path", operation)).exists():
            raise runner.Blocked(f"Retained checkout has an unfinished Git operation ({operation}).")
    refs = git(repo, "for-each-ref", "--format=%(refname)", "refs/heads/agent").splitlines()
    if [name for name in refs if selector.branch_issue(name.removeprefix("refs/heads/")) == issue] != [ref]:
        raise runner.Blocked("Competing local branch for the assigned issue.")

    for options in ([], ["--push"]):
        if not re.fullmatch(ORIGIN_URL, git(dev, "remote", "get-url", *options, "--all", "origin")):
            raise runner.Blocked("Retained origin must fetch and push to the intended GitHub repository.")
    main_ref = f"refs/heads/{runner.BASE_BRANCH}"
    remote = {}
    prefix = f"refs/heads/agent/issue-{issue}"
    remote_refs = git(dev, "ls-remote", "--heads", "origin", main_ref, prefix, f"{prefix}-*", f"{prefix}/*")
    for line in remote_refs.splitlines():
        oid, separator, name = line.partition("\t")
        if not separator or not re.fullmatch(SHA, oid) or name in remote:
            raise runner.Blocked("Ambiguous remote branch advertisement.")
        remote[name] = oid
    if any(name != ref and selector.branch_issue(name.removeprefix("refs/heads/")) == issue
           for name in remote):
        raise runner.Blocked("Competing remote branch for the assigned issue.")
    main = remote.get(main_ref)
    if not main or git(repo, "rev-parse", "HEAD") != main:
        raise runner.Blocked("Primary main is not current with GitHub; reconcile it separately.")
    try:
        git(dev, "merge-base", "--is-ancestor", main, head)
        if ref in remote:
            git(dev, "merge-base", "--is-ancestor", remote[ref], head)
    except runner.Blocked as error:
        raise runner.Blocked("Current main or the published issue branch is not a verified ancestor "
                             "of retained HEAD. Reconcile separately without discarding edits.") from error

    refuse_hidden_index_entries(dev)
    diff = ("diff", "--no-ext-diff", "--no-textconv")
    if (git(dev, *diff, "--name-only", main, "--", *POLICY_PATHS)
            or git(dev, *diff, "--cached", "--name-only", main, "--", *POLICY_PATHS)
            or git(dev, *diff, "--name-only", main, head, "--", *POLICY_PATHS)
            or git(dev, "ls-files", "--others", "--", *POLICY_PATHS)):
        raise runner.Blocked("Retained OpenCode policy or agent instructions differ from trusted main.")
    if git(dev, "ls-files", "--unmerged"):
        raise runner.Blocked("Retained index contains unresolved conflicts.")
    status = git(dev, "status", "--short", "--untracked-files=all")
    return (head, main, remote.get(ref), status, git(dev, *diff, "--binary"),
            git(dev, *diff, "--cached", "--binary"), git(dev, *diff, "--stat", main, head),
            untracked_snapshot(dev))


def resume(args, repo, run_home, project):
    issue, model = args.issue, runner.require_model(args.model)
    runner.primary_checkout(repo)
    runner.verify_checkout(repo, expected_branch=runner.BASE_BRANCH)
    if git(repo, "status", "--porcelain", "--untracked-files=all") or git(
            repo, "ls-files", "--others", "--", *POLICY_PATHS):
        raise runner.Blocked("Recovery requires a clean primary main with trusted OpenCode policy.")
    runner.refuse_active_work(repo, run_home)
    branch, dev, previous, evidence, history = retained_run(run_home, issue, model)
    info = runner.preflight(repo, issue, model, allow_open_pr=True)
    if not selector.owner_login(board.gh_json("GitHub recovery identity", "--method", "GET", "user")):
        raise runner.Blocked(f"Recovery requires gh authentication as {board.OWNER}.")
    scope = approved_scope(repo, issue)
    if scope[0] != info or history[0].get("title") != info["title"]:
        raise runner.Blocked("Issue scope or title differs from the retained assignment; reconcile manually.")
    refuse_prs(repo, issue, branch)
    snapshot = checkout_snapshot(repo, issue, branch, dev)
    head, main, remote_head, status, _, _, committed, _ = snapshot
    run_ready.require_status(project, issue, "Blocked")
    token = hashlib.sha256(json.dumps([scope, project.number, branch, str(dev), snapshot, history],
                                      sort_keys=True).encode()).hexdigest()
    print(f"Retained branch: {branch}\nWorktree: {dev}\nHEAD: {head}\nRemote main: {main}"
          f"\nRemote branch: {remote_head or '(not published)'}\nPrevious attempt: {previous}"
          f"\nFailure: {history[-1]['reason']}\nTranscript to inspect: {evidence}"
          f"\nCommitted diff summary:\n{committed or '(none)'}"
          f"\nPending changes:\n{status or '(none)'}", flush=True)
    if args.dry_run:
        print(f"Preview token: {token}\nNo fetch, checkout changes, status writes or agent sessions.")
        return 0
    if args.approve_resume != token:
        raise runner.Blocked("Authorized preview is stale or mismatched; inspect a fresh dry run.")
    if "--standalone" not in runner.run_cmd(["opencode", "run", "--help"], repo):
        raise runner.Blocked("Installed OpenCode does not advertise the required standalone flag.")
    models = runner.run_cmd(["opencode", "models"], repo).splitlines()
    if model.split("#", 1)[0] not in models:
        raise runner.Blocked("The retained model is unavailable; do not switch models or payment routes.")

    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    attempt = f"{issue}-{stamp}-{secrets.token_hex(3)}"
    state_dir = run_home / f"issue-{issue}-resume-{attempt}"
    reviewer = repo.parent / f"{repo.name}-review-{attempt}-resume"
    state_dir.mkdir(exist_ok=False)
    state_file = state_dir / "state.json"
    runner.write_state(state_file, issue=issue, title=info["title"], model=model, branch=branch,
                       development_worktree=str(dev), approved_by_human=True, phase="preparing_resume",
                       previous_attempt=str(previous), failure_transcript=str(evidence),
                       preview_token=token, authorized_head=head, main_at_start=main,
                       remote_head_at_start=remote_head)
    print(f"Recovery state/logs: {state_dir}", flush=True)
    timeout = args.timeout_minutes * 60

    def recheck(number):
        if approved_scope(repo, number) != scope:
            raise run_ready.BoardError("Approved issue scope or native prerequisites changed.")
        refuse_prs(repo, number, branch)
        return selector.Selection([number], [])

    def execute(_args, *, claim, verify_status):
        claim(issue)
        if checkout_snapshot(repo, issue, branch, dev) != snapshot:
            raise runner.Blocked("Retained checkout or remote refs changed during authorization.")
        recheck(issue)
        verify_status(issue, "In Progress")
        prompt = runner.developer_prompt(issue, branch, dev) + (
            f"\nThis is supervised recovery in the existing checkout at {head}. Verify HEAD before editing. "
            "Inspect the committed, staged and unstaged diffs and untracked paths before continuing. "
            "Preserve and integrate prior work within the approved scope; stop on ambiguous edits. "
            "Do not reset, clean, stash, rebase, amend prior commits, overwrite unrelated work, "
            "or open another branch or worktree. The host owns status; do not post status commands. "
            "Stop if the model fails or if a PR already exists. Do not change permissions or billing."
        )
        runner.write_state(state_file, phase="developing")
        runner.run_agent(["opencode", "run", "--standalone", "--agent", "build", "--model",
                          model, prompt], dev, state_dir / "developer-0.log", timeout)
        runner.verify_checkout(dev, expected_branch=branch)
        pr = runner.pr_details(branch, issue, repo)
        sha = pr["headRefOid"]
        runner.write_state(state_file, phase="preparing_review", pr=pr["url"], head_sha=sha)
        refuse_hidden_index_entries(dev)
        if (pr.get("isCrossRepository") is not False or git(dev, "rev-parse", "HEAD") != sha
                or git(dev, "status", "--porcelain", "--untracked-files=all")):
            raise runner.Blocked("Review requires the same-repository PR at retained HEAD with no pending edits.")
        git(dev, "merge-base", "--is-ancestor", head, sha)
        if git(repo, "diff", "--name-only", main, sha, "--", *POLICY_PATHS):
            raise runner.Blocked("PR changed trusted policy or agent instructions; use supervised review.")
        if approved_scope(repo, issue) != scope:
            raise run_ready.BoardError("Issue scope changed during Build; reconcile before review.")
        verify_status(issue, "In Review", pending="In Progress")
        verdict = runner.run_independent_review(repo, reviewer, state_dir, issue, pr, model, timeout)
        runner.write_state(state_file, last_verdict=verdict)
        if verdict != "APPROVE":
            raise runner.Blocked(f"Independent review returned {verdict}; preserve the PR for owner triage.")
        verify_status(issue, "In Review")
        if runner.pr_details(branch, issue, repo) != pr or approved_scope(repo, issue) != scope:
            raise runner.Blocked("PR or approved scope changed during independent review; verdict is stale.")
        runner.write_state(state_file, phase="ready_for_human_acceptance")
        print(f"READY FOR YOUR ACCEPTANCE: {pr['url']} at {sha}; independent {verdict}. "
              f"Logs: {state_dir}. Human acceptance and merge remain required.", flush=True)
        return 0

    def recorded_execute(invocation, *, claim, verify_status):
        try:
            return execute(invocation, claim=claim, verify_status=verify_status)
        except (Exception, KeyboardInterrupt) as exc:
            runner.record_failure(state_file, exc)
            if not isinstance(exc, KeyboardInterrupt):
                runner.find_failure_pr(exc, branch, issue, repo)
            raise

    def verify_before_block(number):
        try:
            refuse_prs(repo, number, branch)
        except (runner.Blocked, board.ReadError, selector.SelectionError, OSError, ValueError,
                AttributeError, KeyError, TypeError) as error:
            raise run_ready.BoardError(
                f"#{number}: cannot confirm there is no PR ({error}). Preserving Project status; "
                "verify the PR and use existing PR recovery if one exists."
            ) from error

    return run_ready.run_one(args, project, recheck, recorded_execute, claim_from="Blocked",
                             verify_before_block=verify_before_block)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("issue", type=int)
    parser.add_argument("--model", required=True, help="same verified ChatGPT-connected model as the retained run")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--dry-run", action="store_true", help="read-only preflight and preview token")
    mode.add_argument("--approve-resume", metavar="TOKEN", help="authorize one attempt for the inspected preview")
    parser.add_argument("--timeout-minutes", type=int, default=60)
    args = parser.parse_args(argv)
    if args.issue < 1 or not 1 <= args.timeout_minutes <= 180:
        parser.error("provide a positive issue number and a timeout of 1–180 minutes")
    repo = Path.cwd()
    run_home = repo.parent / f".{repo.name}-agent-runs"
    try:
        project = run_ready.Project(board.configured_project())
        runner.primary_checkout(repo)
        if run_home.is_symlink():
            raise runner.Blocked("Runner audit directory must not be a symlink.")
        with runner.pilot_lock(run_home, read_only=args.dry_run):
            return resume(args, repo, run_home, project)
    except (runner.Blocked, board.ReadError, selector.SelectionError, OSError, ValueError) as error:
        print(f"BLOCKED: {error}", file=sys.stderr)
    except (AttributeError, KeyError, TypeError):
        print("BLOCKED: unexpected GitHub API or local state shape; verify before proceeding.", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(run_ready.cli(main))
