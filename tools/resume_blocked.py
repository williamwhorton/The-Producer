#!/usr/bin/env python3
"""Supervise reconciliation or one Build attempt in a retained blocked worktree."""

import argparse
from dataclasses import asdict, dataclass
import datetime as dt
import hashlib
import json
from pathlib import Path, PurePosixPath
import re
import secrets
from shlex import quote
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


def git(repo, *args, **options):
    return runner.run_cmd(["git", "--no-optional-locks", *args], repo, **options)


@dataclass(frozen=True)
class Checkout:
    head: str
    main: str
    published: str | None
    merge_base: str
    committed: str
    status: str
    unstaged: str
    staged: str
    untracked: list

    @property
    def needs_merge(self):
        return self.merge_base != self.main

    @property
    def pending(self):
        return self.staged, self.unstaged, self.untracked


def untracked_paths(dev, *, include_ignored=False):
    # Use NUL-delimited paths, including names with leading spaces or newlines.
    excludes = () if include_ignored else ("--exclude-standard",)
    return git(dev, "ls-files", "--others", *excludes, "-z", nul_delimited=True).split("\0")[:-1]


def untracked_snapshot(dev, paths):
    files = []
    for name in paths:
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


def reconciliation_history(run_home, issue, branch, dev):
    audits = sorted(run_home.glob(f"issue-{issue}-reconcile-*"))
    for audit in audits:
        state_file = audit / "state.json"
        message = (f"Unresolved reconciliation at {state_file}. The owner must inspect and resolve "
                   "the retained checkout and archive the audit as described in "
                   "docs/agent-orchestration.md before taking a fresh preview.")
        if audit.is_symlink() or not audit.is_dir():
            raise runner.Blocked(message)
        if audit.name.endswith("-owner-resolved"):
            continue
        if state_file.is_symlink() or not state_file.is_file():
            raise runner.Blocked(message)
        try:
            state = json.loads(state_file.read_text())
        except (OSError, ValueError) as error:
            raise runner.Blocked(message) from error
        if (not isinstance(state, dict) or state.get("issue") != issue or state.get("branch") != branch
                or state.get("development_worktree") != str(dev)):
            raise runner.Blocked(message)
        # Older blocked audits lack the marker, so cannot prove Git never ran.
        if state.get("phase") != "reconciled" and not (
                state.get("phase") == "blocked" and state.get("merge_started") is False):
            raise runner.Blocked(message)
    return [audit.name for audit in audits]


def approved_scope(repo, issue):
    details = runner.issue_details(issue, repo)
    return board.verified_scope(issue, details)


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


def require_current_primary_main(repo, main):
    local = git(repo, "rev-parse", "HEAD")
    if local == main:
        return
    try:
        git(repo, "cat-file", "-e", f"{main}^{{commit}}")
    except runner.Blocked as error:
        raise runner.Blocked(f"GitHub main {main} is not available locally. Run git fetch origin main "
                             "from the primary checkout, then preview again to diagnose its ancestry.") from error
    local_only, remote_only = git(repo, "rev-list", "--left-right", "--count", f"{local}...{main}").split()
    if local_only == "0" and remote_only != "0":
        raise runner.Blocked(f"Primary main {local} is behind GitHub main {main}. From the clean primary "
                             "checkout, run git pull --ff-only origin main, then preview again.")
    inspect = f"Run git log --left-right --oneline HEAD...{main} from the primary checkout."
    if remote_only == "0" and local_only != "0":
        raise runner.Blocked(f"Primary main {local} is ahead of GitHub main {main}. {inspect} "
                             "Preserve the local commits and decide how to handle them with the owner.")
    if local_only != "0" and remote_only != "0":
        raise runner.Blocked(f"Primary main {local} has diverged from GitHub main {main}. {inspect} "
                             "Reconcile both histories with the owner before previewing again.")
    raise runner.Blocked(f"Cannot verify the ancestry of primary main {local} and GitHub main {main}. {inspect}")


