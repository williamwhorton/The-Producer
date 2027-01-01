"""Best-effort Ready queue signal from a genuine assignment PR on the trusted host."""

from datetime import datetime, timezone
import hashlib
import json
import re
import sys

if __package__:
    from . import orchestrate as runner, read_ready as board, ready_selection as selector
    from .sync_issue_metadata import WORKSTREAM_CANDIDATES
    from .sync_project_status import STATUSES
else:
    import orchestrate as runner
    import read_ready as board
    import ready_selection as selector
    from sync_issue_metadata import WORKSTREAM_CANDIDATES
    from sync_project_status import STATUSES


PROJECT = 2
LABEL = "queue:replenish"
HEADER = "Ready queue replenishment v1"
STATE_KEY = "queue_replenishment"
WORKSTREAMS = {name for names in WORKSTREAM_CANDIDATES.values() for name in names}
TYPES = {*selector.IMPLEMENTATION_TYPES, "Design Decision"}
SIGNAL_ERRORS = (board.ReadError, selector.SelectionError, OSError, ValueError,
                 AttributeError, KeyError, TypeError)


def diagnostic(issue, stage):
    # Do not echo API payloads, issue text, or local filesystem details.
    print(f"#{issue}: Ready replenishment could not verify {stage}. "
          "Review continues under the normal gates. Owner: inspect Project 2, the PR conversation "
          "and retained runner state before intervening; do not resend an uncertain comment.",
          file=sys.stderr, flush=True)


def last_eligible_at_claim(issue, project, select_issues):
    try:
        _, _, columns = board.project_issues(project)
        return select_issues(columns["Ready"]).eligible == [issue]
    except SIGNAL_ERRORS:
        diagnostic(issue, "last-eligible evidence at claim")
        return False


def native_cards(project):
    """Return all repository issue cards in native project position order."""
    cards, ids = {}, set()
    expected_total = None
    status_options = None
    for page in board.project_pages(project, board.COMPLETE_PROJECT_QUERY):
        items = page["items"]
        total = items["totalCount"]
        if type(total) is not int or (expected_total is not None and total != expected_total):
            raise board.ReadError("Inconsistent Project card count")
        expected_total = total
        options = {option["id"]: option["name"] for option in page["field"]["options"]}
        if (not all(list(options.values()).count(status) == 1 for status in STATUSES)
                or (status_options is not None and options != status_options)):
            raise board.ReadError("Native Project Status options are incomplete or inconsistent")
        status_options = options
        for item in items["nodes"]:
            if not item["id"] or item["id"] in ids or item["type"] == "REDACTED":
                raise board.ReadError("Duplicate or inaccessible Project card")
            ids.add(item["id"])
            if item["type"] in ("DRAFT_ISSUE", "PULL_REQUEST"):
                continue
            if item["type"] != "ISSUE":
                raise board.ReadError("Unexpected Project card type")
            content = item["content"]
            if content["repository"]["nameWithOwner"].casefold() != board.REPOSITORY.casefold():
                continue
            number, archived = content["number"], item["isArchived"]
            if type(number) is not int or number < 1 or number in cards or type(archived) is not bool:
                raise board.ReadError("Project issue identity or archival state is invalid")
            value = item["fieldValueByName"]
            status = None if value is None else options[value["optionId"]]
            if status is not None and status not in STATUSES:
                raise board.ReadError("Unexpected native Project Status")
            cards[number] = {"issue_number": number, "status": status, "archived": archived}
    if len(ids) != expected_total:
        raise board.ReadError("Incomplete Project card enumeration")
    return cards


def prerequisite_metadata(issue, blockers, closures):
    count = (issue.get("issue_dependencies_summary") or {}).get("total_blocked_by")
    numbers = set()
    for item in blockers:
        number = item.get("number")
        if (type(number) is not int or number < 1 or number == issue["number"]
                or (item.get("html_url") or "").casefold() !=
                f"https://github.com/{board.REPOSITORY}/issues/{number}".casefold()):
            return None, None
        numbers.add(number)
    if type(count) is not int or count != len(numbers) or count != len(blockers):
        return None, None
    if any(item.get("state") not in ("open", "closed") or
           (item["state"] == "closed" and item.get("state_reason") is None) for item in blockers):
        return sorted(numbers), None
    waits = selector.dependency_waits(blockers, board.gh_json, closures)
    if any(closures.get(number) == "prerequisite inaccessible" for number in numbers):
        return sorted(numbers), None
    return sorted(numbers), sorted(numbers - {number for number, _ in waits})


