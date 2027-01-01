"""Read-only Developer selection policy for read_ready.py --select."""

import json
from dataclasses import dataclass
from pathlib import Path
import re

if __package__:
    from .assignment_spec import IMPLEMENTATION_TYPES, ISSUE_REVISION, UTC_TIMESTAMP, declaration, published, receipt_text, valid_name
    from .orchestrate import BASE_BRANCH, REPOSITORY, Blocked, registered_worktrees, run_cmd
    from .sync_issue_metadata import MetadataError
else:
    from assignment_spec import IMPLEMENTATION_TYPES, ISSUE_REVISION, UTC_TIMESTAMP, declaration, published, receipt_text, valid_name
    from orchestrate import BASE_BRANCH, REPOSITORY, Blocked, registered_worktrees, run_cmd
    from sync_issue_metadata import MetadataError

OWNER, REPO = REPOSITORY.split("/")
PRIORITIES = ("Urgent", "High", "Medium", "Low")
HISTORICAL_CLOSURE = "Historical decision closure:"
# Limit this exception to closures predating the #241 migration inventory.
DECISION_MIGRATION_CUTOFF = "2026-12-25T00:00:00Z"

OPEN_PRS = """
query ($owner: String!, $repo: String!, $endCursor: String) {
  repository(owner: $owner, name: $repo) {
    pullRequests(states: [OPEN], first: 30, after: $endCursor) {
      nodes {
        number headRefName isDraft
        closingIssuesReferences(first: 100) {
          nodes { number repository { nameWithOwner } }
          pageInfo { hasNextPage }
        }
      }
      pageInfo { hasNextPage endCursor }
    }
  }
}
"""

ISSUE_PRS = """
query ($owner: String!, $repo: String!, $number: Int!) {
  repository(owner: $owner, name: $repo) {
    issue(number: $number) {
      closedByPullRequestsReferences(first: 1, includeClosedPrs: false) {
        nodes { url isDraft }
      }
    }
  }
}
"""

CLOSURE = """
query ($owner: String!, $repo: String!, $number: Int!) {
  repository(owner: $owner, name: $repo) {
    issue(number: $number) {
      state stateReason body lastEditedAt author { login } editor { login }
      issueType { name }
      assignees(first: 2) { nodes { login } pageInfo { hasNextPage } }
      timelineItems(last: 1, itemTypes: [CLOSED_EVENT, REOPENED_EVENT]) {
        nodes {
          __typename
          ... on ClosedEvent {
            actor { login }
            id createdAt
            closer {
              __typename
              ... on PullRequest {
                number merged baseRefName repository { nameWithOwner } mergedBy { login }
              }
            }
          }
        }
      }
    }
  }
}
"""


class SelectionError(Exception):
    pass


def repository_query(read, context, query, *args, **kwargs):
    return read(context, "graphql", "-f", f"query={query}",
                "-f", f"owner={OWNER}", "-f", f"repo={REPO}", *args, **kwargs)


def repository_result(page, context):
    if page.get("errors") or not page["data"]["repository"]:
        raise SelectionError(f"{context}: GitHub GraphQL error or repository unavailable")
    return page["data"]["repository"]


def open_prs(read):
    context = "Open pull requests"
    result = []
    seen_cursors = set()
    cursor_args = ()
    while True:
        # gh --paginate can read hasNextPage from the nested closing links
        # instead of the outer pullRequests connection.
        page = repository_query(read, context, OPEN_PRS, *cursor_args)
        prs = repository_result(page, context)["pullRequests"]
        for pr in prs["nodes"]:
            refs = pr["closingIssuesReferences"]
            if not refs or refs["pageInfo"]["hasNextPage"] is not False:
                raise SelectionError(f"PR #{pr['number']}: closing issue links could not be fully verified")
            result.append((pr, {issue["number"] for issue in refs["nodes"]
                                if issue["repository"]["nameWithOwner"].casefold() == REPOSITORY.casefold()}))
        page_info = prs["pageInfo"]
        if page_info["hasNextPage"] is False:
            break
        if page_info["hasNextPage"] is not True:
            raise SelectionError(f"{context}: invalid pagination flag")
        cursor = page_info.get("endCursor")
        if not isinstance(cursor, str) or not cursor.strip():
            raise SelectionError(f"{context}: missing or invalid cursor")
        if cursor in seen_cursors:
            raise SelectionError(f"{context}: repeated cursor")
        seen_cursors.add(cursor)
        cursor_args = ("-f", f"endCursor={cursor}")
    return sorted(result, key=lambda entry: entry[0]["number"])