def checkout_snapshot(repo, issue, branch, dev, *, reconcile=False, pending_paths=None):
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
    if not main:
        raise runner.Blocked("GitHub did not advertise main; verify origin before continuing.")
    require_current_primary_main(repo, main)
    published = remote.get(ref)
    if published:
        try:
            git(dev, "cat-file", "-e", f"{published}^{{commit}}")
        except runner.Blocked as error:
            raise runner.Blocked(f"Published branch {branch} at {published} is missing locally. "
                                 f"From the primary checkout, run git fetch origin {quote(branch)} "
                                 "and inspect its relationship to retained HEAD before previewing again.") from error
        try:
            git(dev, "merge-base", "--is-ancestor", published, head)
        except runner.Blocked as error:
            raise runner.Blocked(f"Published branch {branch} at {published} is not a verified ancestor "
                                 f"of retained HEAD {head}. Inspect and reconcile the two histories "
                                 "under owner supervision; do not force-push.") from error
    try:
        bases = git(dev, "merge-base", "--all", main, head).splitlines()
    except runner.Blocked as error:
        raise runner.Blocked("Cannot verify shared history between current main and retained HEAD. "
                             "Inspect the histories separately before merging.") from error
    if len(bases) != 1 or not re.fullmatch(SHA, bases[0]):
        raise runner.Blocked("Cannot verify a unique common base with main; inspect the histories separately.")
    base = bases[0]

    refuse_hidden_index_entries(dev)
    diff = ("diff", "--no-ext-diff", "--no-textconv", "--ignore-submodules=none")
    if (git(dev, *diff, "--name-only", main, "--", *POLICY_PATHS)
            or git(dev, *diff, "--cached", "--name-only", main, "--", *POLICY_PATHS)
            or git(dev, *diff, "--name-only", main, head, "--", *POLICY_PATHS)
            or git(dev, *diff, "--name-only", base, main, "--", *POLICY_PATHS)
            or git(dev, "ls-files", "--others", "--", *POLICY_PATHS)):
        raise runner.Blocked("Trusted OpenCode policy or agent instructions changed. Inspect the policy "
                             "diffs with the owner before reconciling; recovery cannot approve policy changes.")
    if git(dev, "ls-files", "--unmerged"):
        raise runner.Blocked("Retained index contains unresolved conflicts.")
    if base != main and not reconcile:
        raise runner.Blocked(f"Current main advanced to {main}; retained HEAD {head} has verified "
                             "history but does not contain it. Run --reconcile-preview, then take "
                             "a fresh --dry-run after owner-authorized reconciliation.")
    return Checkout(head, main, published, base, git(dev, *diff, "--stat", main, head),
                    git(dev, "status", "--porcelain=v1", "--untracked-files=all",
                        "--ignore-submodules=none", strip_output=False).removesuffix("\n"),
                    git(dev, *diff, "--binary", nul_delimited=True),
                    git(dev, *diff, "--cached", "--binary", nul_delimited=True),
                     untracked_snapshot(dev, untracked_paths(dev) if pending_paths is None else pending_paths))


def merge_tree(dev, snapshot):
    # This writes Git objects, so run it only after approval, under the runner lock.
    # Checking the actual merge result also covers paths produced by rename detection.
    tree = git(dev, "merge-tree", "--write-tree", snapshot.head, snapshot.main,
               timeout=120).partition("\n")[0]
    if not re.fullmatch(SHA, tree):
        raise runner.Blocked("Git did not return a verifiable merge tree.")
    if git(dev, "diff", "--name-only", "--ignore-submodules=none", snapshot.main, tree,
           "--", *POLICY_PATHS):
        raise runner.Blocked("The merge result would change trusted OpenCode policy or agent instructions.")
    return tree


def refuse_untracked_collisions(dev, head, tree):
    changed = {PurePosixPath(path) for path in git(
        dev, "diff", "--name-only", "--no-renames", "-z", head, tree,
        nul_delimited=True).split("\0")[:-1]}
    changed_dirs = {parent for path in changed for parent in path.parents}
    # Include ignored files: Git's overwrite protection can depend on ignore rules
    # that the merge itself is changing.
    paths = untracked_paths(dev, include_ignored=True)
    for name in paths:
        path = PurePosixPath(name)
        if path in changed or path in changed_dirs or changed.intersection(path.parents):
            raise runner.Blocked(f"Merge would touch a local untracked or ignored path: {name!r}.")
    return set(paths)


