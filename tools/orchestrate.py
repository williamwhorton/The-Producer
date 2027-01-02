#!/usr/bin/env python3
"""Supervised, single-issue OpenCode Build -> independent Reviewer pilot.

Only the explicitly specified issue may run. No merging, forced cleanup, permission auto-approval, model fallback
or paid API selection.
"""

from __future__ import annotations

import argparse
import codecs
from collections.abc import Callable
from contextlib import contextmanager, nullcontext
from dataclasses import dataclass
import datetime as dt
import fcntl
import json
import os
from pathlib import Path
import re
import secrets
import shutil
import signal
import subprocess
import sys
import threading

if __package__:
    from . import review_check
else:
    import review_check

REPOSITORY = "williamwhorton/The-Producer"
BASE_BRANCH = "main"
VERDICTS = ("APPROVE", "REQUEST_CHANGES", "UNABLE_TO_VERIFY")


class Blocked(RuntimeError):
    """A fail-closed, human-actionable workflow blocker."""


class ReviewUnableToVerify(Blocked):
    """The independent reviewer explicitly could not verify the current PR head."""

    def __init__(self, pr: dict, transcript: Path):
        super().__init__(f"Independent reviewer could not verify the PR; inspect {transcript} "
                         "for the specific reason. Do not rerun development; PR remains open.")
        self.pr_number = pr["number"]
        self.pr_url = pr["url"]
        self.branch = pr["headRefName"]
        self.head_sha = pr["headRefOid"]

    def require_same_pr(self, pr: dict) -> None:
        if (pr["number"], pr["url"], pr["headRefOid"]) != (self.pr_number, self.pr_url, self.head_sha):
            raise Blocked("PR number or head changed during Project handoff; verdict is stale.")
        if pr.get("isCrossRepository") is not False:
            raise Blocked("Cannot verify a same-repository PR for owner triage.")


@dataclass(frozen=True)
class ClaimLaunch:
    """A verified claim's Build-start callback and independent queue signal eligibility."""

    on_start: Callable[[], None]
    last_eligible: bool = False

    def __call__(self) -> None:
        self.on_start()


@dataclass
class Failure:
    phase: str
    state_file: Path
    pr: str | None
    attempted_comment: bool = False


def run_cmd(argv: list[str], cwd: Path, *, timeout: int = 40, strip_output: bool = True,
            nul_delimited: bool = False) -> str:
    try:
        result = subprocess.run(argv, cwd=cwd, capture_output=True, text=not nul_delimited,
                                timeout=timeout, check=False)
    except (OSError, subprocess.TimeoutExpired) as exc:
        raise Blocked(f"Command unavailable or timed out: {argv[0]} ({exc})") from exc
    if result.returncode:
        excerpt = (result.stderr or result.stdout).strip()[-900:]
        if nul_delimited:
            excerpt = os.fsdecode(excerpt)
        raise Blocked(f"{argv[0]} failed (exit {result.returncode}): {excerpt}")
    if nul_delimited:
        # Preserve filename bytes and embedded line endings in Git's -z output.
        return os.fsdecode(result.stdout)
    return result.stdout.strip() if strip_output else result.stdout


def json_cmd(argv: list[str], cwd: Path) -> object:
    raw = run_cmd(argv, cwd)
    try:
        return json.loads(raw)
    except json.JSONDecodeError as exc:
        raise Blocked(f"Unexpected JSON from {argv[0]}: {exc}") from exc


def require_model(value: str) -> str:
    # Directly invoking OpenAI by ID avoids accidental LM Studio/paid third-party
    # provider selection. It cannot, by itself, prove the method of OpenAI billing.
    if not re.fullmatch(r"openai/[A-Za-z0-9._-]+(?:#[A-Za-z0-9._-]+)?", value):
        raise Blocked("Use an explicit OpenAI model ID such as openai/<model>#high; "
                      "verify the exact ID in OpenCode first.")
    return value


def issue_details(issue: int, cwd: Path) -> dict:
    data = json_cmd(["gh", "issue", "view", str(issue), "--repo", REPOSITORY,
                     "--json", "number,title,state,body,url"], cwd)
    if not isinstance(data, dict) or data.get("number") != issue:
        raise Blocked("Fetched issue number does not match the assigned issue.")
    if data.get("state") != "OPEN":
        raise Blocked(f"Issue #{issue} is not open; do not reopen or duplicate work automatically.")
    if not (data.get("body") or "").strip():
        raise Blocked(f"Issue #{issue} has no requirements body; cannot authorize work.")
    return data


def closes_issue(text: str, issue: int) -> bool:
    return bool(re.search(rf"(?i)\b(?:close[sd]?|fix(?:e[sd])?|resolve[sd]?)\s+(?:{re.escape(REPOSITORY)}#|#){issue}\b", text))


def existing_prs(issue: int, cwd: Path) -> None:
    items = json_cmd(["gh", "pr", "list", "--repo", REPOSITORY, "--state", "open",
                      "--limit", "200", "--json", "number,body,headRefName"], cwd)
    if not isinstance(items, list):
        raise Blocked("Cannot enumerate existing PRs.")
    for pr in items:
        if closes_issue(pr.get("body") or "", issue):
            raise Blocked(f"Issue #{issue} already has open PR #{pr['number']}; "
                          "review it rather than creating duplicate work.")


TESTING_FENCE = re.compile(
    r"(?ms)^[ \t]*(?P<fence>`{3,}|~{3,})(?P<info>[^\n]*)\n"
    r"(?P<content>.*?)(?:(?P<close>^[ \t]*(?P=fence)[ \t]*(?=\n|\Z))|\Z)"
)
TESTING_STEP = r"[ \t]*(?:[-*+]|\d+[.)])"
EXPECTED_LABEL = re.compile(r"(?i)\bExpected(?: results?| outcomes?)?\**:\**[ \t]*")
RUN_CUE = (r"\b(?:run|execute|invoke)"
           r"(?:[ \t]+(?:the[ \t]+)?(?:(?:following|exact)[ \t]+)?"
           r"(?:command|test(?:[ \t]+suite)?|script|suite))?")
COMMAND_SLOT = r"<([A-Za-z][A-Za-z0-9_-]*)>"
# Skip quoted literals and shell comments. Only look for named slots at
# argument or path boundaries, so redirections and quoted markup stay valid.
# A standalone <input> before a literal output path can be paired redirection.
COMMAND_PART = re.compile(
    r"""(?m)'[^']*'|"(?:\\.|[^"\\])*"|\\[^\n]|(?<!\S)#[^\n]*"""
    r"|(?<!\S)<[A-Za-z][A-Za-z0-9_-]*>(?=[ \t]+[A-Za-z0-9_./~][A-Za-z0-9_./~-]*(?:[ \t]|$))"
    rf"|(?<![^\s/=-]){COMMAND_SLOT}(?=$|[\s/.-])"
)


def human_testing_prose(markdown: str) -> str:
    # Keep offsets and line breaks so headings can be located in the source.
    # Shell comments and numbered output inside fenced examples aren't PR structure.
    return TESTING_FENCE.sub(lambda block: re.sub(r"[^\n]", " ", block[0]), markdown)


def human_testing_section(body: str) -> str:
    body = body.replace("\r\n", "\n")
    match = re.search(
        r"(?ims)^#{1,4}[ \t]+Human Testing(?: Instructions)?[ \t]*\n"
        r"(.*?)(?=^#{1,4}[ \t]|\Z)",
        human_testing_prose(body),
    )
    return body[match.start(1):match.end(1)].strip() if match else ""


def validate_testing_commands(section: str, prose: str) -> None:
    # Explicit substitution instructions can be anywhere in Human Testing.
    substitutions = {
        slot for slot, value in re.findall(
            rf"(?i)\breplace[ \t]+`?{COMMAND_SLOT}`?[ \t]+with[ \t]+`([^`\n]+)`", prose
        )
        if value.strip() and not re.search(COMMAND_SLOT, value)
    }
    commands = re.findall(rf"(?i){RUN_CUE}[ \t]*:?[ \t]*`([^`\n]+)`", prose)
    # Keep recognizing the legacy bare command slot without treating arbitrary
    # angle-bracket prose as a command.
    commands += re.findall(rf"(?im)(?:^[ \t]*|{RUN_CUE}[ \t]*:?[ \t]*)"
                           r"`?(<command>)`?[. \t]*(?=$|\bexpected\b)", prose)
    for fence in TESTING_FENCE.finditer(section):
        preceding = section[:fence.start()].rstrip().rsplit("\n", 1)[-1]
        if re.search(r"(?i)\b(?:syntax(?: example)?|example syntax|generic syntax)[ \t]*:$", preceding):
            continue
        if (label := EXPECTED_LABEL.search(preceding)) and not preceding[label.end():].strip():
            continue
        info = fence["info"].strip().lower()
        if (info in {"sh", "shell", "bash", "zsh"}
                or (not info and re.search(rf"(?i){RUN_CUE}[ \t]*:$", preceding))
                or fence["content"].strip().lower() == "<command>"):
            commands.append(fence["content"])

    for command in commands:
        for part in COMMAND_PART.finditer(command):
            slot = part[1]
            if slot and slot not in substitutions:
                instruction = ("replace `<command>`." if slot.lower() == "command"
                               else "supply a concrete value for each command placeholder.")
                raise Blocked(f"Human Testing must contain the exact command to run; {instruction}")


def attached_testing_outcome(section: str, after_line: int) -> bool:
    continuation = re.compile(r"(?m)^[ \t]*\S[^\n]*").search(section, after_line)
    if not continuation:
        return False
    if fence := TESTING_FENCE.match(section, continuation.start()):
        return bool(fence["close"] and fence["content"].strip())

    line = continuation[0]
    return (line.startswith((" ", "\t"))
            and not re.match(rf"(?:{TESTING_STEP}|[ \t]*#{{1,6}})(?:[ \t]|$)", line)
            and not re.match(r"\n[ \t]*(?:=+|-+)[ \t]*(?:\n|$)", section[continuation.end():])
            and not EXPECTED_LABEL.match(line.lstrip(" \t*"))
            and bool(line.strip(" \t`*_—–-.")))


