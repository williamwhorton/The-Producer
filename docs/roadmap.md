# Development Roadmap and Vertical Slice

> **MVP-to-release tracking:** [MVP delivery and dependency plan](mvp-delivery-plan.md) is the living work-item map, including Creative Director decisions, agent implementation, public-release readiness, and GitHub issue references. This roadmap describes development phases at a higher level; it is **not** the complete MVP backlog.
>
> **Distinction:** The Phase 3 vertical slice is a proof of the player loop. The MVP additionally requires the approved minimum player experience, content, onboarding, save/resume, reliability, accessibility, offline distribution and release acceptance. See Issue #20 for the **unresolved** exact product scope.


## Completed proof-of-concept phase — approved prototype-first strategy

#49 established a playable single-scenario prototype using authored data. The first playtest has occurred; the project is now moving toward a recognizable playable MVP, with exact scope and release acceptance still subject to approval. The sequence below records the historical prototype strategy.

1. Simulation foundation: #27–30.
2. Living house: #31–34.
3. Producer gameplay: #35, #39–42, #44 (basic feedback).
4. Supernatural gameplay: #36–38.
5. Complete prototype: #45, #49, #51 (single-skirmish outcome and optional aftermath). Multi-location lifecycle (#47) is deferred.

Integrate #19 tests and #43 causal debugging as development proceeds. Use coherent readable placeholder visuals early: furnished rooms, distinguishable contestants, recognizable objects and simple movement and sound cues. No final art requirement. Keep presentation replaceable.

During the prototype, #20, #21, #22, #25 and release/content/campaign expansion were deferred until evidence existed; #24 selected authored data-driven prototype content; #26 only needs functional observation and controls before their implementation. #46 is superseded by #7; no operational viability gate. Persistence only as needed for the prototype. Use existing issues and narrow their acceptance criteria before assignment. No speculative systems.

## Next iteration — strategic depth after scenario-complete prototype (2026-12-17)
#49 is accepted. First playtest (#57) identified premature apparent supernatural activity, reflex-heavy pacing, purposeless movement, limited participant legibility and restricted room relevance. Prioritize evidence and strategic gameplay over release scope expansion.

- #172 investigate unaided emergence; #176 diagnose participant activity pacing; #179 audit cognition/social dialogue; #178 implement strategic clock and visible day/night, then #180 nightly round checkpoint. #177 investigates natural property characteristics and cause-equivalent effects.
- Human design queue: #173 refine calibration, interval and overnight preparation mechanics; #174 select bounded cognitive/behavioral improvements; #175 refine physical eligibility and intervention budget/capacity. #183 purposeful daily routines and #184 limited nighttime preparation follow prerequisite evidence and decisions. #167 realistic layout and #168 larger cast follow foundational evidence; final expressive participant performance #182 later (#22); #160 atmosphere UI remains deferred until core progression works.
- #57 re-playtest strategic depth before #20 MVP scope and downstream delivery. Normal-speed play targets at least one active real-world hour; no forced wait. Do not dispatch unapproved mechanics; native dependencies and Ready determine actual selection.

## MVP content development — approved direction (2026-12-17)
Procedurally generated content is appropriate now that the proof of concept exists. Retain authored property layouts, fixtures and curated content ingredients; use constrained compatible generation for participants, property identities/histories and scenario premises. #195 governs strategy; #198, #202, #196–#197 and #199–#201 capture separate component design, research and authoring. #188 sets minimum release breadth, not an exact count yet. This work may be refined alongside strategic depth; no generator implementation or new mechanics are automatically authorized. Keep supernatural metaphysics minimal beyond the operational rules, with real-world folklore as inspiration.

## Phase 0 — Local agent reliability
- Verify LM Studio local API and exact model IDs/quantization/context settings on Bazzite (RTX 3080 Ti 12 GB VRAM, 64 GB RAM).
- Evaluate OpenCode + LM Studio with one agent first; measure tool reliability before introducing delegated roles.
- Benchmark Qwen and Gemma models on identical implementation, bug-fix, review and handoff tasks. Do not assume model-role rankings.
- Run agents sequentially initially to avoid VRAM contention. Confirm model switching/unloading behavior rather than assuming it.

## Phase 1 — Approve design boundaries
Review vision, unresolved questions, requirements and technical evaluation criteria. Record approvals in ADRs/issues. No engine choice yet.

## Phase 2 — Engine spikes
Implement small, throwaway proofs for headless simulation, isometric view, event observation, save/load and testing. Select engine based on measured results and human approval.

## Phase 3 — Functional prototype [APPROVED direction; exact counts provisional]
- One house with roughly 5–7 rooms; four differentiated contestants.
- Pausable time, a handful of staged scares, observation-based player interface.
- Fear, beliefs/suspicion, basic social information exchange and voluntary quitting.
- One autonomous supernatural entity that may act against producer goals.
- At least one contestant countermeasure (avoidance or attempted banishment).
- Binary persistent-haunting outcome report; persistence only as needed for prototype. No survival or operational-viability gate.
- Headless simulation and QA inspector.
These are sizing suggestions, not approved feature counts.

## Phase 4 — Expand systems
Distinct houses, cast variation, deeper autonomy, artifact generation/inheritance, pacing and narrative content.

## Phase 5 — Stabilization
Performance, accessibility, balance, regression testing, content polish, packaging and external playtesting.

## First candidate GitHub issues
1. Approve vision and design invariants.
2. Define observable vs private contestant data contract.
3. Establish local model benchmark harness.
4. Compare engine prototypes.
5. Implement seeded contestant decision test harness.
6. Implement one supernatural entity and one contestant response scenario.
7. Validate artifact-free season completion feasibility.
8. Prototype post-operation haunting persistence evaluation; no operational-viability subsystem or death quota.

## Evidence standard
Each milestone requires executable proof, recorded tests, reproducible instructions, known risks and a human approval decision where relevant.
