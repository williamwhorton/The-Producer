# Offline intervention concept catalogue — #280

[Issue #280](https://github.com/williamwhorton/The-Producer/issues/280) and the [#175 decision](https://github.com/williamwhorton/The-Producer/issues/175) authorize an offline, human-curated design worksheet. It contains five descriptions of existing Rowan effects and nine new proposals. These files sit outside `game/` and have no route into runtime. Final effects, costs, counts and schema integration require separate decisions.

- [Version 1 record template](candidate-template.json) and [14 authored records](examples.jsonl)
- [Reusable local-model prompt and curation workflow](generation-brief.md)
- [Offline validator and tests](test_catalogue.py)

## How to read a record

| Fields | Meaning |
| --- | --- |
| `schema_version`, `id`, `name`, `description` | One version and a stable editorial ID independent of the display name and of any engine ID. Describe the intended world effect. |
| `phenomenon`, `apparent_origin`, `staged_cause` | Reusable sensory cue, where it seems to originate, and the player's abstract fictional means. Cause is editorial information; it does not label observed events. |
| `eligibility`, `placement`, `activation` | State the physical requirements and public context. `fixture` binds to a compatible fitting, `portable` needs a supported spot, `site` denotes another compatible world location. Activation is a remote order, a world contact such as a crossing, or discovery of a persistent change. |
| `initial`, `nightly` | Permitted operations by phase; `null` means ineligible. Initial acquisition can put a capability in kit without installing it. Live operation is separate. |
| `lifecycle` | One-shot spends on execution or activation as specified; limited has finite uses; repeatable can run again; adjustable changes a setting; reusable permits recovery/relocation when supported. Explain the resulting world state and reset rules in `notes`. |
| `relative_resources` | Qualitative planning tags only: relative setup effort, availability/rarity, and kit bulk. These do not set points, quantities, nightly action costs, weights, or capacity. `not-applicable` is distinct from unknown (`unrated`). |
| `assets`, `capabilities`, `provenance`, `uncertainties`, `status` | Record evidence or gaps as prose. `candidate` is a proposal; `approved` requires an explicit scoped decision and source; `implemented` documents behavior already supported. Neither status promotes the worksheet into runtime. |

Example of separating cause from evidence: a cabinet front can seem to emit two dry knocks because of ordinary contact, the proposed `cabinet-double-tap` preparation, or a ghost. These are possible causes of the same observable cue, not three icons or three automatically identifiable event types. A ghost is autonomous and a normal property starts unhaunted. Where sources are equivalent, preserve cause-equivalent presentation and use only authorized camera and listening evidence ([#41](https://github.com/williamwhorton/The-Producer/issues/41), [#44](https://github.com/williamwhorton/The-Producer/issues/44), [#26](../issue-26-observation-workflow.md)).

## Current support and systems gaps

The [Rowan fixture audit](../../game/simulation/rowan-house-plan.md#intervention-eligibility-253) and [#257 controls](../issue-257/README.md) establish the baseline. Entries marked **Proposed** below describe questions or dependencies for future work; the table is not a feature schedule. Apparent evidence may be missed, investigated or interpreted differently, consistent with [#174](https://github.com/williamwhorton/The-Producer/issues/174) and [ADR-0007](../decisions/ADR-0007-contestant-cognition-and-behavior.md).

| Concepts | Capability and control vocabulary | Presentation and assets | Lifecycle, pacing and behavior to verify |
| --- | --- | --- | --- |
| **Supported:** `timber-creak` | Initial drag to matching board or tread; crossing triggers it without a live button. | Grounded creak and local mic; preserved separate natural Study creaks. | Repeatable on contact. A stair crossing, not idle standing at a landing, supplies the trigger. Compare recurrence on busy vs quiet routes. |
| **Supported:** `zone-temperature` | Initial drag to wall control; room-qualified setting control. | Existing wall control and localized temperature effect. | Adjustable in live play; compare meaningful dwell in the zone against brief crossings. No exact participant readings. |
| **Supported:** `disconnected-phone-ring` | Initial drag to Parlor phone; room-qualified live order. | Existing phone, ring audio, and lawful investigation approach. | Repeatable; verify a player can time the ring while attending elsewhere. No call or transcript implied. |
| **Supported:** `bulb-pop` | Initial drag to eligible light; discrete live order and spent state. | Existing fixture flash, dimming and pop. | One prepared use; ordinary replacement restores light without rearming. Future prepared reset needs another acquired unit and an eligible operation. |
| **Supported:** `porcelain-doll` | Nightly drag with supported surface preview, cancellation and confirmation. | Existing portable prop. | Persists after one committed placement in the authored hook fixture. Current one-change nightly allowance, no generalized relocation. Later discovery depends on what participants encounter. |
| **Proposed:** `cabinet-double-tap`, `pipe-tick`, `clock-odd-chime` | Fixture-specific remote sound sockets; existing order button is a starting point. Clock baseline timing is additional work. | Knock/chime/tick assets and source-compatible fixture representation; verify room-local and partial hearing. | Repeatable; compare cadence and opportunity windows, including dismissal, ordinary explanations and missed cues. |
| **Proposed:** `frosted-pane-shadow` | Compatible pane target and transient remote activation. | Glazing, contrast and animated shadow readable from a plausible view. | Repeatable; verify it can pass unnoticed and does not become a UI alert or a scripted encounter. |
| **Proposed:** `blank-portrait-frame`, `ceramic-key-bowl`, `shelf-cloth-figure` | Surface or receptacle targeting, support previews, recover/relocate operations. | New original props; check dollhouse readability, approach and sightlines. | Reusable; verify a move leaves no duplicate. Test whether discovery still works when ordinary room use shifts. |
| **Proposed:** `misfiled-paper-label` | Surface drag and readable, source-grounded inspection. | Original loose label and legible text at the intended scale. | One-shot placement can leave persistent evidence; test that ordinary observation can reveal it without omniscient text or a prescribed reaction. |
| **Proposed:** `vent-paper-rustle` | Compatible grille target, remote order and finite-use availability display. | Dry rustle and visible grille; local/adjacent mic checks. | Limited uses; test whether the exhausted state adds a meaningful decision alongside repeatable controls. No automatic refill. |

[#257](https://github.com/williamwhorton/The-Producer/issues/257) supersedes #253's fixture-click UI with common drag-and-drop onto physically valid targets. Its live controls address installed equipment independently of camera and microphone focus. The worksheet uses that grammar; it does not propose new live controls for passive props.

[#175](https://github.com/williamwhorton/The-Producer/issues/175) separates finite initial points for installed and retained capabilities, abstract kit capacity, and a renewable nightly action allowance (three provisional actions, operation effort 1/2/3). No carryover, outside acquisition, partial installation across nights, or arbitrary room cap. Validate fit and availability before expenditure. Natural features are free; remote operation uses no nightly actions. [#278](https://github.com/williamwhorton/The-Producer/issues/278) owns the isolated ledger and its fixture values; the worksheet does not supply them. Doll recovery, fresh prepared bulb resets and action costs are follow-on semantics, distinct from the current one-change checkpoint. The existing authored doll hook documents current support; future candidate availability is independent of it.

## Property-aware paper selection

Try these shortlists by hand. Read only property features, known scenario context, and phase; check the target and clearance; put unavailable records aside with a reason. A shortlist indicates plausible opportunities, not an allocation or approval.

| Public brief | Example shortlist | Exclude or defer |
| --- | --- | --- |
| **Rowan House:** existing two-floor furnished property, timber tread, one Parlor phone, Bedroom lamp, Upper Landing thermostat and Study desk. | Initial: `timber-creak` at the authored tread; `disconnected-phone-ring` in Parlor; `bulb-pop` at the Bedroom lamp; `zone-temperature` at the Landing control. Nightly: the worksheet can demonstrate physical suitability of `porcelain-doll` at a clear Study desk; actual baseline availability still follows the authored scenario. Paper-only: `cabinet-double-tap` at the Dining sideboard. | No doll on the flight or stair access; no creak preparation on wet flooring; no second phone assumed. Defer `vent-paper-rustle` without a verified eligible grille. |
| **Hypothetical modern flat:** slab floor, ducted air with visible return grille, no landline, simple hall shelf. | Initial paper choice: `vent-paper-rustle` at the grille. Nightly paper choice: `shelf-cloth-figure` if the shelf is clear, stable and visible from the approach. | No timber or phone fitting. No existing `zone-temperature` target unless a compatible control and zone are confirmed. |
| **Hypothetical masonry cottage:** flagstone floors, freestanding cabinet, working mantel clock, no ducts or glazed interior doors. | Initial paper choices: `cabinet-double-tap` at the cabinet and `clock-odd-chime` at the clock if its normal timing is legible. Nightly paper choice: `blank-portrait-frame` on a suitable clear desk, if present. | No tread example without compatible timber and grounded traversal; exclude grille and pane proposals. |

With the same public inputs, swapping the cast or changing an undisclosed fear leaves these shortlists unchanged. The player can use legitimately observed evidence to choose how and when to use available capabilities; the system does not offer target labels or guaranteed reactions. [#195](https://github.com/williamwhorton/The-Producer/issues/195) owns broader compatible, reproducible scenario assembly using curated material and authored layouts. These examples do not establish a generator, fixtures, new layouts or balance values.

For UI pressure tests, mock up paper cards with long names, similar cues, repeated room names on different floors, compatible and invalid targets, and available, queued, adjustable and spent states. Compare many small room groups with a few dense ones at the minimum desktop width. Check that the user can identify the right fixture, see why a drop is invalid, reach and cancel an offscreen order without losing observation focus, and distinguish acquisition, placement and activation. Treat the [#257 synthetic control counts](../issue-257/README.md#evidence) as an existing comparison point. No playable data or layout is needed.

## Offline validation

From the repository root with Python 3.10+:

```sh
python3 -m unittest discover -s docs/issue-280 -p test_catalogue.py -v
```

Expect four passing tests: the template, the 14-record sample, duplicate ID rejection, and malformed-record rejection. This checks structure and shared ID uniqueness within the sample; human review checks plausibility, truth of provenance and cross-batch semantic duplication.

To check a separate draft, change to `docs/issue-280` and pass the path to the same validator. A failure identifies the file and line; success prints the record count:

```sh
cd docs/issue-280
python3 -c 'import sys; from pathlib import Path; from test_catalogue import validate_batch; print(len(validate_batch(Path(sys.argv[1]))))' /path/to/draft.jsonl
```

## Creative Director review

1. **Does it add a decision?** Compare related cues, physical targets, activation, phase, lifecycle and observational opportunities. Merge cosmetic duplicates.
2. **Can it fit and be observed here?** Name a compatible and incompatible public context. Check support, clearance and plausible access; leave uncertain fittings out. Keep apparent origin separate from actual cause and keep camera/mic evidence within their limits.
3. **Do the phase and resources make sense?** Say which operations install, trigger, spend, reset or recover a unit. Check a minor operation fits a single nightly window and uses existing stock. Keep tags provisional.
4. **Does it preserve autonomy and privacy?** Availability must be independent of undisclosed traits. Reject target labels, evidence sourced from private state, guaranteed reactions and forced encounter scripts.
5. **Is the material original, abstract, and honest about the work?** Reject recognizable borrowed material, invented citations, detailed harmful techniques and unjustified claims of existing support. Confirm the assets, control gaps and unanswered questions.
6. **Record keep, revise or reject.** Keeping a candidate is a design-library decision. Record the exact approved scope and source before marking it approved, and require a separate authorized implementation and acceptance before documenting it as implemented.