def validate_human_testing(body: str) -> None:
    """Require a minimal structure; the Reviewer checks quality and truthfulness."""
    section = human_testing_section(body)
    if not section:
        raise Blocked("PR body must contain a ## Human Testing section with reproducible steps.")

    # Match the PR template and common unfinished command/result slots. Angle
    # brackets in other contexts can be syntax, markup, or filename parameters.
    placeholder = re.search(
        r"(?i)<(?:exact command(?:, if applicable)?|(?:exact )?(?:launch|test) command|"
        r"insert command here|feature or behavior|(?:specific|observable|expected) (?:result|outcome))>"
        r"|\b(?:replace with|todo|tbd)\b",
        section,
    )
    if placeholder:
        # The match contains only fixed tokens, never surrounding PR text.
        raise Blocked(f"Human Testing must contain concrete instructions; "
                      f"replace the placeholder `{placeholder[0].lower()}`.")
    prose = human_testing_prose(section)
    validate_testing_commands(section, prose)
    steps = re.findall(rf"(?m)^{TESTING_STEP}[ \t]+(\S[^\n]*)", prose)
    if not steps:
        raise Blocked("Human Testing must contain at least one numbered or bulleted step.")
    if any(re.fullmatch(r"<[^<>\n]+>", EXPECTED_LABEL.split(step, maxsplit=1)[0].strip(" \t`*_."))
           for step in steps):
        raise Blocked("Human Testing must contain an action in each step; "
                      "replace the standalone angle-bracket placeholder.")

    outcomes = list(re.finditer(rf"{EXPECTED_LABEL.pattern}([^\n]*)", prose))
    for outcome in outcomes:
        if not outcome[1].strip(" \t`*_—–-.") and not attached_testing_outcome(section, outcome.end() + 1):
            raise Blocked("Human Testing must contain a result after each 'Expected:' label.")
    if not outcomes and not re.search(r"(?i)\b(?:should|verify|confirm)[ \t]+\S", prose):
        raise Blocked("Human Testing must contain an observable outcome; "
                      "add 'Expected: ...' or state what to verify.")


def pr_details(branch: str, issue: int, cwd: Path, *, require_evidence: bool = True) -> dict:
    matches = json_cmd(["gh", "pr", "list", "--repo", REPOSITORY, "--state", "open",
                        "--head", branch, "--json", "number"], cwd)
    if not isinstance(matches, list) or len(matches) != 1:
        raise Blocked("Expected exactly one open PR for the issue worktree branch.")
    fields = "number,url,state,isDraft,baseRefName,headRefName,headRefOid,body,files,isCrossRepository"
    pr = json_cmd(["gh", "pr", "view", str(matches[0]["number"]), "--repo", REPOSITORY,
                   "--json", fields], cwd)
    if not isinstance(pr, dict):
        raise Blocked("Invalid PR payload.")
    if (pr.get("state") != "OPEN" or pr.get("isDraft") is not False or
            pr.get("baseRefName") != BASE_BRANCH or pr.get("headRefName") != branch):
        raise Blocked("PR is draft, closed, targets another base, or has the wrong head branch.")
    if not re.fullmatch(r"[0-9a-f]{40}", pr.get("headRefOid") or ""):
        raise Blocked("PR lacks a valid head commit SHA.")
    if not closes_issue(pr.get("body") or "", issue):
        raise Blocked(f"PR must explicitly include 'Closes #{issue}' in its body.")
    if not pr.get("files"):
        raise Blocked("PR has no changed files; no deliverable exists to review.")
    if require_evidence:
        if not re.search(r"(?im)^#{1,4}\s*(?:evidence|verification|test(?:s| results)?)\b", pr.get("body") or ""):
            raise Blocked("PR description lacks an Evidence/Verification/Tests section.")
        validate_human_testing(pr.get("body") or "")
    return pr


def unique_json_fields(pairs: list[tuple]) -> dict:
    fields = dict(pairs)
    if len(fields) != len(pairs):
        raise ValueError("Duplicate JSON keys.")
    return fields


def reject_json_constant(_: str) -> None:
    raise ValueError("Non-JSON numeric constant.")


def reviewer_response(text: str) -> tuple[str, str]:
    """Decode the versioned response; the report carries no decision semantics."""
    try:
        response = json.loads(text, object_pairs_hook=unique_json_fields,
                              parse_constant=reject_json_constant)
    except json.JSONDecodeError:
        raise ValueError("Expected exactly one JSON object with no surrounding prose or fences.") from None
    except RecursionError:
        raise ValueError("JSON is nested too deeply.") from None
    if not isinstance(response, dict) or response.keys() != {"version", "verdict", "report"}:
        raise ValueError("Expected exactly the keys version, verdict, and report.")
    version, verdict, report = response["version"], response["verdict"], response["report"]
    if type(version) is not int or version != 1:
        raise ValueError("Version must be the integer 1.")
    if verdict not in VERDICTS:
        raise ValueError("Verdict must be APPROVE, REQUEST_CHANGES, or UNABLE_TO_VERIFY.")
    if not isinstance(report, str) or not report.strip():
        raise ValueError("Report must be a nonempty string.")
    try:
        report.encode("utf-8")
    except UnicodeError:
        raise ValueError("Report is not valid Unicode text.") from None
    return verdict, report


def review_verdict(log: str) -> tuple[str, str]:
    """Verify the standalone CLI stream and return the verdict and opaque report."""
    part_types = {"step_start": "step-start", "step_finish": "step-finish",
                  "text": "text", "tool_use": "tool", "reasoning": "reasoning"}
    session = active = None
    messages = set()
    final = None
    text_id = None
    chunks = []
    has_tool = False
    retry_attempt = retry_at = retry_text_end = 0
    boundary = ("Ambiguous reviewer message boundaries. Inspect the raw JSON stdout and stderr "
                "logs and verify OpenCode run --format json compatibility.")
    if not log.endswith("\n"):
        raise Blocked(boundary + " Missing or incomplete JSON stream.")

    for number, line in enumerate(log.split("\n")[:-1], 1):
        bad_event = f"{boundary} Event line {number}."
        try:
            event = json.loads(line, object_pairs_hook=unique_json_fields,
                               parse_constant=reject_json_constant)
        except (ValueError, RecursionError):
            raise Blocked(bad_event) from None
        if not isinstance(event, dict):
            raise Blocked(bad_event)
        kind = event.get("type")
        if kind == "error":
            raise Blocked("OpenCode reported an error during review. Inspect the raw review logs.")
        session_id = event.get("sessionID")
        if kind == "retry":
            attempt, at = event.get("attempt"), event.get("nextRetryAt")
            scheduled = event.get("timestamp")
            # The CLI suppresses subsequent step_start events for a retried
            # message. Only a clean retry of the active message is attributable.
            if (active is None or session_id != session or event.get("messageID") != active
                    or type(attempt) is not int or attempt <= retry_attempt
                    or type(scheduled) is not int or scheduled <= 0 or scheduled < retry_at
                    or type(at) is not int or at <= 0
                    or not isinstance(event.get("error"), dict) or "part" in event
                    or text_id is not None or has_tool):
                raise Blocked(bad_event + " Cannot verify retry provenance.")
            retry_attempt, retry_at = attempt, max(scheduled, at)
            continue
        part = event.get("part")
        if (not isinstance(kind, str) or kind not in part_types
                or not isinstance(session_id, str) or not session_id
                or not isinstance(part, dict) or part.get("sessionID") != session_id
                or part.get("type") != part_types[kind]):
            raise Blocked(bad_event)
        if session is None:
            session = session_id
        message = part.get("messageID")
        if session_id != session or not isinstance(message, str) or not message:
            raise Blocked(bad_event)
        if kind == "step_start":
            if active is not None or final is not None or message in messages:
                raise Blocked(bad_event)
            active = message
            messages.add(message)
            text_id = None
            chunks = []
            has_tool = False
            retry_attempt = retry_at = retry_text_end = 0
        elif message != active:
            raise Blocked(bad_event)
        elif kind == "text":
            part_id, text = part.get("id"), part.get("text")
            if (not isinstance(part_id, str) or not part_id or not isinstance(text, str)
                    or (text_id is not None and text_id != part_id)):
                raise Blocked(bad_event)
            if retry_at:
                timing = part.get("time")
                start, end = (timing.get("start"), timing.get("end")) if isinstance(timing, dict) else (None, None)
                if type(start) is not int or type(end) is not int or not retry_at <= start <= end:
                    raise Blocked(bad_event + " Cannot verify text started after the retry.")
                timestamp = event.get("timestamp")
                if type(timestamp) is not int or timestamp != end:
                    raise Blocked(bad_event + " Post-retry text timestamp does not match part.time.end.")
                retry_text_end = max(retry_text_end, end)
            text_id = part_id
            chunks.append(text)
        elif kind == "tool_use":
            has_tool = True
        elif kind == "step_finish":
            finished = event.get("timestamp")
            if retry_at and (type(finished) is not int or finished < max(retry_at, retry_text_end)):
                raise Blocked(bad_event + " Cannot verify completion after the retry.")
            reason = part.get("reason")
            text = "".join(chunks)
            if reason == "stop" and not has_tool:
                final = text
            elif reason == "tool-calls" and has_tool:
                # Tool preambles can be prose; a second structured conclusion
                # from an assistant step would make the result ambiguous.
                try:
                    reviewer_response(text)
                except ValueError:
                    pass
                else:
                    raise Blocked("Multiple reviewer conclusions: a tool step supplied a review response. "
                                  "Inspect the raw review logs.")
            else:
                raise Blocked(bad_event + " Invalid completion reason for assistant step.")
            active = None

    if active is not None or not messages:
        raise Blocked(boundary + " Missing completed assistant step.")
    if final is None or not final.strip():
        raise Blocked("Missing completed final reviewer text. Inspect the raw review logs.")
    try:
        return reviewer_response(final)
    except ValueError as exc:
        raise Blocked(f"Invalid reviewer response: {exc} Inspect the raw review logs.") from None


