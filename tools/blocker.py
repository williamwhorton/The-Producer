"""Publish bounded host diagnostics without sharing command output or transcripts."""

import errno
import re
import sys

if __package__:
    from . import read_ready as board, ready_selection as selector
    from .sync_project_status import STATUSES
else:
    import read_ready as board
    import ready_selection as selector
    from sync_project_status import STATUSES


def project_status(number, issue):
    _, _, cards = board.project_issues(number, status_names=STATUSES)
    matches = [name for name, numbers in cards.items() for n in numbers if n == issue]
    if len(matches) != 1:
        raise board.ReadError("expected one unarchived Project card with a known Status")
    return matches[0]


def public_reason(error):
    # Only runner-owned messages and bounded, validated values cross this
    # boundary. Arbitrary exception text can contain secrets in any format.
    text = str(error)
    exact = {
        "ChatGPT usage limit reached.": "ChatGPT usage limit reached.",
        "Independent review still requests changes after one correction cycle.":
            "Independent review still requests changes after one correction cycle.",
        "No decisive review outcome.": "The reviewer did not produce a decisive outcome.",
        "Correction did not update the same PR with a new commit.":
            "Correction did not update the same PR with a new commit.",
        "Retained checkout or remote refs changed during authorization.":
            "Retained checkout or remote refs changed during authorization.",
        "Approved issue scope or native prerequisites changed.":
            "Approved issue scope or native prerequisites changed.",
        "Issue scope changed during Build; reconcile before review.":
            "Approved issue scope changed during Build.",
        "Review requires the same-repository PR at retained HEAD with no pending edits.":
            "Recovery did not produce a clean checkout at the verified PR head.",
        "Expected exactly one open PR for the issue worktree branch.":
            "The runner could not find exactly one open PR for the assigned branch.",
    }
    if text in exact:
        return exact[text]
    prefixes = {
        "Agent stopped (timeout)": "The OpenCode session timed out.",
        "Agent stopped (transcript drain timed out)": "The OpenCode transcript did not finish draining.",
        "Cannot start OpenCode:": "The host could not start OpenCode.",
        "Cannot stage confined Reviewer checks:": "The host could not stage confined Reviewer checks.",
        "Agent checkout mismatch:": "The assigned worktree did not match the Git checkout.",
        "Agent branch mismatch": "The checkout was not on the assigned branch.",
        "Reviewer SHA mismatch": "The review checkout did not match the required PR commit.",
        "Reviewer must be detached": "The review checkout was not detached at the required commit.",
        "Invalid reviewer response:": "The reviewer did not return a valid JSON response.",
        "Ambiguous reviewer message boundaries": "The host could not verify the reviewer event boundaries.",
        "Multiple reviewer conclusions": "The reviewer returned more than one conclusion.",
        "Missing completed final reviewer text": "The reviewer did not return a completed final response.",
        "Independent reviewer could not verify":
            "The reviewer could not independently verify the PR. Owner triage is required before any further review.",
        "Reviewer could not independently verify": "The reviewer could not independently verify the PR.",
        "Reviewer requested changes": "The reviewer requested changes to the PR.",
        "PR lacks": "The PR is missing required metadata.",
        "PR body must contain": "The PR is missing required Human Testing instructions.",
        "Human Testing must contain": "The PR lacks actionable Human Testing steps.",
        "Correction must update the PR's Human Testing": "The correction did not update Human Testing.",
        "Correction must push a new commit": "The correction did not publish a new commit to the same PR.",
        "Correction left uncommitted": "The corrected checkout has pending edits.",
        "PR changed": "The PR changed during the attempt; reverify the exact head.",
        "PR head changed": "The PR head changed during the attempt; reverify the exact head.",
        "PR commit changed": "The PR commit changed while preparing review.",
        "PR number or head changed": "The PR changed during Project handoff.",
        "PR or approved scope changed": "The PR or approved scope changed during review.",
        "Issue scope changed": "Approved issue scope changed during the attempt.",
        "Could not verify Project status": "The host could not read the Project status.",
    }
    for prefix, reason in prefixes.items():
        if text.startswith(prefix):
            return reason
    verdict = re.match(r"Independent review returned (REQUEST_CHANGES|UNABLE_TO_VERIFY)\b", text)
    if verdict:
        return f"Independent review returned {verdict[1]}."
    exit_code = re.match(r"(OpenCode|Single-issue runner) exited (-?\d{1,3})\b", text, re.ASCII)
    if exit_code:
        return f"{exit_code[1]} exited with code {exit_code[2]}."
    command = re.match(r"(git|gh|opencode) failed \(exit (-?\d{1,3})\):", text, re.ASCII)
    if command:
        return f"The host's {command[1]} command failed (exit {command[2]})."
    if isinstance(error, OSError):
        return f"A host I/O operation failed ({errno.errorcode.get(error.errno, 'unknown error')})."
    if isinstance(error, selector.SelectionError):
        if re.fullmatch(r"PR #[0-9]+: closing issue links could not be fully verified", text):
            return "The host could not fully verify PR closing links."
        return "The host could not verify assignment eligibility from GitHub."
    if re.match(r"#\d+: Project card (is|stayed)\b", text):
        return "The Project card did not reach the required status."
    return "The host could not complete this phase; details are retained locally."