def issue_pr_exclusion(read, number):
    # One open link is enough to exclude a candidate, including links made
    # from the issue sidebar to PRs targeting another repository.
    context = f"Linked pull requests for #{number}"
    issue = repository_result(repository_query(read, context, ISSUE_PRS, "-F", f"number={number}"),
                              context)["issue"]
    refs = issue["closedByPullRequestsReferences"] if issue else None
    if refs is None or refs["nodes"] is None:
        raise SelectionError(f"{context}: closing issue links could not be verified")
    if refs["nodes"]:
        pr = refs["nodes"][0]
        draft = "draft " if pr["isDraft"] else ""
        return f"existing open {draft}PR {pr['url']}; Lead triage"
    return None


def branch_issue(branch):
    match = re.match(r"^agent/issue-(\d+)(?:[-/]|$)", branch)
    return int(match[1]) if match else None


def local_work(*, unresolved_only=False):
    """Use the runner's primary-checkout-relative run and registered worktree conventions."""
    current = Path.cwd()
    try:
        origin = run_cmd(["git", "remote", "get-url", "origin"], current)
        if not re.search(rf"github\.com[:/]{re.escape(REPOSITORY)}(?:\.git)?$", origin, re.I):
            raise SelectionError(f"--select requires a checkout with origin pointing to {REPOSITORY}")
        trees = registered_worktrees(current)
        if not trees:
            raise SelectionError("Git did not identify the primary checkout")
        primary = trees[0]["path"]
        run_home = primary.parent / f".{primary.name}-agent-runs"
        try:
            entries = list(run_home.iterdir())
        except FileNotFoundError:
            entries = []
    except (Blocked, OSError) as error:
        raise SelectionError("Cannot inspect local runner state and worktrees; verify the checkout and access") from error

    found = {}
    for entry in sorted(entries):
        match = re.fullmatch(r"issue-(\d+)(?:-(?:(?:review|correct)-pr|resume)-.+)?", entry.name)
        if match:
            if unresolved_only:
                try:
                    state = json.loads((entry / "state.json").read_text())
                    if (state.get("issue") == int(match[1])
                            and state.get("phase") == "ready_for_human_acceptance"
                            and not state.get("cleanup_pending")):
                        continue
                except (OSError, ValueError, AttributeError):
                    # Unreadable retained evidence still requires owner triage.
                    pass
            found[int(match[1])] = f"existing local run {entry.name}; Lead triage"
    for tree in trees:
        number = branch_issue(tree.get("branch", "").removeprefix("refs/heads/"))
        if number is None and tree["path"] != primary and tree["path"].parent == primary.parent:
            match = re.fullmatch(rf"{re.escape(primary.name)}-(?:agent|review|issue)-(\d+)(?:-.+)?",
                                 tree["path"].name)
            if match:
                number = int(match[1])
        if number is not None:
            found.setdefault(number, f"existing registered worktree {tree['path'].name}; Lead triage")
    return found


def native_options(fields, name, *, allow_multiple=False):
    """Return option names, () for an absent field, or None if not verifiable."""
    rows = []
    for field in fields:
        if not isinstance(field, dict) or not valid_name(field.get("issue_field_name")):
            return None
        if field["issue_field_name"] == name:
            rows.append(field)
    if not rows:
        return ()
    if len(rows) > 1:
        return None
    row = rows[0]
    if (row.get("data_type") == "single_select"
            and row.get("multi_select_options") in (None, [])):
        options = [row.get("single_select_option")]
    elif (allow_multiple and row.get("data_type") == "multi_select"
          and row.get("single_select_option") is None):
        options = row.get("multi_select_options")
    else:
        return None
    if not isinstance(options, list) or not options:
        return None
    names = []
    for option in options:
        value = option.get("name") if isinstance(option, dict) else None
        if not valid_name(value) or value in names:
            return None
        names.append(value)
    return tuple(names)


def native_option(fields, name):
    names = native_options(fields, name)
    return names[0] if names else None


def nonempty_body_lines(body):
    return [line for line in (body or "").splitlines() if line.strip()]


def implementation_exclusion(issue):
    if issue.get("state") != "open":
        return "issue is not open or state is unavailable"
    if (issue.get("type") or {}).get("name") == "Design Decision":
        return "Design Decision is human-owned"
    if not isinstance(issue.get("labels"), list):
        return "Developer assignment is unavailable"
    if not any((label if isinstance(label, str) else label.get("name")) == "agent:developer"
               for label in issue["labels"]):
        return "missing agent:developer label"
    if not isinstance(issue.get("assignees"), list):
        return "assignees are unavailable"
    if any(user.get("type") != "Bot" for user in issue["assignees"]):
        return "human or unverified assignee"
    return None