def verify_checkout(cwd: Path, *, expected_branch: str | None = None,
                    expected_sha: str | None = None) -> None:
    """Fail closed before an agent starts on an unintended checkout.

    Git's actual worktree root/branch are authoritative, not a parent session,
    the Git common directory, the project label or the LLM's own claims.
    """
    cwd = cwd.resolve()
    actual_root = Path(run_cmd(["git", "rev-parse", "--show-toplevel"], cwd)).resolve()
    if actual_root != cwd:
        raise Blocked(f"Agent checkout mismatch: expected {cwd}, Git reports {actual_root}.")
    actual_branch = run_cmd(["git", "branch", "--show-current"], cwd)
    if expected_branch is not None and actual_branch != expected_branch:
        raise Blocked(f"Agent branch mismatch in {cwd}: expected {expected_branch!r}, "
                      f"got {actual_branch!r}.")
    if expected_sha is not None:
        if actual_branch:
            raise Blocked(f"Reviewer must be detached at {expected_sha}; "
                          f"found branch {actual_branch!r} in {cwd}.")
        actual_sha = run_cmd(["git", "rev-parse", "HEAD"], cwd)
        if actual_sha != expected_sha:
            raise Blocked(f"Reviewer SHA mismatch in {cwd}: expected {expected_sha}, "
                          f"got {actual_sha}.")


def agent_environment(cwd: Path) -> dict[str, str]:
    """Keep process cwd and PWD consistent when launching OpenCode.

    Some OpenCode run versions prefer inherited PWD over the child process cwd.
    Python's Popen(cwd=...) does not rewrite PWD; without this, a process
    started in the main checkout may bind its session back to main.
    """
    env = os.environ.copy()
    env["PWD"] = str(cwd.resolve())
    return env


@contextmanager
def defer_process_interrupt():
    """Delay stop handlers while acquiring a process handle or shutting down its group."""
    if threading.current_thread() is not threading.main_thread():
        yield lambda: None
        return

    pending = []

    def defer(signum, frame):
        if not pending:
            pending.append((signum, frame))

    handlers = {}

    def check_pending():
        if pending:
            signum, frame = pending.pop()
            handlers[signum](signum, frame)

    try:
        for sig in (signal.SIGINT, signal.SIGTERM):
            handler = signal.getsignal(sig)
            if callable(handler):
                handlers[sig] = signal.signal(sig, defer)
        yield check_pending
    finally:
        for sig, handler in handlers.items():
            signal.signal(sig, handler)
        check_pending()


def run_agent(argv: list[str], cwd: Path, log_path: Path, timeout: int, *, on_start=None,
              stderr_path: Path | None = None) -> str:
    """Run a fresh CLI session, stream its output, and bound its process group.

    Inherit terminal stdin rather than silently pre-approving tool permissions.
    An OpenCode permission interaction unavailable in CLI mode will time out and
    block the run, rather than receiving an unsafe '--auto' override.
    """
    cwd = cwd.resolve()
    agent_name = argv[argv.index("--agent") + 1] if "--agent" in argv else argv[0]
    print(f"Starting {agent_name} in {cwd}. Transcript: {log_path}", flush=True)
    if stderr_path is not None:
        print(f"OpenCode stderr: {stderr_path}", flush=True)
    stderr_log = stderr_path.open("wb") if stderr_path is not None else nullcontext(subprocess.STDOUT)
    with stderr_log as stderr, log_path.open("wb") as log:
        stream_error = None

        def stream() -> None:
            nonlocal stream_error
            assert process.stdout is not None
            # Review events include raw tool inputs and outputs; keep them in the audit log.
            decoder = None if stderr_path else codecs.getincrementaldecoder("utf-8")(errors="replace")
            try:
                while True:
                    block = os.read(process.stdout.fileno(), 4096)
                    if not block:
                        break
                    log.write(block)
                    log.flush()
                    if decoder is not None:
                        rendered = decoder.decode(block)
                        if rendered:
                            print(rendered, end="", flush=True)
                if decoder is not None:
                    remainder = decoder.decode(b"", final=True)
                    if remainder:
                        print(remainder, end="", flush=True)
            except OSError as exc:
                stream_error = exc

        process = pump = None
        try:
            env = agent_environment(cwd)
            with defer_process_interrupt() as check_pending:
                # A stop received while installing the handlers is still pre-launch.
                check_pending()
                try:
                    process = subprocess.Popen(argv, cwd=cwd, env=env,
                                               stdin=None, stdout=subprocess.PIPE,
                                                stderr=stderr, start_new_session=True)
                except OSError as exc:
                    raise Blocked(f"Cannot start OpenCode: {exc}") from exc
                if on_start is not None:
                    on_start()
                pump = threading.Thread(target=stream, daemon=True)
                pump.start()
            code = process.wait(timeout=timeout)
            pump.join(timeout=2)
            if pump.is_alive():
                raise Blocked(f"Agent stopped (transcript drain timed out); read {log_path} before retrying.")
            if stream_error is not None:
                raise Blocked(f"Could not preserve the complete agent transcript at {log_path}.") from stream_error
            if code == 0:
                # A child can close its transcript descriptors before exiting.
                try:
                    os.killpg(process.pid, 0)
                except ProcessLookupError:
                    pass
                else:
                    raise Blocked(f"Agent left an active process group; read {log_path} before retrying.")
        except (subprocess.TimeoutExpired, KeyboardInterrupt, Blocked, OSError) as exc:
            if process is None:
                raise
            with defer_process_interrupt():
                try:
                    os.killpg(process.pid, signal.SIGTERM)
                except ProcessLookupError:
                    pass
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    pass
                # The group may still contain descendants even if its leader exited.
                try:
                    os.killpg(process.pid, signal.SIGKILL)
                except ProcessLookupError:
                    pass
                process.wait()
            if isinstance(exc, KeyboardInterrupt):
                raise KeyboardInterrupt("Agent stopped; check its transcript") from exc
            if isinstance(exc, (Blocked, OSError)):
                raise
            raise Blocked("Agent stopped (timeout); check logs. "
                          "The worktree is preserved for inspection.") from exc
        finally:
            try:
                if pump is not None and pump.is_alive():
                    pump.join(timeout=2)
            finally:
                if process is not None and process.stdout is not None:
                    process.stdout.close()
    if code != 0:
        for path in (log_path, stderr_path):
            if path is None:
                continue
            try:
                with path.open("rb") as transcript:
                    end = transcript.seek(0, os.SEEK_END)
                    transcript.seek(max(0, end - 4096))
                    lines = transcript.read(4096).decode("utf-8", errors="replace").strip().splitlines()
            except OSError:
                continue  # The exit code is still useful if the transcript is unavailable.
            if lines and re.search(
                    r"you(?:'|’|\\u2019)ve hit your usage limit|\"(?:code|type)\"\s*:\s*\"usage_limit_reached\"",
                    lines[-1], re.I):
                raise Blocked("ChatGPT usage limit reached.")
        raise Blocked(f"OpenCode exited {code}; read {log_path} before retrying.")
    try:
        return log_path.read_text(encoding="utf-8", errors="strict" if stderr_path else "replace")
    except UnicodeError:
        raise Blocked(f"Invalid UTF-8 in reviewer JSON stdout; inspect {log_path}.") from None


def write_state(path: Path, **fields: object) -> None:
    data = json.loads(path.read_text()) if path.exists() else {}
    data.update(fields)
    tmp = path.with_suffix(".tmp")
    tmp.write_text(json.dumps(data, indent=2, sort_keys=True) + "\n")
    tmp.replace(path)


def claim_record_path(run_home: Path, issue: int) -> Path:
    return run_home / f"claim-issue-{issue}.json"


def require_reconciled_claim(run_home: Path, issue: int) -> None:
    path = claim_record_path(run_home, issue)
    try:
        data = json.loads(path.read_text())
    except FileNotFoundError:
        return
    except (ValueError, OSError) as exc:
        raise Blocked(f"Cannot read claim evidence at {path}; owner triage required.") from exc
    if not isinstance(data, dict) or data.get("issue") != issue or not data.get("build_started_at"):
        raise Blocked(f"#{issue}: unresolved claim at {path}; use "
                      f"tools/run_ready.py --reconcile-claim {issue} before another attempt.")


def record_failure(state_file: Path, error: BaseException) -> None:
    reason = str(error) or "Interrupted; inspect retained artifacts."
    failure = Failure("starting", state_file, None)
    error.runner_failure = failure
    try:
        state = json.loads(state_file.read_text()) if state_file.exists() else {}
        failure.phase, failure.pr = state.get("phase", "starting"), state.get("pr")
        write_state(state_file, phase="blocked", reason=reason)
    except (OSError, ValueError, AttributeError):
        print(f"Could not retain blocker state at {state_file}. Original failure: {reason}", file=sys.stderr)


def find_failure_pr(error: BaseException, branch: str, issue: int, repo: Path) -> None:
    failure = error.runner_failure
    if failure.phase == "developing" and failure.pr is None:
        # Build may have opened a PR that is not ready for review. Look up its
        # identity for the diagnostic without granting review or status authority.
        try:
            pr = pr_details(branch, issue, repo, require_evidence=False)
            if pr.get("isCrossRepository") is False:
                failure.pr = pr["url"]
        except (Blocked, OSError, AttributeError, KeyError, TypeError):
            pass