def publication_pending(issue, fields, blockers):
    # A receipt is meaningful only for a current, well-formed Developer
    # declaration. A regular issue or known non-Developer card has no pending publication.
    if issue.get("state") not in ("open", "closed") or not isinstance(issue.get("labels"), list):
        return None
    if selector.implementation_exclusion(issue):
        return False if isinstance(issue.get("assignees"), list) else None
    try:
        selector.declaration(issue.get("body"))
    except selector.MetadataError:
        return None
    return bool(selector.exclusion(issue, fields, blockers) or
                selector.publication_exclusion(issue, board.gh_json, board.issue_comments))


def board_snapshot(project, issue, pr_number):
    cards = native_cards(project)
    captured = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    source = cards.get(issue)
    if not source or source["archived"] or source["status"] not in ("In Progress", "In Review"):
        raise board.ReadError("Source card no longer reflects the claimed assignment")
    ready = [n for n, card in cards.items() if card["status"] == "Ready" and not card["archived"]]
    metadata = {}

    def read_issue(number):
        if number not in metadata:
            metadata[number] = board.ready_issue(number)
        return metadata[number]

    if selector.select(ready, read_issue, board.gh_json, board.issue_comments).eligible:
        return None
    open_prs = selector.open_prs(board.gh_json)
    if not any(pr["number"] == pr_number and issue in links for pr, links in open_prs):
        raise board.ReadError("The open PR lacks a verified native closing link to the assignment")
    with_pr = {number for _, links in open_prs for number in links}
    with_pr.update(selector.branch_issue(pr["headRefName"]) for pr, _ in open_prs)
    local, closures = selector.local_work(unresolved_only=True), {}
    for number, card in cards.items():
        details, fields, blockers = read_issue(number)
        if (details["number"] != number or details["html_url"].casefold() !=
                f"https://github.com/{board.REPOSITORY}/issues/{number}".casefold()):
            raise board.ReadError("Project card issue identity did not match REST metadata")
        priority = selector.native_option(fields, "Priority")
        kind = (details.get("type") or {}).get("name")
        streams = selector.native_options(fields, "Workstream", allow_multiple=True)
        prerequisites, accepted = prerequisite_metadata(details, blockers, closures)
        card.update(
            priority=priority if priority in selector.PRIORITIES else None,
            type=kind if kind in TYPES else None,
            workstreams=streams if streams and set(streams) <= WORKSTREAMS else None,
            prerequisites=prerequisites, accepted_prerequisites=accepted,
            open_pr=number in with_pr or bool(selector.issue_pr_exclusion(board.gh_json, number)),
            local_run_blocked=number in local,
            publication_pending=publication_pending(details, fields, blockers),
        )
    archived = []
    for number, card in cards.items():
        if card.pop("archived"):
            archived.append(number)
    return {"captured_at": captured, "eligible_ready": [], "board_cards": list(cards.values()),
            "archived_issue_numbers": archived,
            "board_order": "native_project_position"}


def verified_pr(number, issue, branch, sha):
    pr = board.gh_json("Replenishment PR", f"repos/{board.REPOSITORY}/pulls/{number}")
    if (pr["number"] != number or pr["state"] != "open" or pr["draft"] is not False
            or not selector.owner_login(pr["user"]) or pr["merged"] is not False
            or pr["head"]["repo"]["full_name"].casefold() != board.REPOSITORY.casefold()
            or pr["base"]["repo"]["full_name"].casefold() != board.REPOSITORY.casefold()
            or pr["head"]["ref"] != branch or pr["base"]["ref"] != runner.BASE_BRANCH
            or pr["head"]["sha"] != sha or not runner.closes_issue(pr["body"] or "", issue)):
        raise board.ReadError("PR is no longer the open, owner-authored, same-repository assignment PR")
    return pr


def verified_comment(comment, number, digest):
    return (type(comment.get("id")) is int and comment["id"] > 0
            and selector.owner_login(comment.get("user"))
            and comment.get("issue_url") == f"https://api.github.com/repos/{board.REPOSITORY}/issues/{number}"
            and hashlib.sha256(comment["body"].encode()).hexdigest() == digest)