def preserved_status(current):
    if current in STATUSES:
        return f"Project status preserved: **{current}**."
    return "The runner did not request a Project status change; current status could not be verified."


def publish(issue, error, disposition):
    """Attempt one diagnostic and return its ID only on verified creation."""
    failure = getattr(error, "runner_failure", None)
    if failure is not None:
        if failure.attempted_comment:
            return
        # Even an ambiguous API failure may have created the comment. Never
        # resend it from the same attempt; a supervised new attempt may report.
        failure.attempted_comment = True

    phases = {"starting", "developing", "preparing_resume", "preparing_correction",
              "correcting", "preparing_review", "reviewing", "changes_requested",
              "ready_for_human_acceptance"}
    phase = failure.phase if failure and isinstance(failure.phase, str) and failure.phase in phases else "dispatch"
    evidence = "Inspect the host runner output and retained worktree before taking further action."
    if failure and re.fullmatch(rf"issue-{issue}(?:-[A-Za-z0-9-]+)?", failure.state_file.parent.name):
        relative = f"{failure.state_file.parent.name}/state.json"
        evidence = f"Inspect `{relative}` under the host runner state directory and its adjacent logs."
    body = (f"**Host runner failure — {phase}**\n\n{public_reason(error)} "
            f"{disposition}\n\n{evidence}")
    if failure and isinstance(failure.pr, str) and re.fullmatch(
            rf"https://github\.com/{re.escape(board.REPOSITORY)}/pull/[1-9][0-9]*", failure.pr):
        body += f"\n\nPR: {failure.pr}"

    try:
        if not selector.owner_login(board.gh_json("Blocker comment identity", "--method", "GET", "user")):
            raise board.ReadError("GitHub CLI is not authenticated as the repository owner")
        comment = board.gh_json(
            "Blocker comment creation", "--method", "POST",
            f"repos/{board.REPOSITORY}/issues/{issue}/comments", "-f", f"body={body}",
        )
        if (not isinstance(comment, dict) or not selector.owner_login(comment.get("user"))
                or comment.get("body") != body or type(comment.get("id")) is not int
                or comment["id"] <= 0
                or comment.get("issue_url") != f"https://api.github.com/repos/{board.REPOSITORY}/issues/{issue}"):
            raise board.ReadError("GitHub did not confirm the owner-authored comment on the assigned issue")
    except (board.ReadError, OSError, AttributeError, TypeError) as exc:
        # gh_json constructs safe error messages; OS exceptions may include paths.
        detail = str(exc) if isinstance(exc, board.ReadError) else "GitHub CLI unavailable or response invalid"
        print(f"#{issue}: could not publish or verify the blocker comment: {detail}. "
              "Inspect the issue conversation and retained failure before intervening.", file=sys.stderr)
    else:
        print(f"#{issue}: verified owner-authored blocker comment (id {comment['id']}).", flush=True)
        return comment["id"]


def report_supervised(issue, error):
    """An explicit review or correction has no status-write authority."""
    try:
        current = project_status(board.configured_project(), issue)
    except (board.ReadError, OSError, ValueError, AttributeError, KeyError, TypeError):
        current = None
    publish(issue, error, preserved_status(current))
