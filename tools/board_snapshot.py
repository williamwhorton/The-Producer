"""Read-only, owner-requested native board snapshot for the Lead."""
import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path

from tools import read_ready as reader
from tools.ready_selection import exclusion, publication_exclusion
from tools.sync_project_status import STATUSES


def snapshot(number):
    started = datetime.now(timezone.utc).isoformat()
    title, url, columns = reader.project_issues(number, status_names=STATUSES)
    rows = []
    seen = set()
    for status, numbers in columns.items():
        for n in sorted(numbers):
            if n in seen:
                raise reader.ReadError("Duplicate project issue")
            seen.add(n)
            issue, fields, blockers = reader.ready_issue(n)
            if issue["number"] != n:
                raise reader.ReadError("Issue identity mismatch")
            def options(name, multiple=False):
                values = reader.native_options(fields, name, allow_multiple=multiple)
                if values is None:
                    raise reader.ReadError(f"#{n}: invalid native {name} field")
                return values
            rows.append(dict(number=n, title=issue["title"], status=status,
                state=issue["state"], issue_type=(issue["type"] or {}).get("name"),
                priority=options("Priority"), workstream=options("Workstream", True),
                assignment_exclusion=(exclusion(issue, fields, blockers) or publication_exclusion(
                    issue, reader.gh_json, reader.issue_comments)),
                developer=any(label["name"] == "agent:developer" for label in issue["labels"]),
                assignees=[u["login"] for u in issue["assignees"] if u["type"] != "Bot"],
                blocked_by=[dict(number=b["number"], url=b["html_url"],
                                 state=b["state"], state_reason=b["state_reason"]) for b in blockers]))
    # Detect status/membership changes during collection; this is not an atomic
    # snapshot of every metadata field, and consumers must recheck before writes.
    if reader.project_issues(number, status_names=STATUSES) != (title, url, columns):
        raise reader.ReadError("Board changed during collection; request a fresh snapshot")
    return dict(schema=2, project=url, title=title, repository=reader.REPOSITORY,
                started=started, completed=datetime.now(timezone.utc).isoformat(),
                columns={s: len(columns[s]) for s in STATUSES}, issues=rows)


def main():
    event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
    comment = event["comment"]
    if (event["action"] != "created" or comment["user"]["login"].casefold() != reader.OWNER
            or "pull_request" in event["issue"] or comment["body"].strip() != "/board"):
        raise reader.ReadError("Unauthorized or invalid board request")
    if os.environ.get("GITHUB_RUN_ATTEMPT") != "1":
        raise reader.ReadError("Use a fresh /board request, not a rerun")
    # Do not publish private board contents to a public repository's logs.
    repo = reader.gh_json("Repository visibility", f"repos/{reader.REPOSITORY}")
    if repo["private"] is not True or event["repository"]["private"] is not True:
        raise reader.ReadError("Board snapshot requires a private repository")
    result = snapshot(reader.configured_project())
    result["request_comment_id"] = comment["id"]
    result["run_id"] = os.environ["GITHUB_RUN_ID"]
    # One complete JSON document, never partial rows. JSON escapes embedded newlines.
    print("BOARD_SNAPSHOT_V2 " + json.dumps(result, ensure_ascii=True))


if __name__ == "__main__":
    try:
        main()
    except (reader.ReadError, ValueError, KeyError, TypeError, AttributeError) as error:
        print(f"Board snapshot failed: {type(error).__name__}", file=sys.stderr)
        sys.exit(1)