def report_supervised_failure(issue: int, error: BaseException) -> None:
    # The GitHub board reader imports this module for runner preflight helpers.
    if __package__:
        from . import blocker
    else:
        import blocker
    blocker.report_supervised(issue, error)


def review_prompt(issue: int, pr: dict, worktree: Path) -> str:
    return (f"Independently review PR #{pr['number']} for Issue #{issue} in "
            f"worktree {worktree.resolve()} at exact "
            f"commit {pr['headRefOid']} in {REPOSITORY}. The Python runner has "
            "already independently verified this worktree's Git root and "
            "detached commit before launching you. Confirm with INDIVIDUAL "
            "shell tool calls using EXACTLY these commands (each as its own "
            "invocation): pwd ; git rev-parse --show-toplevel ; "
            "git rev-parse HEAD ; git branch --show-current ; "
            "git status --short --branch. The semicolons in this sentence "
            "SEPARATE examples; NEVER send them together as a single command, "
            "pipeline, script, or multi-line request. Do not use printf, "
            "pwd -P, git symbolic-ref, or git remote -v in this preflight. "
             "If the returned location/commit differs, stop with verdict "
             "UNABLE_TO_VERIFY. Read AGENTS.md, the issue "
            "and authoritative parent requirements; inspect actual code and diff. "
            "Do not edit tracked source, tests, configuration or project instructions, "
            "commit, push, mutate PRs/issues, or make changes outside the assigned "
            "disposable review worktree. Authorized verification may generate ignored "
            ".godot imports/cache and bounded test outputs inside that worktree. "
            "Do not request broader shell or external-directory permissions. "
            "Use only the host-staged test launcher after the individual worktree and "
            f"exact-HEAD checks: `{review_check.COMMAND} python` for Python tests. "
            "If Godot runtime or GUI checks are needed in this fresh checkout, first run "
            f"`{review_check.COMMAND} import` as one shell invocation. "
            "Check exit status and Godot output for errors (including "
            "ERROR: and SCRIPT ERROR: even on exit 0). Confirm the tracked tree "
            "is clean, then independently run the relevant focused and regression "
            f"checks with `{review_check.COMMAND} godot TEST_NAME` (a tracked "
            f"game/tests/*.gd basename without .gd) or `{review_check.COMMAND} menu-gui` "
            "on an available display. For the approved Rowan House replay, use "
            f"`{review_check.COMMAND} godot rowan_house_cast --scenario-seed=21` "
            "and repeat with `--rowan-house-four` for the four-person cast. "
            "Append `--gui --screenshots` for a bounded graphical replay on an existing display. "
            "See Reviewer test initialization in docs/agent-orchestration.md for the supported options. "
            "Report the exact SHA, commands, modes/arguments, exit status/results and artifact paths. "
            "Distinguish headless, scripted graphical, and human visual/audio checks. "
            "For an unsupported or unavailable essential check, state the specific reason and ask the host. "
            "Recheck tracked cleanliness "
            "and exact HEAD after verification. Skip import for reviews that do not "
            "need Godot runtime or GUI checks. On import error, tracked changes, "
            "permission denial, or another essential blocker, preserve evidence, "
            "stop affected verification without automatic retry, and use "
            "UNABLE_TO_VERIFY unless a confirmed implementation defect warrants "
            "REQUEST_CHANGES. Do not claim an unverified pass. "
            "Identify confirmed defects with files/lines; distinguish unverified "
            "concerns from scope requirements. Do not rely on developer claims. "
             "Your completed final response must be exactly one bare JSON object, with only "
             "these keys: version (integer 1), verdict (string APPROVE, REQUEST_CHANGES, or "
             "UNABLE_TO_VERIFY), and report (nonempty string containing your human-readable "
             "findings and evidence). Use valid JSON string escaping, including for newlines. "
             "Do not wrap the object in a code fence, add surrounding prose, or send a review "
             "object before the final response.")


def prepare_review_checks(repo: Path, review: Path, sha: str) -> None:
    try:
        review_check.prepare(repo, review, sha)
    except (review_check.ReviewCheckError, ValueError, OSError, subprocess.SubprocessError) as exc:
        raise Blocked(f"Cannot stage confined Reviewer checks: {exc}") from exc


def developer_prompt(issue: int, branch: str, worktree: Path) -> str:
    return (f"Implement GitHub Issue #{issue} in {REPOSITORY}, worktree "
            f"{worktree.resolve()}, following AGENTS.md "
            "and docs/agent-workflow.md. You are already in an isolated worktree "
            f"on branch '{branch}' based on origin/main; preserve it. BEFORE doing "
            "any work, run 'pwd', 'git rev-parse --show-toplevel' and "
            "'git branch --show-current'. If the worktree or branch is not "
            "this exact assigned worktree/branch, STOP without edits. Verify the "
            "actual issue, all authoritative parent fixtures, and approval scope. "
            "Implement, execute real tests and GUI inspection where available, "
            "document actual evidence, push this branch and open one non-draft PR "
            f"to main whose body contains 'Closes #{issue}', an Evidence section, "
            "and a ## Human Testing section containing exact launch/test commands "
            "when applicable, step-by-step manual checks, and expected results. "
            "Do not merge or change unrelated files. If blocked, report the blocker. "
            "Do not invent test evidence or imply visual inspection happened if it did not.")


def correction_prompt(issue: int, pr: dict, review_text: str) -> str:
    # Pass the verified final response, excluding tool output and CLI diagnostics.
    return (f"Correct verified findings on PR #{pr['number']} for Issue #{issue}. "
            "Review independent QA notes below and fix only substantiated issues; "
            "rerun appropriate tests, update the existing branch and PR evidence, "
            "and do not merge. Preserve or update the PR's ## Human Testing "
            "steps with accurate commands and expected results. "
            "Before edits, independently verify pwd, Git worktree root, and "
            "current branch match the assigned issue worktree; stop if not. "
            "If findings are incorrect, document concrete proof.\n\n"
            f"Independent review:\n{review_text[-18000:]}")


def preflight(repo: Path, issue: int, model: str, *, allow_open_pr: bool = False) -> dict:
    for exe in ("git", "gh", "opencode"):
        if not shutil.which(exe):
            raise Blocked(f"Missing '{exe}' from PATH.")
    if os.environ.get("OPENAI_API_KEY"):
        raise Blocked("OPENAI_API_KEY is set. Unset it to avoid accidental direct API billing; "
                      "verify ChatGPT sign-in in OpenCode instead.")
    actual = Path(run_cmd(["git", "rev-parse", "--show-toplevel"], repo)).resolve()
    if actual != repo.resolve():
        raise Blocked(f"Run from the primary repository root, not nested worktree: {actual}")
    remote = run_cmd(["git", "remote", "get-url", "origin"], repo)
    if not re.search(r"(?:github\.com[:/])williamwhorton/The-Producer(?:\.git)?$", remote):
        raise Blocked("Origin remote does not point to the intended GitHub repository.")
    named = json_cmd(["gh", "repo", "view", REPOSITORY, "--json", "nameWithOwner"], repo)
    if named.get("nameWithOwner") != REPOSITORY:
        raise Blocked("GitHub repository identity differs from configured repository.")
    run_cmd(["gh", "auth", "status"], repo)
    version = run_cmd(["opencode", "--version"], repo)
    run_cmd(["opencode", "run", "--help"], repo)
    if not version:
        raise Blocked("Cannot determine installed OpenCode version.")
    if not (repo / ".opencode/agents/producer-reviewer.md").is_file():
        raise Blocked("Missing project Reviewer profile.")
    review_config = (repo / ".opencode/agents/producer-reviewer.md").read_text()
    if "mode: primary" not in review_config or "effect: deny" not in review_config:
        raise Blocked("Reviewer profile not verified as primary with deny rules.")
    data = issue_details(issue, repo)
    if not allow_open_pr:
        existing_prs(issue, repo)
    print(f"OpenCode {version}; issue #{issue}: {data['title']} ({data['url']})")
    print(f"Requested cloud model: {model}. Ensure it uses ChatGPT plan authentication.")
    return data



def registered_worktrees(repo: Path) -> list[dict]:
    entries = []
    raw = run_cmd(["git", "worktree", "list", "--porcelain"], repo)
    for record in raw.split("\n\n"):
        item = {}
        for line in record.splitlines():
            key, _, value = line.partition(" ")
            if key == "worktree":
                item["path"] = Path(value).resolve()
            elif key in ("branch", "HEAD", "detached", "locked", "prunable"):
                item[key] = value
        if "path" in item:
            entries.append(item)
    return entries


def primary_checkout(repo: Path) -> None:
    trees = registered_worktrees(repo)
    if not trees or trees[0]["path"] != repo:
        raise Blocked("Run from the primary repository root, not a linked worktree or subdirectory.")


@contextmanager
def pilot_lock(run_home: Path, *, read_only=False):
    if not read_only:
        run_home.mkdir(parents=True, exist_ok=True)
    # Leave the inode in place so all local runner invocations contend on the same lock.
    try:
        handle = (run_home / "ready-pilot.lock").open("r" if read_only else "a")
    except FileNotFoundError:
        if not read_only:
            raise
        yield
        return
    with handle:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise Blocked("Another local runner holds the local lock.") from exc
        yield


def refuse_active_work(repo: Path, run_home: Path) -> None:
    terminal = {"blocked", "changes_requested", "ready_for_human_acceptance"}
    for entry in run_home.iterdir():
        if not re.fullmatch(r"issue-\d+(?:-(?:(?:review|correct)-pr|resume)-.+)?", entry.name):
            continue
        try:
            state = json.loads((entry / "state.json").read_text())
        except (OSError, ValueError) as exc:
            raise Blocked(f"Cannot verify whether {entry} is active; inspect its local state.") from exc
        if not isinstance(state, dict) or state.get("phase") not in terminal:
            raise Blocked(f"Active or unfinished run at {entry}; inspect it before starting another run.")

    for tree in registered_worktrees(repo):
        path = tree["path"]
        branch = tree.get("branch", "").removeprefix("refs/heads/")
        named = path.parent == repo.parent and re.fullmatch(
            rf"{re.escape(repo.name)}-(?:agent|review|issue)-\d+(?:-.+)?", path.name)
        if (named or re.match(r"^agent/issue-\d+(?:[-/]|$)", branch)) and worktree_in_use(path):
            raise Blocked(f"An active process is using {path}; do not start parallel work.")


