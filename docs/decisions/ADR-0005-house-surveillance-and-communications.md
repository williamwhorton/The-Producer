# ADR-0005 — House surveillance, conversations, and communications

**Status:** APPROVED 2026-11-23 ET under #16; revised by Creative Director 2026-12-08 ET under #26.
**References:** [ADR-0004](ADR-0004-producer-observation-boundary.md), [ADR-0007](ADR-0007-contestant-cognition-and-behavior.md), [#26 observation workflow](../issue-26-observation-workflow.md), #17 pacing. Requirements G-01/02/03/06, O-01–O-07, T-03.

## Context and decision

Complete room visual coverage remains approved. The composite dollhouse represents the producer's bank of security cameras without individual camera management or literal feed mosaics. Sparse/positionable cameras were rejected because sensor management would distract from interpreting contestant behavior. Visual coverage does not grant access to private minds, off-site events or hidden causal truth.

The #26 decision supersedes the original globally visible conversation bubbles and click-to-access speech rules: **one deliberately selected room anchors the active microphone feed and contextual focus**. Selecting a room or world target establishes focus; contestant movement, pan, zoom and floor changes never automatically redirect it. A focused room remains identifiable even offscreen. No automatic pause, slowdown or significance alerts.

## Audio and physical evidence

- Ordinary speech and sounds are local; louder speech and sounds may reach adjacent rooms; very loud sounds may be captured anywhere in the house. Exact thresholds, adjacency across doors/floors and attenuation are open. Captured whispers may be indistinct even locally.
- Audibility is not intelligibility. Only captured sensory evidence may reach player presentation. Do not infer exact words, speaker or origin where not established. No categorical conversation indicator based merely on simulation conversation state. Players infer interaction from physical behavior (orientation, mouth movement, posture, gestures); speech bubbles or captions are equivalent sensory evidence only where actually audible.
- One shared house phone; cell phones prohibited. Remote-side call monitoring and possible violations remain open. No automatic remote-side transcript. Retain single listening attention across speech/phone; exact handling of simultaneous speech within the focused room remains open. Do not silently grant all streams or guarantee an unapproved isolation capability.
- Player alone interprets observations. No automatic psychological assessments, confidence scores, private meters or thoughts. Floating physical behavior labels are provisional; final presentation uses character performance.

## Retention and boundary

Only actually attended intelligible speech is retained as chronological conversation records; time, source and speaker/location attribution only when established by the observation. Preserve gaps without reconstruction or hidden grouping metadata. No automatic non-dialogue surveillance history, replay, retroactive transcript or generated summaries. Dossiers are separate pre-contest research. Player notes deferred. Producer orders and known assets are operational state, not surveillance history.

ADR-0004's source-mediated, detached, allowlisted projection remains mandatory. Default-deny unavailable evidence, private cognition and off-site speech. Keep privileged debug traces separate. Manual pause freezes speech and autonomous activity; focus changes while paused do not recover missed words.

## Validation

Test all-room visual coverage, deliberate room focus including offscreen navigation and no automatic follow, local/adjacent/house-wide sound reach, unintelligible speech, no omniscient conversation indicators, attended-only records and gaps, phone scope restrictions, no replay or private data leakage, and manual pause. Controlled QA fixtures are permitted; live contestant behavior must emerge from cognition and evolving circumstances.

## Remaining decisions

Exact acoustic/intelligibility thresholds, overlapping local speech, remote phone coverage, coverage outside rooms, character/audio art, and detailed accessible presentation remain open. No surveillance hardware-management gameplay or final acoustic engine required. #26 provides the approved qualitative workflow; #41 implements a bounded prototype. Original #16 approval is preserved in Git history; its conversation-bubble/focus language is superseded by this revision.
