"""Assignment v2 declaration and publication evidence shared by readers and writer."""

import hashlib
import json
import re

if __package__:
    from .sync_issue_metadata import MetadataError, VALID_PRIORITIES, VALID_TYPES
else:
    from sync_issue_metadata import MetadataError, VALID_PRIORITIES, VALID_TYPES


FENCE = "```assignment-v2"
MARKER = "Developer assignment v2"
IMPLEMENTATION_TYPES = VALID_TYPES - {"Design Decision"}
KEYS = {"type", "priority", "workstreams", "prerequisites"}
ISSUE_REVISION = """
query ($owner: String!, $repo: String!, $number: Int!) {
  repository(owner: $owner, name: $repo) {
    issue(number: $number) { title body lastEditedAt }
  }
}
"""
UTC_TIMESTAMP = re.compile(r"\d{4}-\d\d-\d\dT\d\d:\d\d:\d\dZ")


def valid_name(value):
    return isinstance(value, str) and bool(value.strip()) and value.strip() == value


def unique_object(pairs):
    obj = {}
    for key, value in pairs:
        if key in obj:
            raise MetadataError("Duplicate assignment declaration key")
        obj[key] = value
    return obj


def declaration(body):
    lines = (body or "").splitlines()
    first_lines = [i for i, line in enumerate(lines) if line.strip()]
    begins = [i for i, line in enumerate(lines)
              if re.match(r"^\s*(?:`{3,}|~{3,})\s*assignment\b", line, re.I)]
    if (len(first_lines) < 2 or lines[first_lines[0]] != MARKER
            or begins != first_lines[1:2] or lines[begins[0]] != FENCE):
        raise MetadataError("Expected one assignment-v2 declaration after the Developer assignment v2 marker")
    start = begins[0] + 1
    try:
        end = lines.index("```", start)
        data = json.loads("\n".join(lines[start:end]), object_pairs_hook=unique_object)
    except ValueError as error:
        raise MetadataError("Invalid assignment-v2 JSON or closing fence") from error
    if not isinstance(data, dict) or data.keys() != KEYS:
        raise MetadataError("Assignment declaration must contain exactly the four documented keys")
    for key, values in (("type", IMPLEMENTATION_TYPES), ("priority", VALID_PRIORITIES)):
        if not isinstance(data[key], str) or data[key] not in values:
            raise MetadataError(f"Unknown assignment {key}")
    workstreams = data["workstreams"]
    if (not isinstance(workstreams, list) or not workstreams
            or not all(valid_name(name) for name in workstreams)
            or len({name.casefold() for name in workstreams}) != len(workstreams)):
        raise MetadataError("Workstreams must be a nonempty list of distinct option names")
    prerequisites = data["prerequisites"]
    if (not isinstance(prerequisites, list)
            or not all(type(number) is int and 0 < number < 2**31 for number in prerequisites)
            or len(set(prerequisites)) != len(prerequisites)):
        raise MetadataError("Prerequisites must be a list of distinct positive local issue numbers")
    if not any(line.strip() for line in lines[end + 1:]):
        raise MetadataError("Issue scope must follow the assignment declaration")
    return data


def receipt_text(issue, revision):
    scope = json.dumps([issue["title"], issue["body"], revision["lastEditedAt"]],
                       ensure_ascii=False).encode("utf-8")
    digest = hashlib.sha256(scope).hexdigest()
    return f"Assignment publication v2: #{issue['number']} {digest}"


def revision_matches(issue, revision):
    return bool(revision and all(revision[key] == issue[key] for key in ("title", "body"))
                and (revision["lastEditedAt"] is None
                     or UTC_TIMESTAMP.fullmatch(revision["lastEditedAt"])))


def published(issue, revision, comments, owner):
    if not revision_matches(issue, revision):
        return False
    edited = revision["lastEditedAt"]
    expected = receipt_text(issue, revision)
    return any(
        comment.get("body") == expected
        and (comment.get("user") or {}).get("login", "").casefold() == owner.casefold()
        and isinstance(created := comment.get("created_at"), str)
        and UTC_TIMESTAMP.fullmatch(created) and created == comment.get("updated_at")
        and (edited is None or created > edited)
        for comment in comments
    )