def worktree_in_use(path: Path) -> bool:
    """Linux check: refuse removal while any process has cwd in the checkout."""
    proc = Path("/proc")
    if not proc.is_dir():
        raise Blocked("Cannot verify active processes without /proc.")
    for entry in proc.iterdir():
        if not entry.name.isdigit() or int(entry.name) == os.getpid():
            continue
        try:
            cwd = Path(os.readlink(entry / "cwd"))
        except (OSError, PermissionError):
            continue
        if cwd == path or path in cwd.parents:
            return True
    return False


def pr_preserves_head(repo: Path, branch: str, sha: str, merged_only: bool) -> bool:
    results = json_cmd(["gh", "pr", "list", "--repo", REPOSITORY, "--state", "all",
                        "--head", branch, "--limit", "100",
                        "--json", "state,headRefName,headRefOid"], repo)
    if not isinstance(results, list):
        return False
    allowed = ("MERGED",) if merged_only else ("OPEN", "CLOSED", "MERGED")
    return any(p.get("headRefName") == branch and p.get("headRefOid") == sha
               and p.get("state") in allowed for p in results)


def merged_pr_contains_review_commit(repo: Path, issue: int, sha: str,
                                     pr_url: str | None) -> bool:
    """For old runner logs, establish a detached SHA was part of a merged PR.

    This is only a fallback when an older runner did not record review SHA
    history. Do not trust a directory's name or the local commit alone.
    """
    if not isinstance(pr_url, str):
        return False
    match = re.fullmatch(
        rf"https://github\.com/{re.escape(REPOSITORY)}/pull/([0-9]+)", pr_url)
    if not match or not re.fullmatch(r"[0-9a-f]{40}", sha):
        return False
    pr = json_cmd(["gh", "pr", "view", match[1], "--repo", REPOSITORY,
                   "--json", "state,headRefOid,body"], repo)
    if (not isinstance(pr, dict) or pr.get("state") != "MERGED"
            or not closes_issue(pr.get("body") or "", issue)
            or not re.fullmatch(r"[0-9a-f]{40}", pr.get("headRefOid") or "")):
        return False
    result = subprocess.run(
        ["git", "merge-base", "--is-ancestor", sha, pr["headRefOid"]],
        cwd=repo, capture_output=True, check=False)
    return result.returncode == 0


class RetainWorktree(Blocked):
    """An ordinary cleanup safeguard, not an operational failure."""


def godot_ignored_cache_dirs(worktree: Path, ignored: list[str]) -> list[Path]:
    """Recognize only disposable .godot caches, including nested Godot projects."""
    caches: set[Path] = set()
    for name in ignored:
        relative = Path(name)
        if relative.is_absolute() or ".." in relative.parts or ".godot" not in relative.parts:
            raise RetainWorktree("ignored files outside disposable .godot cache")
        cache_parts = relative.parts[:relative.parts.index(".godot") + 1]
        cache = worktree.joinpath(*cache_parts)
        if cache.is_symlink() or not cache.is_dir():
            raise RetainWorktree("Godot cache is not a normal directory; refusing to delete it")
        if not cache.resolve().is_relative_to(worktree.resolve()):
            raise RetainWorktree("Godot cache resolves outside the worktree")
        caches.add(cache)
    return sorted(caches)


def cleanup_worktrees(repo: Path, *, issue: int | None = None,
                      fail_on_error: bool = False) -> tuple[int, list[str]]:
    """Remove only inactive, clean, owned worktrees with safely preserved commits.

    This deliberately never calls git worktree remove --force or deletes logs.
    Board-managed handoffs stop on operational errors, not ordinary retention.
    """
    repo = repo.resolve()
    known: set[Path] = set()
    review_heads: dict[Path, str] = {}
    review_prs: dict[int, str] = {}
    state_home = repo.parent / f".{repo.name}-agent-runs"
    if state_home.is_dir():
        for file in state_home.glob("issue-*/state.json"):
            try:
                state = json.loads(file.read_text())
            except (OSError, ValueError):
                continue
            if issue is not None and state.get("issue") != issue:
                continue
            if isinstance(state.get("issue"), int) and isinstance(state.get("pr"), str):
                review_prs[state["issue"]] = state["pr"]
            for name in ("development_worktree", "review_worktree"):
                value = state.get(name)
                if isinstance(value, str):
                    known.add(Path(value).resolve())
            if isinstance(state.get("review_worktree"), str) and isinstance(state.get("head_sha"), str):
                review_heads[Path(state["review_worktree"]).resolve()] = state["head_sha"]
            for prior in state.get("review_worktrees", []):
                if isinstance(prior, dict) and isinstance(prior.get("path"), str):
                    recorded = Path(prior["path"]).resolve()
                    known.add(recorded)
                    if isinstance(prior.get("sha"), str):
                        review_heads[recorded] = prior["sha"]
    removed, skipped = 0, []
    for record in registered_worktrees(repo):
        path = record["path"]
        if path == repo or path.parent != repo.parent:
            continue
        name = path.name
        is_review = name.startswith(repo.name + "-review-")
        is_agent = name.startswith(repo.name + "-agent-")
        is_legacy = bool(re.fullmatch(rf"{re.escape(repo.name)}-issue-\d+[-\w]*", name))
        if not (is_review or is_agent or is_legacy):
            continue
        if issue is not None and path not in known:
            continue
        try:
            if worktree_in_use(path):
                raise RetainWorktree("a running process is using this checkout")
            if run_cmd(["git", "-C", str(path), "status", "--porcelain",
                        "--untracked-files=all"], repo):
                raise RetainWorktree("uncommitted or untracked files exist")
            ignored = run_cmd(["git", "-C", str(path), "status", "--porcelain",
                               "-z", "--ignored", "--untracked-files=all"], repo,
                              nul_delimited=True)
            extras = [entry[3:] for entry in ignored.split("\0") if entry.startswith("!! ")]
            cache_dirs = godot_ignored_cache_dirs(path, extras)
            head = run_cmd(["git", "-C", str(path), "rev-parse", "HEAD"], repo)
            branch = record.get("branch", "").removeprefix("refs/heads/")
            if is_review and "detached" in record:
                if review_heads.get(path) != head:
                    match = re.match(rf"{re.escape(repo.name)}-review-(\d+)-", name)
                    review_issue = int(match[1]) if match else None
                    if review_issue is None or not merged_pr_contains_review_commit(
                            repo, review_issue, head, review_prs.get(review_issue)):
                        raise RetainWorktree("detached review commit not verified in runner state or merged PR")
            elif branch and pr_preserves_head(repo, branch, head, is_legacy):
                pass
            elif (branch and is_agent and not is_legacy and
                  subprocess.run(["git", "-C", str(path), "merge-base",
                                  "--is-ancestor", "HEAD", "origin/main"],
                                 capture_output=True, check=False).returncode == 0):
                # Failed before the Developer created any unique commits.
                pass
            else:
                raise RetainWorktree("local commit is not verified on an eligible GitHub PR")
            # Godot's generated .godot caches are safe to remove; Git refuses
            # worktree removal when ignored generated files remain in the checkout.
            # Never delete any other ignored content or follow cache symlinks.
            for cache_dir in cache_dirs:
                shutil.rmtree(cache_dir)
            run_cmd(["git", "worktree", "remove", str(path)], repo, timeout=120)
            removed += 1
            print(f"CLEANED: {path}", flush=True)
        except (Blocked, OSError) as exc:
            skipped.append(f"{path}: {exc}")
            print(f"RETAINED: {path} ({exc})", flush=True)
            if fail_on_error and not isinstance(exc, RetainWorktree):
                raise Blocked(skipped[-1]) from exc
    print(f"Worktree cleanup: {removed} removed, {len(skipped)} retained.", flush=True)
    return removed, skipped


def archive_blocked_run(repo: Path, issue: int, state_dir: Path) -> Path:
    """Allow an explicitly authorized retry without discarding old audit logs.

    Only an earlier blocked run with no PR and no surviving worktrees may be
    archived. Uncommitted/active/unknown worktrees must be investigated rather
    than overwritten by another agent.
    """
    state_file = state_dir / "state.json"
    try:
        previous = json.loads(state_file.read_text())
    except (OSError, ValueError) as exc:
        raise Blocked("Cannot inspect old run state; refusing automatic retry.") from exc
    if (previous.get("issue") != issue or previous.get("phase") != "blocked"
            or previous.get("pr")):
        raise Blocked("Retry is only allowed for a blocked run with no PR.")
    old_branch = previous.get("branch")
    if isinstance(old_branch, str) and old_branch:
        prior_prs = json_cmd(["gh", "pr", "list", "--repo", REPOSITORY,
                             "--state", "all", "--head", old_branch,
                             "--limit", "100", "--json", "number"], repo)
        if not isinstance(prior_prs, list) or prior_prs:
            raise Blocked("Previous branch has a GitHub PR or cannot be verified; "
                          "do not duplicate that work.")
    _, retained = cleanup_worktrees(repo, issue=issue)
    if retained:
        raise Blocked("Previous run still owns worktrees that could not be cleaned: "
                      + "; ".join(retained))
    registered = {x["path"] for x in registered_worktrees(repo)}
    candidates = [previous.get("development_worktree"),
                  previous.get("review_worktree")]
    candidates += [x.get("path") for x in previous.get("review_worktrees", [])
                   if isinstance(x, dict)]
    for item in candidates:
        if not isinstance(item, str):
            continue
        path = Path(item).resolve()
        if path in registered or path.exists():
            raise Blocked(f"Previous run worktree still exists: {path}")
    archive = state_dir.with_name(
        state_dir.name + "-history-" +
        dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        + "-" + secrets.token_hex(3))
    state_dir.rename(archive)
    print(f"Preserved previous blocked run logs: {archive}", flush=True)
    return archive