def exclusion(issue, fields, blockers):
    if reason := implementation_exclusion(issue):
        return reason
    kind = (issue.get("type") or {}).get("name")
    if kind not in IMPLEMENTATION_TYPES:
        return "missing or invalid native Type"
    try:
        data = declaration(issue.get("body"))
    except MetadataError as error:
        return f"unmigrated or invalid assignment: {error}; Lead triage"
    if kind != data["type"]:
        return "native Type disagrees with assignment declaration"
    if native_option(fields, "Priority") != data["priority"]:
        return "missing, invalid, ambiguous or mismatched native Priority"
    streams = native_options(fields, "Workstream", allow_multiple=True)
    if not streams or set(streams) != set(data["workstreams"]):
        return "missing, ambiguous or mismatched native Workstream"
    total = (issue.get("issue_dependencies_summary") or {}).get("total_blocked_by")
    numbers = {b.get("number") for b in blockers}
    if type(total) is not int or total != len(blockers) or total != len(numbers):
        return "native prerequisite count unavailable or disagrees with visible dependencies; Lead triage"
    if (numbers != set(data["prerequisites"]) or issue["number"] in numbers
            or any(type(b.get("number")) is not int
                   or (b.get("html_url") or "").casefold() !=
                   f"https://github.com/{REPOSITORY}/issues/{b['number']}".casefold()
                   for b in blockers)):
        return "assignment declaration disagrees with local native Blocked by; Lead triage"
    return None


def owner_login(actor):
    return (actor or {}).get("login", "").casefold() == OWNER.casefold()


def publication_revision(issue, read, read_comments):
    number = issue["number"]
    context = f"Assignment publication for #{number}"
    revision = repository_result(repository_query(read, context, ISSUE_REVISION, "-F", f"number={number}"),
                                 context)["issue"]
    if published(issue, revision, read_comments(number), OWNER):
        return receipt_text(issue, revision)
    return None


def publication_exclusion(issue, read, read_comments):
    if publication_revision(issue, read, read_comments) is None:
        return "no current owner-authorized v2 publication; review scope and run /assignment sync-v2"
    return None


def accepted_closure(read, number):
    context = f"Closure of prerequisite #{number}"
    result = repository_result(repository_query(read, context, CLOSURE, "-F", f"number={number}",
                                                missing_issue_ok=True), context)
    return closure_exclusion(result["issue"])


def decision_record_matches_closure(issue, event, lines):
    closed_at, edited = event["createdAt"], issue["lastEditedAt"]
    if not UTC_TIMESTAMP.fullmatch(closed_at) or (edited is not None and not UTC_TIMESTAMP.fullmatch(edited)):
        return False
    historical = [line for line in lines if line.startswith(HISTORICAL_CLOSURE)]
    if not historical:
        return edited is None or edited < closed_at
    # An explicit migration record binds the owner's approved scope to the
    # original closing event. Reopening and reclosing cannot reuse that record.
    event_id = event.get("id")
    return (bool(event_id) and closed_at < DECISION_MIGRATION_CUTOFF
            and edited is not None and edited > closed_at and owner_login(issue["editor"])
            and historical == lines[4:5] == [f"{HISTORICAL_CLOSURE} {event_id}"])


def closure_exclusion(issue):
    """Check accepted closure from the CLOSURE query result."""
    if not issue:
        return "prerequisite inaccessible"
    if issue["state"] != "CLOSED" or issue["stateReason"] != "COMPLETED":
        return "prerequisite is no longer closed as completed"
    nodes = issue["timelineItems"]["nodes"]
    event = nodes[0] if len(nodes) == 1 else None
    if not event or event["__typename"] != "ClosedEvent":
        return "no current closing event; Lead triage"
    closer = event["closer"]
    lines = nonempty_body_lines(issue["body"])
    owner_closed_non_code = (closer is None and owner_login(event["actor"])
                             and lines[:1] == ["Selection completion: non-code"])
    kind = (issue.get("issueType") or {}).get("name")
    if kind not in IMPLEMENTATION_TYPES and kind != "Design Decision":
        return "prerequisite native Type unavailable; Lead triage"
    if kind == "Design Decision":
        assignees = issue["assignees"]
        if (owner_closed_non_code and owner_login(issue["editor"] or issue["author"])
                and assignees["pageInfo"]["hasNextPage"] is False
                and len(assignees["nodes"]) == 1 and owner_login(assignees["nodes"][0])
                and lines[1:2] == ["Decision outcome: approved"]
                and len(lines) >= 4
                and all(line.startswith(prefix) and line[len(prefix):].strip()
                        for line, prefix in zip(lines[2:4], ("Approved choice: ", "Approved scope: ")))
                and decision_record_matches_closure(issue, event, lines)):
            return None
        return "decision lacks owner-accepted approval with recorded choice and scope; Creative Director action"
    if closer is not None:
        if (closer["__typename"] == "PullRequest" and closer["merged"] is True
                and closer["baseRefName"] == BASE_BRANCH
                and closer["repository"]["nameWithOwner"].casefold() == REPOSITORY.casefold()
                and owner_login(closer["mergedBy"])):
            return None
    elif (owner_closed_non_code and owner_login(issue["author"])
          and (issue["editor"] is None or owner_login(issue["editor"]))):
        return None
    return "no owner-accepted closing merge to main or explicit owner-completed non-code work; Lead triage"