def signal(state_file, issue, pr, project):
    """Try one delivery. Retained recovery uses the original run's state file."""
    if project != PROJECT:
        return
    stage = "retained request state"
    try:
        state = json.loads(state_file.read_text())
        request = state.get(STATE_KEY)
        if request is None:
            return
        request_id = request["request_id"]
        if (state["issue"] != issue or not re.fullmatch(rf"queue-v1-{issue}-\d{{8}}T\d{{6}}Z-[0-9a-f]{{6}}",
                                                       request_id)):
            raise ValueError("Request identity mismatch")
        number, branch, sha = pr["number"], state["branch"], pr["headRefOid"]
        stage = "the genuine PR and owner identity"
        if (pr["isCrossRepository"] is not False or selector.branch_issue(branch) != issue
                or type(number) is not int or number < 1
                or not selector.owner_login(board.gh_json("Replenishment identity", "--method", "GET", "user"))):
            raise board.ReadError("Ineligible PR or GitHub actor")
        verified_pr(number, issue, branch, sha)

        stage = "previous comment delivery"
        if request.get("pr_number") not in (None, number):
            raise board.ReadError("Retained request is already bound to another PR")
        receipt = request.get("comment_id")
        if receipt is not None:
            return
        digest = request.get("body_sha256")
        for comment in board.issue_comments(number):
            if digest and verified_comment(comment, number, digest):
                runner.write_state(state_file, **{STATE_KEY: dict(request, comment_id=comment["id"])})
                print(f"#{issue}: verified existing Ready replenishment {request_id} on PR #{number}.", flush=True)
                return
            if (selector.owner_login(comment.get("user"))
                    and str(comment.get("body", "")).partition("\n")[0] == HEADER):
                raise board.ReadError("An owner replenishment marker already exists on the PR")
        if digest or request.get("pr_number") is not None:
            raise board.ReadError("Uncertain or mismatched prior delivery; never resend")

        stage = "a complete live board and empty eligible Ready queue"
        snapshot = board_snapshot(project, issue, number)
        if snapshot is None:
            print(f"#{issue}: Ready replenishment suppressed; eligible work is available.", flush=True)
            return
        body = HEADER + "\n```queue-replenish-v1\n" + json.dumps(
            dict(snapshot, request_id=request_id, repository=board.REPOSITORY,
                 project_number=project, issue_number=issue, pr_number=number),
            separators=(",", ":"), ensure_ascii=True,
        ) + "\n```"
        if len(body) > 65536:
            stage = "delivery within GitHub's comment length limit"
            raise ValueError("Snapshot exceeds GitHub's comment size limit")

        stage = f"the PR and {LABEL} label; check owner label setup"
        latest = verified_pr(number, issue, branch, sha)
        if not any(label["name"] == LABEL for label in latest["labels"]):
            board.gh_json("Apply Ready replenishment label", "--method", "POST",
                          f"repos/{board.REPOSITORY}/issues/{number}/labels", "-f", f"labels[]={LABEL}")
            latest = verified_pr(number, issue, branch, sha)
            if not any(label["name"] == LABEL for label in latest["labels"]):
                raise board.ReadError("Replenishment label read-back failed")

        stage = "the comment receipt"
        # Persist intent before writing: a timeout or interruption after this
        # point is ambiguous, even if the next comment listing is empty.
        digest = hashlib.sha256(body.encode()).hexdigest()
        request = dict(request, pr_number=number, body_sha256=digest)
        runner.write_state(state_file, **{STATE_KEY: request})
        response = board.gh_json("Create Ready replenishment comment", "--method", "POST",
                                 f"repos/{board.REPOSITORY}/issues/{number}/comments", "-f", f"body={body}")
        if not verified_comment(response, number, digest):
            raise board.ReadError("Unverified comment creation response")
        comment_id = response["id"]
        comment = board.gh_json("Read back Ready replenishment comment",
                                f"repos/{board.REPOSITORY}/issues/comments/{comment_id}")
        if comment.get("id") != comment_id or not verified_comment(comment, number, digest):
            raise board.ReadError("Unverified comment read-back")
        runner.write_state(state_file, **{STATE_KEY: dict(request, comment_id=comment_id)})
        print(f"#{issue}: verified Ready replenishment {request_id} on PR #{number}, comment {comment_id}.",
              flush=True)
    except SIGNAL_ERRORS:
        diagnostic(issue, stage)