def fetch_pr_head(repo: Path, pr: dict) -> str:
    run_cmd(["git", "fetch", "origin", pr["headRefName"]], repo, timeout=120)
    sha = run_cmd(["git", "rev-parse", "FETCH_HEAD"], repo)
    if sha != pr["headRefOid"]:
        raise Blocked("PR head changed while fetching the authorized checkout.")
    return sha


def run_reviewer(review: Path, log_path: Path, timeout: int, model: str, prompt: str) -> tuple[str, str]:
    # A fresh standalone invocation's JSON stdout is the authority. Tool output
    # is nested in tool_use events; stderr is audited separately, never parsed.
    output = run_agent(
        ["opencode", "run", "--standalone", "--agent", "producer-reviewer", "--model",
         model, "--format", "json", prompt], review, log_path, timeout,
        stderr_path=log_path.with_suffix(".stderr.log"))
    verdict, report = review_verdict(output)
    # Leave the stored report intact, but do not execute terminal control sequences.
    display = re.sub(r"[\x00-\x08\x0b-\x1f\x7f-\x9f]", lambda m: ascii(m[0])[1:-1], report)
    print(f"Independent review report:\n{display}\nValidated reviewer verdict: {verdict}", flush=True)
    return verdict, report


def run_independent_review(repo: Path, review: Path, state_dir: Path, issue: int, pr: dict,
                           model: str, timeout: int, *, human_findings: str = "") -> str:
    sha = fetch_pr_head(repo, pr)
    run_cmd(["git", "worktree", "add", "--detach", str(review), sha], repo, timeout=120)
    write_state(state_dir / "state.json", phase="reviewing", review_worktree=str(review),
                review_worktrees=[{"path": str(review), "sha": sha}], review_attempt=0)
    verify_checkout(review, expected_sha=sha)
    prepare_review_checks(repo, review, sha)
    prompt = review_prompt(issue, pr, review)
    if human_findings:
        prompt += (
            "\nIndependently reproduce or verify the Creative Director's acceptance findings "
            "against this corrected head; check that the updated Human Testing steps "
            f"actually exercise the reported failure.\n\nHuman findings:\n{human_findings}"
        )
    verdict, _ = run_reviewer(review, state_dir / "review-0.log", timeout, model, prompt)
    return verdict


def review_existing_pr(args: argparse.Namespace) -> int:
    """Independent review of an existing PR, without restarting Build.

    Explicit user invocation is the authorization for this read-only action.
    The normal develop/review run for the issue may remain blocked or complete.
    """
    repo = Path(args.repo).expanduser().resolve()
    if not repo.is_dir():
        raise Blocked(f"Repository directory not found: {repo}")
    model = require_model(args.model)
    issue = args.issue
    pr_number = args.review_pr
    preflight(repo, issue, model, allow_open_pr=True)
    overview = json_cmd(
        ["gh", "pr", "view", str(pr_number), "--repo", REPOSITORY,
         "--json", "number,headRefName,state"], repo)
    if not isinstance(overview, dict) or overview.get("number") != pr_number:
        raise Blocked("Cannot verify requested PR number.")
    if overview.get("state") != "OPEN":
        raise Blocked("Review-only mode requires an open PR.")
    branch = overview.get("headRefName")
    if not isinstance(branch, str) or not branch.startswith("agent/"):
        raise Blocked("Review-only mode requires an agent/ issue branch.")
    pr = pr_details(branch, issue, repo)
    if pr["number"] != pr_number:
        raise Blocked("PR branch resolves to a different PR; refusing review.")
    if args.dry_run:
        print(f"DRY RUN: would independently review {pr['url']} for Issue #{issue}, "
              f"head {pr['headRefOid']}, using model {model}.")
        print("No AI session, Git fetch, state file, or worktree created.")
        return 0

    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_id = f"{issue}-{stamp}-{secrets.token_hex(3)}"
    review = repo.parent / f"{repo.name}-review-{run_id}-pr{pr_number}"
    state_dir = (repo.parent / f".{repo.name}-agent-runs" /
                 f"issue-{issue}-review-pr-{pr_number}-{stamp}-{secrets.token_hex(3)}")
    state_dir.mkdir(parents=True, exist_ok=False)
    state_file = state_dir / "state.json"
    write_state(state_file, issue=issue, pr=pr["url"], head_sha=pr["headRefOid"],
                model=model, phase="preparing_review", review_attempt=0)
    try:
        sha = pr["headRefOid"]
        verdict = run_independent_review(repo, review, state_dir, issue, pr,
                                         model, args.timeout_minutes * 60)
        current = pr_details(branch, issue, repo)
        if (current["number"], current["headRefOid"]) != (pr_number, sha):
            raise Blocked("PR number or head changed during independent review; verdict is stale.")
        write_state(state_file, last_verdict=verdict)
        if verdict == "APPROVE":
            write_state(state_file, phase="ready_for_human_acceptance")
            print(f"REVIEWED: {pr['url']} at {sha}", flush=True)
            print("Reviewer recommended APPROVE; human acceptance and merge "
                  f"remain required. Transcript: {state_dir / 'review-0.log'}",
                  flush=True)
            return 0
        if verdict == "REQUEST_CHANGES":
            write_state(state_file, phase="changes_requested")
            raise Blocked("Reviewer requested changes to existing PR; do not "
                          f"restart development. Inspect {state_dir / 'review-0.log'}")
        raise Blocked("Reviewer could not independently verify existing PR; "
                      f"inspect {state_dir / 'review-0.log'}")
    except (Blocked, OSError, KeyboardInterrupt) as exc:
        record_failure(state_file, exc)
        if not isinstance(exc, KeyboardInterrupt):
            report_supervised_failure(issue, exc)
        raise
    finally:
        try:
            _, retained = cleanup_worktrees(repo, issue=issue)
            write_state(state_file, cleanup_pending=retained)
        except (Blocked, OSError) as exc:
            print(f"CLEANUP WARNING: {exc}", file=sys.stderr)
            write_state(state_file, cleanup_pending=[str(exc)])


def correctable_pr(repo: Path, issue: int, number: int, *, require_evidence: bool) -> dict:
    overview = json_cmd(["gh", "pr", "view", str(number), "--repo", REPOSITORY,
                         "--json", "number,headRefName"], repo)
    if not isinstance(overview, dict) or overview.get("number") != number:
        raise Blocked("Cannot verify the requested correction PR.")
    branch = overview.get("headRefName")
    if not isinstance(branch, str) or not re.fullmatch(
            rf"agent/issue-{issue}(?:[-/][A-Za-z0-9._/-]+)?", branch):
        raise Blocked("Correction requires an agent/issue branch for the exact assigned issue.")
    run_cmd(["git", "check-ref-format", f"refs/heads/{branch}"], repo)
    pr = pr_details(branch, issue, repo, require_evidence=require_evidence)
    if pr["number"] != number or pr.get("isCrossRepository") is not False:
        raise Blocked("Correction requires the exact open PR with a branch in this repository.")
    return pr


def verify_correction_policy(repo: Path, sha: str) -> None:
    if run_cmd(["git", "diff", "--name-only", "--no-renames", "HEAD", sha, "--",
                ".opencode", "opencode.json", "opencode.jsonc"], repo):
        raise Blocked("PR OpenCode configuration differs from the trusted main checkout; "
                      "verify permissions and use a separately supervised manual handoff.")