def dependency_waits(blockers, read, closures):
    waits = {}
    for blocker in blockers:
        number = blocker.get("number")
        url = blocker.get("html_url") or ""
        local = bool(number and url.casefold() == f"https://github.com/{REPOSITORY}/issues/{number}".casefold())
        key = (number if local else None, f"#{number}" if local else (url or "unidentified prerequisite"))
        if not local:
            waits[key] = "external or inaccessible prerequisite; Lead triage"
        elif blocker.get("state") == "open":
            waits[key] = "prerequisite is open"
        elif blocker.get("state") != "closed" or blocker.get("state_reason") != "completed":
            waits[key] = f"prerequisite not accepted (state reason: {blocker.get('state_reason') or 'unavailable'})"
        else:
            if number not in closures:
                closures[number] = accepted_closure(read, number)
            if closures[number]:
                waits[key] = closures[number]
    return waits


@dataclass
class Selection:
    eligible: list[int]
    lines: list[str]


def select(numbers, read_issue, read, read_comments):
    labels, skipped, candidates, waits = {}, {}, {}, {}
    for number in sorted(set(numbers)):
        issue, fields, blockers = read_issue(number)
        if issue["number"] != number:
            raise SelectionError(f"Fetched issue does not match Ready issue #{number}")
        labels[number] = f"#{number} {json.dumps(issue['title'], ensure_ascii=False)}"
        reason = exclusion(issue, fields, blockers) or publication_exclusion(issue, read, read_comments)
        if reason:
            skipped[number] = reason
        else:
            candidates[number] = (native_option(fields, "Priority"), blockers)

    if candidates:
        prs, local, closures = open_prs(read), local_work(), {}
        for number, (_, blockers) in candidates.items():
            for pr, links in prs:
                if number in links or branch_issue(pr["headRefName"]) == number:
                    draft = "draft " if pr["isDraft"] else ""
                    skipped[number] = f"existing open {draft}PR #{pr['number']}; Lead triage"
                    break
            if number not in skipped and number in local:
                skipped[number] = local[number]
            if number not in skipped:
                reason = issue_pr_exclusion(read, number)
                if reason:
                    skipped[number] = reason
                else:
                    waits[number] = dependency_waits(blockers, read, closures)

    # Only count unique direct successors that would have no other unsatisfied
    # prerequisite. A waiting successor never becomes eligible in this run.
    unlocks = {}
    for waiting in waits.values():
        if len(waiting) == 1:
            (prerequisite, _), reason = next(iter(waiting.items()))
            if prerequisite is not None and reason == "prerequisite is open":
                unlocks[prerequisite] = unlocks.get(prerequisite, 0) + 1
    eligible = sorted((n for n in waits if not waits[n]),
                      key=lambda n: (-unlocks.get(n, 0), PRIORITIES.index(candidates[n][0]), n))
    lines = ["Eligible issues (in selection order):"]
    for number in eligible:
        lines.append(f"  {labels[number]} — unlocks {unlocks.get(number, 0)} Ready issue(s); {candidates[number][0]}")
    if not eligible:
        lines.append("  (none)")
    lines.append(f"Next issue: {labels[eligible[0]]}" if eligible else "No eligible work.")
    for number, label in labels.items():
        if number in skipped:
            lines.append(f"SKIP {label}: {skipped[number]}")
        elif waits[number]:
            reasons = "; ".join(f"{ref}: {reason}" for (_, ref), reason in waits[number].items())
            lines.append(f"WAIT {label}: {reasons}")
    return Selection(eligible, lines)
