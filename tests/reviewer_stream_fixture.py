"""Offline event fixtures using the OpenCode 2.7.0 run --format json shape."""

import json


def review_step(message, *, text=None, output=None, reason="stop", session="ses_fixture"):
    def event(kind, part_kind, **fields):
        return {
            "type": kind, "sessionID": session, "timestamp": 1,
            "part": {"type": part_kind, "sessionID": session, "messageID": message, **fields},
        }

    yield event("step_start", "step-start", id=f"{message}-start")
    if text is not None:
        yield event("text", "text", id=f"{message}-text", text=text)
    if output is not None:
        yield event("tool_use", "tool", partID=f"{message}-tool", tool="shell",
                    state={"status": "completed", "output": output})
    yield event("step_finish", "step-finish", id=f"{message}-finish", reason=reason)


def event_log(*events):
    return "".join(json.dumps(event) + "\n" for event in events)


def review_response(verdict, report="Evidence checked."):
    return json.dumps({"version": 1, "verdict": verdict, "report": report})


def review_stream(verdict, *, report="Evidence checked.", output=None):
    return response_stream(review_response(verdict, report), output=output)


def response_stream(text, *, output=None):
    tool_step = () if output is None else review_step("msg_tool", output=output, reason="tool-calls")
    return event_log(*tool_step, *review_step("msg_final", text=text))


# Bounded context from the #300 owner report and the reproduced nested test.
# The two #288 captures had different line offsets, but the same verdict pair.
NESTED_SUITE_OUTPUT = (
    "test_completed_agent_with_surviving_child_cannot_handoff "
    "(test_orchestrate.StartupIdentityTests.test_completed_agent_with_surviving_child_cannot_handoff)"
    " ... Starting python3 in /tmp/tmpa36rj2np. Transcript: /tmp/tmpa36rj2np/review.log\n"
    "REVIEW_VERDICT: UNABLE_TO_VERIFY\n"
    "ok\n"
)
