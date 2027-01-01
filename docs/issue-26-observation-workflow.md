# Issue #26 — Producer observation and decision workflow

**Status:** Creative Director approved qualitative design, 2026-12-08 ET; paper prototype for review and merge. No final art or expanded game mechanics.
**References:** #26, #41, ADR-0004, ADR-0005 (as revised), ADR-0007, #17.

## Core principles
- The house is its own UI: minimal, stylistic, world-first and contextual, with accessible alternatives.
- Present evidence, not interpretations. Player alone infers psychological significance; no automated assessments, reports, confidence estimates or private meters.
- Author systems, not outcomes. All live contestant behavior emerges from cognition, circumstances, interactions and autonomous supernatural entities; no scripted contestant narrative events. Authored initial conditions, reusable rules and deterministic QA fixtures are permitted.
- Character performance (movement, posture, expression, orientation, gesture and vocalization) is the intended visual language. Floating behavior labels are temporary prototype instrumentation; private thoughts never appear in normal play. Sensory-equivalent captions remain permissible.

## Surveillance and focus
Composite dollhouse provides visual coverage of every room, like a bank of security monitors. No camera-placement management. Selecting a room or room fixture deliberately anchors the microphone there. Under the approved [#256 control scheme](https://github.com/williamwhorton/The-Producer/issues/256), inspecting a participant opens their dossier summary without retuning, and remote orders do not change focus. Never follow a participant automatically. Pan, zoom, rotation, floor navigation and wall cutaway do not switch focus; clearly identify the focused room even if offscreen. Keep manual pause/speed independent.
- Ordinary sounds and speech: focused room; loud speech/sounds: adjacent rooms when capturable; very loud sounds: throughout house. Whispers may be indistinct even locally. Audibility and intelligibility differ; do not disclose hidden source identity/location or exact words unavailable through the microphone.
- No conversation icon merely because contestants are speaking, even when visible. Player infers speech from physical cues. Speech bubbles/captions only represent actual audible evidence, with intelligible words where captured. Concealed speech may emerge from ordinary behavior in future; no new deception mechanic authorized.
- Retain a single listening attention across speech and phone. Multiple simultaneous conversations within one room: exact mixing/selection remains open; prototype must not silently grant all streams or invent a guaranteed isolation capability. Remote telephone coverage remains open; no automatic remote-side transcript.
- No event-triggered auto-pause, significance alerts, replay, automatic non-dialogue event history or retrospective reconstruction. The approved nightly round checkpoint (#173) automatically pauses for strategic deliberation; it is not a significance alert. Its separate retrospective may summarize already legitimately known facts without adding missed-event history or psychological interpretation; exact content remains open.

## Paper wireframe (schematic; no final style)
```
+-----------------------------------------------------------+
| Day/time    [pause | normal | fast | very fast] [history] [menu] |
|                                                           |
|               DOLLHOUSE / FLOOR VIEW                      |
|   [Parlor: mic focus]        [Study]                       |
|   visible character poses     visible character poses     |
|   [telephone] --> [Ring]      [fixture]                    |
|                                                           |
|        captured speech/sound caption only when audible   |
|   [floor navigation]       [zoom/pan as needed]             |
+-----------------------------------------------------------+
```
Persistent contest UI: time/day, time controls, conversation history, game menu. Floor/navigation affordances compact as needed. Dossiers (select contestant; accessible alternative as needed), queued actions, equipment controls and interactive highlighting are on demand. Select actual world target wherever good UX permits. Hover/focus highlights target; hold a designated input to highlight all currently interactive visible targets, release restores natural view. Remappable/toggle equivalent is a proposed accessibility accommodation; exact binding open. Highlight only known affordances, never strategic significance or hidden events. Anchored compact list/context menu, not radial; dismiss or select another target to close, no automatic pause. Prepared telephone ring, thermostat adjustment and prepared bulb pop via relevant target; passive floorboards operate autonomously. Overnight alteration uses suitable location and the new automatically paused nightly checkpoint (#173; implementation pending). Preparation can add budget, equipment/configuration and completion controls while retaining world-first minimalism; detailed preparation design deferred.

## Evidence and records
Dossiers are separate pre-contest research. On-demand attended speech history groups individual conversation records chronologically. Retain only intelligible words actually captured/attended, time and source/participant/location attribution when established; preserve gaps without guessing continuity or revealing hidden conversation boundaries. No generated dialogue reconstructions or interpretive summaries. A nightly round-end view may report already-known facts under #173; do not create a new observation channel. No automatic history of movement, sounds or other non-dialogue evidence. Pending producer orders are operational state, not surveillance history. Player notes/journal liked but deferred.

## Example walkthrough (illustrative observations, not scripted live events)
1. Player watches two contestants in the Study, selects Study to listen. Actual local intelligible speech becomes accessible and retained with time/source; a whisper remains indistinct. Player infers unease, with no game assessment.
2. Another pair is visible in Parlor; no speech indicator or transcript if inaudible. Player pans to Parlor while listening to Study, then deliberately selects Parlor; Study focus ends. Missed words cannot be recovered. A loud disturbance may be audible without exact origin.
3. Player pauses, selects prepared telephone, queues ring via anchored contextual control, then resumes. Existing validation applies. Any contestant response emerges from simulation, not a scripted reaction. Player observes physical consequences and interprets them independently; no retrospective event log.
4. Open history later: only actually attended intelligible fragments, source/time, no fabricated bridge between fragments. Dossier remains separate; no player notes UI. Manual pause never advances speech or recovers missed words.

## Prototype acceptance / downstream #41
Use existing observation projector and simulation; initial visual behavior placeholders allowed but never private cognition or remote conversation indicators. Provide room-anchored microphone focus, qualitative sound reach/intelligibility, live sensory-equivalent evidence and grouped attended conversation history, minimal contextual interaction/navigation affordances as needed. Do not introduce final character animation, acoustics engine, reports/estimates, automatic event history, player notes, off-site vignettes, final art, new intervention mechanics or complex overlapping-conversation simulation. Test focus changes, offscreen navigation, no follow, quiet/adjacent/very loud cues, whispers, missed speech, source attribution, no replay, no private leakage, manual pause and existing intervention controls. Actual implementation gaps must be identified rather than claiming already implemented features. Exact thresholds, door/floor attenuation, overlapping local speech, remote phone coverage and final visual/accessibility treatment remain open.
