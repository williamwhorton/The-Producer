# Offline generation brief

Use a local text model as an optional brainstorming partner. The project carries no model weights, network dependency or paid API requirement. Use public property facts or hypothetical features and these design-only examples. Keep cast files, dossiers, private traits and unpublished family details out of the input.

## Reusable prompt

Copy the [v1 template](candidate-template.json) into the first placeholder. In the second, give a short property brief with confirmed features, period, context and any missing/unknown fixtures. For the third, give accepted IDs with one-line summaries and the coverage gaps for this batch.

```text
Brainstorm 4–6 original intervention candidates for The Producer, a horror
strategy game with autonomous participants. Output only JSONL: one version 1
record per line, exact keys from the template, no surrounding Markdown.

Template:
[PASTE TEMPLATE]

Known property or hypothetical physical contexts:
[PASTE PUBLIC FEATURES, PERIOD, PREMISE, AND EXCLUSIONS]

Previously retained concepts and gaps to explore:
[PASTE IDS, SHORT SUMMARIES, AND BATCH FOCUS]

Start from ordinary sensory phenomena (sound, sight, perceived temperature)
and unsettling but original mundane objects. Include both where possible.
Describe the cue, where it seems to originate, and the distinct abstract
fictional staged cause. A person, the property, a preparation, or a ghost
might produce the same cue; the cue alone should not prove its cause.

Suggest physical eligibility, placement and activation. Renamed versions of
the same idea do not count as variety: vary target suitability,
when the player can act, how the result is observed, or the lifecycle.
Structural or complex installations are initial-only; nightly operations
are minor, brief, physically feasible and use already acquired capabilities.
Remote triggering operates existing installations. Use null for an ineligible
phase. Name asset/system gaps and open questions without assigning point or
action costs, balance numbers, reactions or implementation commitments.

Use only abstract fictional effects. No harmful mechanisms or steps for
building, tampering, bypassing access, or applying effects to people. Avoid
distinctive copyrighted content and assets, imitation of named works, or
invented source claims. Use "Original model suggestion; human review pending"
as provenance. Do not browse or request a service. Do not invent property
facts to make an effect fit. Mark unknowns.

Use no participant names, dossiers, hidden traits, fears, vulnerabilities,
target labels, predicted behavior, or guaranteed response. Use unique
lowercase kebab-case IDs and always status "candidate". Use "sound", "sight",
"temperature" or "mixed" for sense; "fixture", "portable" or "site" for
placement; "remote", "world-contact" or "discovery" for activation;
"one-shot", "limited", "repeatable", "adjustable" or "reusable" for lifecycle.
Use "low", "medium", "high", "unrated" or "not-applicable" for the relative
resource fields.
```

## Small human-supervised batches

1. **Choose one gap.** For example, start with quiet ordinary sounds and compare a timber house to one with finished floors. In another pass compare portable discoveries to fixture-dependent effects. Use four to six proposals at a time; stop when a useful contrast is represented.
2. **Validate and deduplicate.** Run the [batch shape check](README.md#offline-validation) on the draft separately. Compare normalized cue, apparent origin, eligible target, activation and lifecycle with the existing worksheet. Merge renamed variants that would use the same placement, observation and decision rules; retain the best description under its original ID. Keep a shared cue across records only when the physical eligibility, control or lifecycle creates a different decision. Never recycle a retired ID for a different concept.
3. **Critique before retaining.** For each survivor, ask where it fails eligibility, whether an ordinary event could leave the same evidence, which phase and state transition it needs, and what happens when nobody notices. Optionally run a separate local critique pass with the same public brief: ask it to return IDs with duplicate groups, unsupported property facts, missing assets/capabilities, privacy or autonomy problems, and a suggested revision or rejection with a reason. Treat the critique as advice.
4. **Record provenance and decide.** Record authorship/model involvement and the actual brief or source locally; verify any reference before citing it. The Creative Director applies the [review checklist](README.md#creative-director-review) and keeps, revises, or rejects each proposal. Only a verified approval may change status, and only supported implementation evidence warrants `implemented`.