def reconcile_checkout(args, repo, run_home, branch, dev, snapshot, token, previous, evidence, recheck):
    if not snapshot.needs_merge:
        raise runner.Blocked("Retained HEAD already contains current main. Use the standard --dry-run.")
    kind = "fast-forward" if snapshot.merge_base == snapshot.head else "merge commit"
    dev_git = f"git -C {quote(str(dev))}"
    print(f"Plan: merge pinned main {snapshot.main} into {branch} ({kind} if successful).\n"
          "Git will check for merge conflicts and overlapping local work. "
          "Ignored files are protected; no push or Build is part of this operation.", flush=True)
    if snapshot.staged:
        raise runner.Blocked(f"Git merge cannot reliably preserve a staged index. Review it with "
                             f"{dev_git} diff --cached. If those edits are ready to commit, "
                             f"run {dev_git} commit -m 'Preserve staged assignment work' "
                             "to retain them in history without staging unstaged or untracked edits; "
                             "then take a new reconciliation preview.")
    if args.reconcile_preview:
        print(f"Reconciliation token: {token}\nNo fetch, checkout changes, status writes or agent sessions.")
        return 0
    if args.approve_reconcile != token:
        raise runner.Blocked("Reconciliation preview is stale or mismatched; run --reconcile-preview again.")

    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%S%fZ")
    audit = run_home / f"issue-{args.issue}-reconcile-{stamp}-{secrets.token_hex(3)}"
    audit.mkdir()
    state = audit / "state.json"
    runner.write_state(state, phase="reconciling", issue=args.issue, model=args.model, branch=branch,
                       development_worktree=str(dev), previous_attempt=str(previous),
                       failure_transcript=str(evidence), preview_token=token,
                       authorized_head=snapshot.head, main_at_start=snapshot.main,
                       remote_head_at_start=snapshot.published, pending_paths=snapshot.status,
                       merge_started=False)
    print(f"Reconciliation audit: {state}", flush=True)
    try:
        tree = merge_tree(dev, snapshot)
        recheck(args.issue)
        if checkout_snapshot(repo, args.issue, branch, dev, reconcile=True) != snapshot:
            raise runner.Blocked("Retained checkout or remote refs changed before merge.")
        existing_untracked = refuse_untracked_collisions(dev, snapshot.head, tree)
        # Record the boundary before invoking Git so a killed process still leaves evidence.
        runner.write_state(state, merge_started=True)
        git(dev, "-c", "core.hooksPath=/dev/null", "-c", "rerere.enabled=false",
            "-c", "submodule.recurse=false", "merge",
            "--ff", "--no-edit", "--no-autostash", "--no-overwrite-ignore", "--strategy=ort",
            snapshot.main, timeout=120)
        # Compare the original pending paths even if the merged ignore rules now hide them.
        pending_paths = [name for name, _, _ in snapshot.untracked]
        result = checkout_snapshot(repo, args.issue, branch, dev, pending_paths=pending_paths)
        if (result.main != snapshot.main or result.published != snapshot.published
                or result.pending != snapshot.pending
                or set(untracked_paths(dev)).difference(existing_untracked)):
            raise runner.Blocked("Remote refs or pending work changed during reconciliation.")
        if snapshot.merge_base == snapshot.head:
            expected_head = result.head == snapshot.main
        else:
            parents = git(dev, "rev-list", "--parents", "-n", "1", result.head).split()
            expected_head = parents == [result.head, snapshot.head, snapshot.main]
        if not expected_head or git(dev, "rev-parse", f"{result.head}^{{tree}}") != tree:
            raise runner.Blocked("Reconciled HEAD does not match the authorized Git operation.")
        runner.write_state(state, phase="reconciled", reconciled_head=result.head)
    except (runner.Blocked, board.ReadError, selector.SelectionError, OSError, ValueError,
            AttributeError, KeyError, TypeError, KeyboardInterrupt) as error:
        runner.record_failure(state, error)
        if isinstance(error, KeyboardInterrupt):
            print(f"Reconciliation interrupted. Inspect {dev_git} status and the audit at {state}.",
                  file=sys.stderr)
            raise
        raise runner.Blocked(f"Reconciliation stopped: {error}\nInspect {dev_git} status "
                             "and the audit. Resolve any merge conflicts under owner supervision, "
                             "or commit the named overlapping tracked edits if ready. For a collision "
                             "with an untracked or ignored path, move only that path to a safe location "
                             "before taking a fresh preview.") from error
    print(f"Reconciled {branch}: {snapshot.head} -> {result.head}. "
          "Take a fresh standard --dry-run and explicitly authorize resume before Build.")
    return 0