def correct_existing_pr(args: argparse.Namespace, repo: Path, run_home: Path) -> int:
    if not args.dry_run and not args.approve_correction:
        raise Blocked("Correction requires explicit human authorization.")
    issue, number = args.issue, args.correct_pr
    model = require_model(args.model)
    findings = args.findings.strip()
    timeout = args.timeout_minutes * 60
    verify_checkout(repo, expected_branch=BASE_BRANCH)
    if run_cmd(["git", "status", "--porcelain", "--untracked-files=all"], repo):
        raise Blocked("Correction requires a clean primary checkout on main.")
    scope = preflight(repo, issue, model, allow_open_pr=True)
    authorization = verify_assignment(issue, scope)
    origin_url = rf"(?:https://github\.com/|ssh://git@github\.com/|git@github\.com:){re.escape(REPOSITORY)}(?:\.git)?"
    for purpose, options in (("fetch", []), ("push", ["--push"])):
        remote = run_cmd(["git", "remote", "get-url", *options, "--all", "origin"], repo)
        if not re.fullmatch(origin_url, remote):
            raise Blocked(f"Correction requires exactly one origin {purpose} URL for the intended repository.")
    pr = correctable_pr(repo, issue, number, require_evidence=False)
    branch, initial_sha = pr["headRefName"], pr["headRefOid"]
    if initial_sha != args.expect_head:
        raise Blocked(f"Authorized SHA is stale; PR #{number} now has head {initial_sha}.")
    if any(tree.get("branch") == f"refs/heads/{branch}" for tree in registered_worktrees(repo)):
        raise Blocked(f"{branch} is already checked out; inspect and reconcile that worktree first.")
    local_sha = run_cmd(["git", "for-each-ref", "--format=%(objectname)", f"refs/heads/{branch}"], repo)
    if local_sha and local_sha != initial_sha:
        raise Blocked("Existing local branch differs from the authorized head; preserve and reconcile it manually.")
    if args.dry_run:
        print(f"DRY RUN: would correct {pr['url']} for Issue #{issue} at {initial_sha} "
              "and independently review its new head. No fetch, writes, or AI sessions.")
        return 0

    refuse_active_work(repo, run_home)
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_id = f"{issue}-{stamp}-{secrets.token_hex(3)}"
    state_dir = run_home / f"issue-{issue}-correct-pr-{number}-{run_id}"
    dev = repo.parent / f"{repo.name}-agent-{run_id}-correct-pr{number}"
    review = repo.parent / f"{repo.name}-review-{run_id}-correct-pr{number}"
    state_dir.mkdir(exist_ok=False)
    state_file = state_dir / "state.json"
    print(f"Correction log/state: {state_dir}", flush=True)
    try:
        write_state(state_file, phase="preparing_correction", issue=issue, pr=pr["url"],
                    branch=branch, model=model, authorized_head=initial_sha,
                    head_sha=initial_sha, human_findings=findings, development_worktree=str(dev))
        fetch_pr_head(repo, pr)
        verify_correction_policy(repo, initial_sha)
        if local_sha:
            target = [str(dev), branch]
        else:
            target = ["-b", branch, str(dev), initial_sha]
        run_cmd(["git", "worktree", "add", *target], repo, timeout=120)
        verify_checkout(dev, expected_branch=branch)
        if (run_cmd(["git", "rev-parse", "HEAD"], dev) != initial_sha
                or run_cmd(["git", "status", "--porcelain", "--untracked-files=all"], dev)):
            raise Blocked("Correction checkout must be clean at the authorized PR head.")
        if issue_details(issue, repo) != scope:
            raise Blocked("Issue scope changed while preparing the correction; reconfirm authorization.")
        if verify_assignment(issue, scope) != authorization:
            raise Blocked("Assignment changed while preparing the correction; reconfirm authorization.")
        if correctable_pr(repo, issue, number, require_evidence=False) != pr:
            raise Blocked("PR changed while preparing the correction; reconfirm before launching Build.")
        write_state(state_file, phase="correcting")
        prompt = (
            f"Correct only the Creative Director's acceptance findings for Issue #{issue}, "
            f"existing PR #{number} ({pr['url']}). Your isolated worktree is {dev} on branch "
            f"{branch} at {initial_sha}. Before editing, confirm pwd, Git root, branch and "
            "HEAD with separate commands. Stop if any differ. Read AGENTS.md, "
            "docs/agent-workflow.md, the exact issue, parent fixtures and existing PR. "
            "Stop if the findings are ambiguous or expand approved scope. Run bounded relevant "
            "tests and GUI inspection when applicable; report only observed evidence. "
            "Push ordinary new commits to the same branch and edit the same PR, retaining "
            "its issue link and prior history. Update Evidence and the actual ## Human Testing "
            "steps with exact commands and expected corrected outcomes. Do not create a new PR, "
            "rewrite history, change permissions, post status commands, close the issue or merge.\n\n"
            f"Human acceptance findings:\n{findings}"
        )
        run_agent(["opencode", "run", "--standalone", "--agent", "build", "--model",
                   model, prompt], dev, state_dir / "developer-0.log", timeout)

        verify_checkout(dev, expected_branch=branch)
        corrected = correctable_pr(repo, issue, number, require_evidence=True)
        sha = corrected["headRefOid"]
        if (corrected["headRefName"] != branch or sha == initial_sha
                or run_cmd(["git", "rev-parse", "HEAD"], dev) != sha):
            raise Blocked("Correction must push a new commit from this checkout to the same PR.")
        write_state(state_file, head_sha=sha)
        run_cmd(["git", "merge-base", "--is-ancestor", initial_sha, sha], dev)
        if run_cmd(["git", "status", "--porcelain", "--untracked-files=all"], dev):
            raise Blocked("Correction left uncommitted or untracked work; inspect before review.")
        if human_testing_section(corrected["body"]) == human_testing_section(pr["body"]):
            raise Blocked("Correction must update the PR's Human Testing instructions.")
        verify_correction_policy(repo, sha)
        if issue_details(issue, repo) != scope:
            raise Blocked("Issue scope changed during correction; reconfirm before review.")
        write_state(state_file, phase="preparing_review")
        verdict = run_independent_review(repo, review, state_dir, issue, corrected, model,
                                         timeout, human_findings=findings)
        write_state(state_file, last_verdict=verdict)
        if correctable_pr(repo, issue, number, require_evidence=True) != corrected:
            raise Blocked("PR changed during independent review; verdict is stale.")
        if issue_details(issue, repo) != scope:
            raise Blocked("Issue scope changed during review; verdict is stale.")
        if verdict != "APPROVE":
            raise Blocked(f"Independent review returned {verdict}; inspect {state_dir / 'review-0.log'}.")
        write_state(state_file, phase="ready_for_human_acceptance")
        print(f"READY FOR YOUR ACCEPTANCE: {corrected['url']} at {sha}; "
              f"review verdict {verdict}; logs: {state_dir}. Human acceptance and merge remain required.")
    except (Blocked, OSError, KeyboardInterrupt) as exc:
        record_failure(state_file, exc)
        if not isinstance(exc, KeyboardInterrupt):
            report_supervised_failure(issue, exc)
        raise

    try:
        _, retained = cleanup_worktrees(repo, issue=issue)
        write_state(state_file, cleanup_pending=retained)
    except (Blocked, OSError) as exc:
        print(f"CLEANUP WARNING: {exc}", file=sys.stderr)
        write_state(state_file, cleanup_pending=[str(exc)])
    return 0


def verify_assignment(issue, details, *, require_ready=False):
    # Import here: the read-only selector also uses the runner's Git helpers.
    if __package__:
        from . import read_ready as board
    else:
        import read_ready as board
    try:
        scope = board.verified_scope(issue, details)
        if require_ready:
            _, _, statuses = board.project_issues(board.configured_project())
            if statuses["Ready"].count(issue) != 1:
                raise Blocked(f"#{issue}: expected exactly one native Ready card")
        return scope
    except (board.ReadError, board.SelectionError, ValueError, AttributeError, KeyError, TypeError) as error:
        raise Blocked(f"Cannot verify assignment #{issue}: {error}") from error


