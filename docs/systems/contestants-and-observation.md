# Contestants, Knowledge and Observation

**Approved architectural boundary:** [ADR-0004 — Private state and producer observations](../decisions/ADR-0004-producer-observation-boundary.md) (Issue #3; Creative Director approval, 2026-11-23 ET). **Approved house observation baseline:** [ADR-0005 — Hidden cameras, room-focused audio and one house telephone](../decisions/ADR-0005-house-surveillance-and-communications.md) (Issue #16). [#26](../issue-26-observation-workflow.md) refines the baseline: no automated interpretation, attended-only conversation records, no other surveillance history. Remote call monitoring and exact acoustic thresholds remain open.

## Goals [CONFIRMED]
Contestants act independently and can infer, investigate, collaborate, conceal information, flee, resist and confront supernatural threats. The producer cannot read their minds.

## Brief researched dossiers and optional personal vulnerabilities [CONFIRMED]

The producer has **already selected and researched the contestants**. Every contestant has a compact, producer-facing **baseball-card-style dossier** containing a **photo, age, sex, occupation and an extremely brief background**. It mentions a **known exploitable phobia, emotionally significant event or personal association when applicable**. **Some contestants have no known exploitable vulnerability**; their dossiers remain valid. Identifying names are a practical UI detail; no large set of numerical psychology meters is required.

**Authorized source:** the dossier records **producer-gathered pre-contest biographical research**. Those known facts can be exposed to the player without revealing the contestant's **private current fear/stress, intentions, plans, beliefs or internal memory state** from `PrivateContestantState`. ADR-0004's allowlisted, source-mediated observation boundary continues to govern the ongoing house. Completeness/accuracy of dossiers beyond the brief furnished background remains OPEN.

**Intervention eligibility:** personalized overnight options arise from **known dossier hooks where present** (e.g., a doll for someone afraid of dolls; a deceased relative's photograph for someone affected by that loss). **Do not fabricate a hook for every contestant** or require a special nightly action for those without one. Any chosen change must remain quick and nonstructural, using one of the fixed nightly slots and staged unseen, only while paused during curfew (#17). Reactions remain autonomous. Every offered personalized option must have genuine personal significance; discovery, psychological impact and behavior are not guaranteed (A-11).

**Future-only option [PROPOSED]:** let the player select/recruit contestants and perform background research. For the initial game, the casting and research have already taken place offscreen.

## Chronic exposure and resistance to acute events [CONFIRMED qualitative model; numerical implementation OPEN]

**Chronic disturbances reduce a contestant's resistance to later acute disturbances.** This gives the producer a strategic balance: establish persistent pressure, then time discrete shocks for moments when they will be more consequential. The effect is **individual and exposure-dependent** rather than a global housewide fear bonus. It does **not** force an emotional reaction or dictate an NPC's subsequent behavior.

**Approved qualitative model:** stress, fear, supernatural belief and staging suspicion are distinct private values. Applicable values have natural baselines, effective baselines and current values. Chronic effects establish effective baselines; acute effects spike values and may leave residual stress. Recovery tends toward the effective baseline; relief lowers chronic pressure. Cue-specific familiarity, predictability and understanding moderate repeated effects separately, without eliminating persistent physical discomfort. Personality and context moderate responses through soft behavioral thresholds. Personal significance modifies existing mechanics without guaranteeing outcomes. Numerical representation, bounds, rates and formulas remain OPEN. The first prototype should compare acute encounters with and without prior chronic load while preserving autonomous reactions. See S-07/S-08 and the [Issue #16 action mechanics proposal](../issue-16-initial-action-mechanics-proposal.md).

## Private model [CONFIRMED qualitative core; additional fields PROPOSED]
Identity/traits; motives for staying; perceived safety; fear/stress; beliefs about haunting vs production wrongdoing; trust by person; memory of witnessed events; goals/plans; evidence held; knowledge of defensive methods. Do not collapse these into a single omniscient suspicion score.

## Candidate behavior cycle [PROPOSED]
Perceive local events -> update memories/beliefs -> evaluate needs/goals/relationships -> choose action -> emit observable events. Actions include socializing, seeking reassurance, investigating, confronting, cooperating, avoiding, quitting and ritual preparation.

## Observation boundary [REQUIRED design invariant]
`PrivateContestantState` must never be directly serialized to normal player-facing views. Approved [ADR-0004](../decisions/ADR-0004-producer-observation-boundary.md) rejects per-UI direct filtering of world truth in favor of a single **source-mediated observation projector**. The projector creates detached, allowlisted evidence from legitimate sources. **House-wide room cameras and in-house audible/conversation/telephone interactions are now approved sources** (#16/ADR-0005); external testimony and any additional surveillance sources require separate approval. Coverage *outside the rooms* and details of telephone monitoring remain OPEN. No automated psychological estimates in the initial design; the player interprets evidence. Hidden private conversations cannot be reported verbatim without an eligible source.

## In-house monitoring [CONFIRMED — #26]

All house rooms are visible via cameras; the producer listens through one deliberately selected room's microphones. Focus stays anchored to that room; pan/zoom/floor navigation and contestant movement do not change it. Actual sound reach and intelligibility determine what is captured: local ordinary sounds, loud adjacent sounds and very loud house-wide sounds; whispering may be indistinct. No conversation indicators merely because speech occurs. Physical performance conveys behavior; accessible audio captions represent only captured evidence. One shared phone and no cell phones; remote-side coverage remains open. Only attended intelligible dialogue is retained in chronological conversation records with grounded attribution/time and gaps. No other automatic surveillance history, replay, auto-pause, significance alerts or automated psychological assessments. See [#26](../issue-26-observation-workflow.md). Private thoughts remain development-only; floating behavior labels are temporary prototype placeholders.

## Off-site event vignette implications [PROPOSED]

An external event in a town can exist in the simulation without being automatically shown to the producer. A still-image/text narrative popup is an **UI presentation of source-grounded evidence**, not an omniscient feed from world state. For example, an unmonitored conversation with a shopkeeper is not immediately revealed; a later report from an actual witness or authorized plant could yield a vignette that distinguishes what the witness **claims** from what occurred privately. Presentation and possible player choices remain pending #26, subject to #17's no automatic event-based pausing and player-driven awareness, and the precise sources are pending #16.

## Illustrative example
A contestant avoids a hallway. The producer sees the avoidance, but does not know whether it stems from fear, suspicion, interpersonal conflict or coincidence. Further observations can strengthen or weaken hypotheses.

## Test scenarios
- In a **synthetic unmonitored fixture or off-site conversation**, two contestants share evidence privately; without an authorized source the producer receives no report. Under the approved all-room house surveillance, speech inside a room is observable only to the extent captured and intelligible through the deliberately focused microphones; no private belief/intent or missed words are exposed. Source access must still fail closed outside covered spaces.
- A contestant investigates an apparition and revises their theory without automatically informing other contestants.
- Fearful contestant may remain due to a strong personal motive; low-fear contestant may quit for another reason.
- Contestants form a defensive alliance and attempt a banishment without producer scripting.
- Debug-only trace explains decisions without leaking to release UI.

## Open decisions
Granularity of motives and relationships; sensors and camera coverage; exact acoustic thresholds; player-directed interviews; procedural vs authored dialogue; quitting thresholds; availability of occult knowledge.