def resume(args, repo, run_home, project):
    issue, model = args.issue, runner.require_model(args.model)
    runner.primary_checkout(repo)
    runner.verify_checkout(repo, expected_branch=runner.BASE_BRANCH)
    if git(repo, "status", "--porcelain", "--untracked-files=all") or git(
            repo, "ls-files", "--others", "--", *POLICY_PATHS):
        raise runner.Blocked("Recovery requires a clean primary main with trusted OpenCode policy.")
    runner.refuse_active_work(repo, run_home)
    runner.require_reconciled_claim(run_home, issue)
    branch, dev, previous, evidence, history = retained_run(run_home, issue, model)
    audits = reconciliation_history(run_home, issue, branch, dev)
    info = runner.preflight(repo, issue, model, allow_open_pr=True)
    if not selector.owner_login(board.gh_json("GitHub recovery identity", "--method", "GET", "user")):
        raise runner.Blocked(f"Recovery requires gh authentication as {board.OWNER}.")
    scope = approved_scope(repo, issue)
    if scope[0] != info or history[0].get("title") != info["title"]:
        raise runner.Blocked("Issue scope or title differs from the retained assignment; reconcile manually.")
    refuse_prs(repo, issue, branch)
    reconcile = args.reconcile_preview or args.approve_reconcile is not None
    snapshot = checkout_snapshot(repo, issue, branch, dev, reconcile=reconcile)
    head, main, remote_head = snapshot.head, snapshot.main, snapshot.published
    run_ready.require_status(project, issue, "Blocked")
    token = hashlib.sha256(json.dumps(
        ["reconcile" if reconcile else "resume", scope, project.number, branch, str(dev),
         asdict(snapshot), history, audits], sort_keys=True).encode()).hexdigest()
    print(f"Retained branch: {branch}\nWorktree: {dev}\nHEAD: {head}\nRemote main: {main}"
          f"\nRemote branch: {remote_head or '(not published)'}\nPrevious attempt: {previous}"
          f"\nFailure: {history[-1]['reason']}\nTranscript to inspect: {evidence}"
          f"\nCommitted diff summary:\n{snapshot.committed or '(none)'}"
          f"\nPending changes (index / worktree; ?? means untracked):\n"
          f"{snapshot.status or '(none)'}", flush=True)

    def recheck(number):
        if approved_scope(repo, number) != scope:
            raise run_ready.BoardError("Approved issue scope or native prerequisites changed.")
        refuse_prs(repo, number, branch)
        return selector.Selection([number], [])

    if reconcile:
        def verify_reconciliation(number):
            recheck(number)
            run_ready.require_status(project, number, "Blocked")

        return reconcile_checkout(args, repo, run_home, branch, dev, snapshot, token, previous, evidence,
                                  verify_reconciliation)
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

    def execute(_args, *, claim, verify_status):
        launch = claim(issue)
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
                          model, prompt], dev, state_dir / "developer-0.log", timeout, on_start=launch)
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
        if history[0].get(run_ready.queue.STATE_KEY) is not None:
            run_ready.queue.signal(run_home / f"issue-{issue}" / "state.json", issue, pr, project.number)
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
                             verify_before_block=verify_before_block, run_home=run_home)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("issue", type=int)
    parser.add_argument("--model", required=True, help="same verified ChatGPT-connected model as the retained run")
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--dry-run", action="store_true", help="read-only preflight and preview token")
    mode.add_argument("--approve-resume", metavar="TOKEN", help="authorize one attempt for the inspected preview")
    mode.add_argument("--reconcile-preview", action="store_true", help="preview merging advanced main without writing")
    mode.add_argument("--approve-reconcile", metavar="TOKEN", help="authorize only the previewed merge of main")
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
        with runner.pilot_lock(run_home, read_only=args.dry_run or args.reconcile_preview):
            return resume(args, repo, run_home, project)
    except (runner.Blocked, board.ReadError, selector.SelectionError, OSError, ValueError) as error:
        print(f"BLOCKED: {error}", file=sys.stderr)
    except (AttributeError, KeyError, TypeError):
        print("BLOCKED: unexpected GitHub API or local state shape; verify before proceeding.", file=sys.stderr)
    return 2


if __name__ == "__main__":
    sys.exit(run_ready.cli(main))
