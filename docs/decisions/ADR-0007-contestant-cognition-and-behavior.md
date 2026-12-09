# ADR-0007 — Separate contestant cognition from behavior

**Status:** Accepted architectural/design principle — Creative Director approval, 2026-12-07 ET. Repository integration pending human merge.

## Context

Contestant autonomy is central to gameplay. The #121 playtest revealed repetitive movement arising from placeholder activity destinations. #133 is the first incremental application of this decision. We are not simulating movement; we are simulating people whose decisions result in movement. The principle applies equally to social interaction and communication.

## Decision

Maintain distinct responsibilities within the simulation domain:

- **Cognition:** private perceptions, memories, beliefs, relationships, emotions, needs, motives, appraisal, intentions and action selection. Individual cognitive state determines the significance of evidence and what to attempt next.
- **Behavior/action execution:** reusable physical and communicative capabilities such as navigation, interacting with objects, sustained activities, speaking and listening. Resolve feasibility, timing, progress, interruption, completion and world consequences without embedding contestant-specific psychological interpretations in the action mechanism.
- **World and perception:** actual action outcomes and environmental events provide evidence through the appropriate simulated senses and communication channels. Each recipient appraises their own evidence; reported claims are attributed, not omniscient facts. The cognitive model drives actions and receives feedback, not direct access to unavailable information.

The conceptual loop is cognition → intention → action execution → world outcome → perception → individualized appraisal → subsequent cognition. Preserve deterministic scheduling, seeded variability and existing observation boundaries (ADR-0004/0005). Independent contestants may maintain activities over multiple ticks and choose when to reconsider; a shared clock does not require synchronized decision-making or movement. The player observes permitted behavior and evidence, never private cognition.

## Examples

- Relaxing on a couch and retrieving a book before reading use reusable navigation and object/activity capabilities. The reason to choose, continue or interrupt these activities belongs to cognition.
- A contestant communicates a report of an unexplained sound. Communication delivers the content and source to eligible listeners. Trust, prior experience, fear, curiosity and other cognitive factors can produce different interpretations or responses. The communication mechanism must not prescribe fear, belief or investigation.
- A floorboard emits a sound when crossed; the cue does not itself dictate a contestant's emotional or behavioral response.

## Consequences and implementation constraints

Develop cognitive complexity, behavioral capabilities and environmental stimuli incrementally. Reuse existing runtime, world events, perception and appraisal; keep interactions extensible without bespoke stimulus-to-reaction scripts or arbitrary randomness standing in for decisions. Test action execution separately from cognitive choice/appraisal where practical, then test their integration, interruptions, reproducibility and observation privacy.

This is a responsibility boundary, not a mandate for separate processes, services, a particular AI algorithm, a general-purpose planner, an LLM, or a broad refactor. Exact interfaces, numerical timing, personality/needs models, dialogue content and relationship mechanics remain subject to bounded future design decisions. Existing implementations may be migrated incrementally as touched. #133 establishes the first purposeful ordinary activity slice, not the complete cognitive architecture.

Future design, implementation and review must respect this principle and escalate genuine departures for Creative Director approval.