def orchestrate(args: argparse.Namespace, *, claim=None, verify_status=None, before_review=None) -> int:
    repo = Path(args.repo).expanduser().resolve()
    if not repo.is_dir():
        raise Blocked(f"Repository directory not found: {repo}")
    model = require_model(args.model)
    issue = args.issue
    info = preflight(repo, issue, model)
    run_home = repo.parent / f".{repo.name}-agent-runs"
    require_reconciled_claim(run_home, issue)
    state_dir = run_home / f"issue-{issue}"
    if state_dir.exists() and not args.retry_blocked:
        raise Blocked(f"Existing run for Issue #{issue}: {state_dir}. "
                      "For a previous blocked run with no PR, use --retry-blocked "
                      "with --approve-issue after inspecting its last error.")
    if claim is None:
        verify_assignment(issue, info, require_ready=True)
    else:
        approved_scope = verify_assignment(issue, info)
    if args.dry_run:
        print(f"DRY RUN: would create a separate worktree from origin/{BASE_BRANCH}, "
              "launch OpenCode Build and Reviewer as fresh sessions, and leave PR unmerged.")
        print("No branches, worktrees, agent sessions, or state files created.")
        return 0
    if not args.approve_issue:
        raise Blocked("Execution requires --approve-issue, explicitly authorizing "
                      "this open issue for the supervised pilot. Use --dry-run first.")
    if args.retry_blocked and not state_dir.is_dir():
        raise Blocked("--retry-blocked requires an existing blocked run state.")
    run_cmd(["git", "fetch", "origin", BASE_BRANCH], repo, timeout=120)
    run_cmd(["git", "rev-parse", "--verify", f"origin/{BASE_BRANCH}"], repo)
    if args.retry_blocked:
        verify_assignment(issue, info, require_ready=True)
        archive_blocked_run(repo, issue, state_dir)
    stamp = dt.datetime.now(dt.timezone.utc).strftime("%Y%m%dT%H%M%SZ")
    run_id = f"{issue}-{stamp}-{secrets.token_hex(3)}"
    branch = f"agent/issue-{issue}-{stamp.lower()}-{secrets.token_hex(2)}"
    dev = repo.parent / f"{repo.name}-agent-{run_id}"
    board_managed = claim is not None
    board_instruction = (" The host pilot owns Project status for this assignment. "
                         "Do not post /status comments or edit the Project card."
                         if board_managed else "")
    state_file = state_dir / "state.json"
    assignment = dict(issue=issue, title=info["title"], model=model, branch=branch,
                      development_worktree=str(dev), created_at=stamp, approved_by_human=True)
    completed = False
    interrupted = False
    launch = claim(issue) if board_managed else None
    last_eligible = (isinstance(launch, ClaimLaunch) and launch.last_eligible
                     and before_review is not None)
    state_dir.mkdir(parents=True, exist_ok=False)
    try:
        signal_state = {"queue_replenishment": {"request_id": f"queue-v1-{run_id}"}} if last_eligible else {}
        write_state(state_file, phase="starting", **assignment, **signal_state)
        print(f"Run log/state: {state_dir}")
        run_cmd(["git", "worktree", "add", "-b", branch, str(dev),
                 f"origin/{BASE_BRANCH}"], repo, timeout=120)
        write_state(state_file, phase="developing")
        verify_checkout(dev, expected_branch=branch)
        prompt = developer_prompt(issue, branch, dev) + board_instruction
        latest_scope = verify_assignment(issue, info, require_ready=not board_managed)
        if board_managed and latest_scope != approved_scope:
            raise Blocked("Approved issue scope or publication revision changed during the claim.")
        if verify_status is not None:
            verify_status(issue, "In Progress")
        run_agent(["opencode", "run", "--standalone", "--agent", "build", "--model", model,
                   prompt], dev, state_dir / "developer-0.log", args.timeout_minutes * 60,
                  **({"on_start": launch} if launch is not None else {}))
        verify_checkout(dev, expected_branch=branch)
        pr = pr_details(branch, issue, repo)
        write_state(state_file, phase="reviewing", pr=pr["url"], head_sha=pr["headRefOid"])
        if last_eligible:
            before_review(state_file, pr)
        for attempt in range(2):
            # Fetch remote head, then review the exact GitHub PR commit detached.
            run_cmd(["git", "fetch", "origin", branch], repo, timeout=120)
            actual_sha = run_cmd(["git", "rev-parse", "FETCH_HEAD"], repo)
            if actual_sha != pr["headRefOid"]:
                raise Blocked("PR commit changed while preparing review; stop to avoid a stale review.")
            review = repo.parent / f"{repo.name}-review-{run_id}-{attempt}"
            run_cmd(["git", "worktree", "add", "--detach", str(review), actual_sha],
                    repo, timeout=120)
            state = json.loads(state_file.read_text())
            history = state.get("review_worktrees", [])
            history.append({"path": str(review), "sha": actual_sha})
            write_state(state_file, phase="reviewing", review_worktree=str(review),
                        review_worktrees=history, review_attempt=attempt,
                        head_sha=actual_sha)
            verify_checkout(review, expected_sha=actual_sha)
            prepare_review_checks(repo, review, actual_sha)
            verdict, review_text = run_reviewer(
                review, state_dir / f"review-{attempt}.log", args.timeout_minutes * 60,
                model, review_prompt(issue, pr, review))
            latest = pr_details(branch, issue, repo)
            if (latest["number"], latest["headRefOid"]) != (pr["number"], actual_sha):
                raise Blocked("PR head or number changed during review; verdict is stale.")
            write_state(state_file, last_verdict=verdict)
            if verdict == "APPROVE":
                if verify_status is not None:
                    print(f"Technical review: {verdict}; {pr['url']} at {pr['headRefOid']}; logs: {state_dir}")
                    verify_status(issue, "In Review", pending="In Progress")
                    # The PR can change while the status workflow catches up.
                    latest = pr_details(branch, issue, repo)
                    if (latest["number"], latest["headRefOid"]) != (pr["number"], pr["headRefOid"]):
                        raise Blocked("PR number or head changed during Project handoff; verdict is stale.")
                write_state(state_file, phase="ready_for_human_acceptance")
                completed = True
                print(f"READY FOR YOUR ACCEPTANCE: {pr['url']}")
                print(f"Issue #{issue}, verified PR head {pr['headRefOid']}, "
                      f"review verdict {verdict}; logs: {state_dir}")
                print("Human visual acceptance and merge remain required.")
                return 0
            if verdict == "UNABLE_TO_VERIFY":
                outcome = ReviewUnableToVerify(pr, state_dir / f"review-{attempt}.log")
                outcome.require_same_pr(latest)
                raise outcome
            if attempt:
                raise Blocked("Independent review still requests changes after one correction cycle.")
            verify_assignment(issue, info)
            write_state(state_file, phase="correcting")
            verify_checkout(dev, expected_branch=branch)
            prompt = correction_prompt(issue, pr, review_text) + board_instruction
            if verify_status is not None:
                verify_status(issue, "In Review")
            run_agent(["opencode", "run", "--standalone", "--agent", "build", "--model",
                       model, prompt], dev,
                      state_dir / "developer-1.log", args.timeout_minutes * 60)
            verify_checkout(dev, expected_branch=branch)
            updated = pr_details(branch, issue, repo)
            if updated["number"] != pr["number"] or updated["headRefOid"] == pr["headRefOid"]:
                raise Blocked("Correction did not update the same PR with a new commit.")
            pr = updated
            write_state(state_file, head_sha=pr["headRefOid"])
        raise Blocked("No decisive review outcome.")
    except (Blocked, OSError) as exc:
        record_failure(state_file, exc)
        find_failure_pr(exc, branch, issue, repo)
        if not board_managed:
            report_supervised_failure(issue, exc)
        raise
    except KeyboardInterrupt as exc:
        interrupted = True
        if not completed:
            detail = str(exc) or "Assignment interrupted."
            write_state(state_file, phase="blocked",
                        reason=f"{detail} Inspect the Project card and retained artifacts before any retry.",
                        **assignment)
        raise
    finally:
        if not interrupted and (not board_managed or completed):
            try:
                _, retained = (cleanup_worktrees(repo, issue=issue, fail_on_error=True) if board_managed
                               else cleanup_worktrees(repo))
                write_state(state_file, cleanup_pending=retained)
            except (Blocked, OSError) as exc:
                print(f"CLEANUP WARNING: {exc}", file=sys.stderr)
                write_state(state_file, cleanup_pending=[str(exc)])
                if board_managed:
                    raise


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("issue", type=int, nargs="?", help="approved GitHub issue number")
    parser.add_argument("--cleanup-worktrees", action="store_true", help="clean idle completed worktrees")
    parser.add_argument("--repo", default=".", help="path to the main repository checkout")
    parser.add_argument("--model", help="explicit OpenAI model ID from OpenCode")
    parser.add_argument("--dry-run", action="store_true", help="preflight only; no writes or AI runs")
    parser.add_argument("--approve-issue", action="store_true", help="authorize this issue's execution")
    parser.add_argument("--retry-blocked", action="store_true",
                        help="archive a previous blocked run with no PR after safe cleanup")
    modes = parser.add_mutually_exclusive_group()
    modes.add_argument("--review-pr", type=int, help="independently review an existing open PR without running Build")
    modes.add_argument("--correct-pr", type=int, help="correct an existing PR and independently review its new head")
    parser.add_argument("--approve-correction", action="store_true",
                        help="authorize one Build pass for the specified PR head and findings")
    parser.add_argument("--expect-head", help="full PR SHA on which the human findings were observed")
    parser.add_argument("--findings", help="human acceptance findings in 'Steps: ... Actual: ... Expected: ...' format")
    parser.add_argument("--timeout-minutes", type=int, default=60,
                        help="timeout per model session (default: 60)")
    args = parser.parse_args(argv)
    correction_args = args.approve_correction or args.expect_head is not None or args.findings is not None
    if args.correct_pr is None and correction_args:
        parser.error("--approve-correction, --expect-head and --findings require --correct-pr")
    if args.correct_pr is not None:
        if args.correct_pr < 1 or args.approve_issue or args.retry_blocked:
            parser.error("--correct-pr requires a positive PR number and cannot start/retry an assignment")
        if not re.fullmatch(r"[0-9a-f]{40}", args.expect_head or ""):
            parser.error("--correct-pr requires --expect-head with the full 40-character PR SHA")
        findings = (args.findings or "").strip()
        if (len(findings) > 12000 or "\x00" in findings or not re.fullmatch(
                r"Steps:\s*\S.*?\s+Actual:\s*\S.*?\s+Expected:\s*\S.*", findings, re.IGNORECASE | re.DOTALL)):
            parser.error("--correct-pr requires --findings with nonempty Steps, Actual and Expected "
                         "(up to 12000 characters)")
        if not args.dry_run and not args.approve_correction:
            parser.error("--correct-pr requires --approve-correction to launch Build; preview with --dry-run")
    repo = Path(args.repo).expanduser().resolve()
    run_home = repo.parent / f".{repo.name}-agent-runs"
    if args.cleanup_worktrees:
        if (args.issue is not None or args.model or args.dry_run or
                args.approve_issue or args.retry_blocked or args.review_pr is not None
                or args.correct_pr is not None):
            parser.error("--cleanup-worktrees takes no issue/model/approval arguments")
        try:
            primary_checkout(repo)
            if repo.name != "The-Producer":
                raise Blocked("Cleanup must run from the main The-Producer checkout.")
            remote = run_cmd(["git", "remote", "get-url", "origin"], repo)
            if not re.search(r"(?:github\.com[:/])williamwhorton/The-Producer(?:\.git)?$", remote):
                raise Blocked("Origin is not the expected The-Producer repository.")
            with pilot_lock(run_home):
                _, retained = cleanup_worktrees(repo)
            return 2 if retained else 0
        except (Blocked, OSError) as exc:
            print(f"BLOCKED: {exc}", file=sys.stderr)
            return 2
    if args.retry_blocked and args.dry_run:
        parser.error("--retry-blocked must not be combined with --dry-run")
    if args.issue is None or args.issue < 1 or not args.model or not 1 <= args.timeout_minutes <= 180:
        parser.error("provide ISSUE and --model; timeout must be 1–180 minutes")
    if args.review_pr is not None and (args.review_pr < 1 or args.retry_blocked or args.approve_issue):
        parser.error("--review-pr requires an open PR number and cannot perform development/retry")
    if (args.correct_pr is None and args.review_pr is None
            and not args.dry_run and not args.approve_issue):
        parser.error("execution requires --approve-issue; preview with --dry-run")

    def execute() -> int:
        if args.correct_pr is not None:
            return correct_existing_pr(args, repo, run_home)
        return review_existing_pr(args) if args.review_pr is not None else orchestrate(args)

    try:
        if not args.dry_run or args.correct_pr is not None:
            primary_checkout(repo)
        if args.dry_run:
            return execute()
        with pilot_lock(run_home):
            return execute()
    except (Blocked, OSError) as exc:
        print(f"BLOCKED: {exc}", file=sys.stderr)
        return 2


def cli() -> int:
    stopped = False

    def stop(_signum, _frame):
        nonlocal stopped
        if not stopped:
            stopped = True
            raise KeyboardInterrupt

    handlers = {sig: signal.signal(sig, stop) for sig in (signal.SIGINT, signal.SIGTERM)}
    try:
        return main()
    except KeyboardInterrupt:
        print("Interrupted; inspect retained artifacts before proceeding.", file=sys.stderr)
        return 130
    finally:
        for sig, previous in handlers.items():
            signal.signal(sig, previous)


if __name__ == "__main__":
    sys.exit(cli())
