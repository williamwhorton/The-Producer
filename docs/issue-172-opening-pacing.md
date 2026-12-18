# #172 — Rowan House opening and escalation

The authored scenario starts unhaunted. No genuine knock or victory reproduced without active orders in the sampled openings, even with all equipment installed. Prepared floorboards **did** produce an early creak under ordinary footsteps. Five legal orders queued together reproduced both a genuine knock within seconds and a victory well under a minute. The original playtest knock remains unattributed: #57/#172 record no seed, setup, orders, microphone focus or capture with which to match it.

## Scope and method

The investigation used baseline `341b9d041a0b402ac06a7a33f675ce22b0c610b3` and Godot `4.7.2.stable.official.ed1daf0bf`. The approved premise is [#24](https://github.com/williamwhorton/The-Producer/issues/24); the native prerequisites [#43](https://github.com/williamwhorton/The-Producer/issues/43) and [#49](https://github.com/williamwhorton/The-Producer/issues/49) were completed via merged PRs #124 and #169. The probe uses the [actual Rowan House JSON](../game/scenarios/house_preview.json) and mirrors [normal startup](../game/main.gd): Mara starts in the Parlor at `(-3, 0, 2)`, Daniel in the Study at `(1, 0, 1)`, with authored motives, trust, exits and reading sites. Normal preparation is empty; installed thermostats start comfortable. Private fear, stress and belief start at zero, room energy is empty, and there is no entity or anchoring. There are no injected perceptions, substituted cast, extra RNG draws or altered parameters.

[`opening_pacing_trace.gd`](../game/tests/opening_pacing_trace.gd) pairs six deliberately chosen seeds (including the #49 reproduction seed 21) with four setups. Each runs uninterrupted from tick 1 through 240, including observer-only aftermath when applicable. Orders were queued at tick 0 and resolved on tick 1. The Study microphone is selected for comparable evidence; an ordinary launch starts with its mic off. Mic selection affects capture only.

| Setup | Inputs | Result through tick 240 (120 s of simulation / nominal Normal wall time) |
| --- | --- | --- |
| Untouched | No equipment or orders | 6/6 remained active. First book pickups at ticks 6–14; no Study sounds, stress, fear, energy, emergence rolls, knocks or anchoring. |
| Installed idle | Both rooms' floorboards, thermostats and bulbs; Parlor ringer; no orders | 6/6 remained active. First Study creaks at ticks 12–57; peak fear 1, stress and energy 0. No emergence rolls, knocks or anchoring. |
| Ring only | Prepared Parlor ringer, one ring | 6/6 remained active. Peak fear and energy 2, stress 0; energy fell to zero at tick 3. No emergence, knocks or anchoring. On seed 21 the Study mic missed the ring but captured Mara's later report at tick 17. |
| Five orders | Same equipment as installed idle; Parlor hot, Study hot, Parlor ring, Parlor pop, Study pop | 6/6 emerged and knocked; 3/6 reached permanent residency and victory. Peak participant stress and fear 3 on all six. |

### Five-order timeline (ticks)

| Seed | Emergence | First world knock | First Study-mic knock | Victory | Nominal Normal time to victory |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0 | 2 | 3 | — | — | — |
| 1 | 4 | 5 | — | 31 | 15.5 s |
| 21 | 10 | 11 | 11 | 37 | 18.5 s |
| 22 | 7 | 12 | 12 | 103 | 51.5 s |
| 42 | 1 | 2 | — | — | — |
| 20261217 | 3 | 4 | — | — | — |

A dash means the event was absent through tick 240 at that boundary. The Study mic missed all four Parlor-origin runs even though the entities knocked. At Normal, one tick is 0.5 s; Fast and Very Fast advance the same ticks at 2× and 4×. The headless replay jumps half a simulation second per call and took about 150–212 ms of actual computation per case in the recorded matrix, not two minutes of wall time.

## Diagnosis

- **Before any live order:** An untouched room has no authored naturally creaking board, knock generator, enabled ringer or automatic bulb pop. An installed creaky patch is a producer preparation but sounds autonomously when walked over. Seed 21 produced the Study `Creak` at tick 27 (13.5 s nominal), with two witnesses and no energy or ghost. The two cues even coexist later in the five-order route. A prepared creak is a reproducible candidate for a knock-like opening sound, not an identification of the reported sound. In normal playback the existing `Knock` event comes from an already emerged entity; the world emits `floorboard_creak`, `telephone_ring` or `bulb_pop` for the distinct practical effects.
- **Where the rapid escalation comes from:** On seed 21 at tick 1, the ring and pops startle witnesses and occupied hot rooms contribute stress. Parlor energy is 5, Study 3, the house total 8, and the roll is 61 against a chance of 13. The check combines house energy and the strongest local score, with belief as a bonus. On tick 10 energy is 42 house-wide (23 in the Study), and a roll of 16 beats the provisional cap of 35 with zero local believers. Creation is silent; the entity then knocks at tick 11 with one eligible witness. Separately from emergence, positive local energy plus local stress raises anchoring by one per tick on this route; a lull drops it from 7 to 5 at tick 18. It reaches the provisional threshold of 24 at tick 37. The initial knock neither proves permanence nor grants victory. Seed 42's same first tick uses the same chance but rolls 6, yielding a next-tick knock; seed 0 ends with 535 house energy and zero anchoring. Tuning, per-tick rolls, concurrent loads and local occupancy explain the measured variation without evidence of a dirty starting state, phantom order or premature victory check.
- **Why the ordinary baseline is quiet:** The runtime feeds energy from witnessed acute startles and current stress; ordinary travel, reading, rest and proximity do not supply either here. Chronic pressure can be supplied by a controlled fixture but live stress here comes from thermal exposure. Passive creaks briefly raise fear without recording an acute input. RNG cannot roll at zero energy, regardless of seed. There is no intervention gate in emergence, but the currently reachable ordinary interpersonal loop does not generate the distress required for unassisted emergence. These runs do not estimate the eventual rarity of autonomous emergence.
- **Fixture caveat:** The [#43 trace test](../game/tests/causal_trace.gd) uses injected perceptions and a prepared phone. The [live cue regression](../game/tests/live_interventions.gd) prints “unexplained knock without producer orders,” but its knock case uses the original activities fixture, overrides the seed and confirms **Set hot** before advancing. The assertion establishes that the later knock has no contemporaneous producer order; it is not a pristine-scenario reproduction. The authored [#49/#51 outcome fixture](../game/tests/skirmish_outcome.gd) tests the real five-order route and an untouched seed-21 contrast.

## Reproduction and verification

From the repo root with the pinned Godot on `PATH`:

```sh
godot --headless --path game --editor --import --quit
godot --headless --path game --no-header --script res://tests/opening_pacing_trace.gd
godot --headless --path game --no-header --script res://tests/opening_pacing_trace.gd -- --trace 21 installed_idle
godot --headless --path game --no-header --script res://tests/opening_pacing_trace.gd -- --trace 21 five_orders
bash game/tests/headless.sh
```

The matrix prints one JSON object per seed and case; `--trace` adds the ordered #43 records, then supplemental per-tick psychic snapshots and projected Study sound evidence (correlate by tick). Two matrix runs matched all 24 summaries apart from measured computation time; the detailed seed-21 probes matched their matrix summaries. Private output is available only from the headless editor entry point; the existing player-pack test checks that `tests/` is excluded and the exported entry point does not emit diagnostics. The full suite passed, including the pack checks. Godot logged intermittent ObjectDB leak warnings at exit in the unchanged skirmish-outcome, room-surveillance and effect-feedback regressions.

On the graphical host, the ordinary configured scene launched (`godot --path game --quit-after 120`). The existing rendered fixture passed on the actual main scene and its screenshots showed the seed-21 briefing, paused queue, outcome and clean abandonment:

```sh
godot --path game --single-window --script res://tests/skirmish_outcome.gd -- --scenario-seed=21 --screenshots
godot --path game --single-window --script res://tests/opening_pacing_window.gd -- --screenshots
godot --path game --single-window --script res://tests/opening_pacing_window.gd -- --scenario-seed=21 --screenshots
```

The last two commands use [the rendered clock probe](../game/tests/opening_pacing_window.gd). It drives the main scene's room and HUD handlers directly and selects only options offered by the contextual menu. The original probe could miss the ring dropdown and report timing anyway; that run did not establish the five-order result. The corrected probe verifies the seed, tick-zero start, Normal speed, Study microphone, floorboard preparation and exact pending-order sequence before starting the clock or saving screenshots. Timing covers the live segment, excluding briefing and paused ordering. These commands verify rendered pacing; the PR's manual walkthrough covers pointer interaction.

- Fresh seed **737438560**, no equipment or orders: tick 120 in **59.969 wall seconds**, active, no `Knock` caption. Inspected `game/.godot/issue-172-real-untouched.png`: bright Parlor and Study, both named participants, Study mic and live controls. Headless replay of this seed through tick 240 also had zero stress/energy, no emergence and an active outcome.
- Seed **21**, five verified orders: two runs both showed the first `Knock` caption at tick 11 (**5.458** and **5.450 wall seconds**) and victory at tick 37 (**18.475** and **18.461 wall seconds**). Inspected `game/.godot/issue-172-first-knock.png` and `game/.godot/issue-172-real-victory.png`: the first frame shows dimmed rooms, separate `Creak` and `Knock` captions and no ghost marker or origin label; the second shows `VICTORY / HAUNTING ESTABLISHED`, `View results` and no available order controls.
- Fault checks using temporary probe overrides omitted the ring order, changed the active mic to Parlor, or advanced to tick 1 before measurement. Each exited 1 with a setup error, printed no timings and left the screenshot files untouched.

Audio playback was not listened to; projected sound records and visible captions are the basis of the reported cues.

## Proposed follow-ups for Creative Director approval

1. **Ordinary baseline (#174/#175, with #177 and #179):** Establish recognizable ordinary routines and test a small grounded interpersonal-distress path. Preserve the possibility of rare unaided emergence without a player-action gate or a numeric rarity target. Keep natural features separate from installations; prototype one mundane cue with a credible physical trigger in #177 before adding production behavior.
2. **Escalation (#173/#176, then #57):** Once calendar and strategic time are defined, compare observed time and situations to first distress, emergence, observable knock and residency. Evaluate the repeated-roll cadence separately from sustained stress and anchoring rates, using paired no-order, low-order and concentrated-order runs. Preserve immediate victory on actual residency; do not add a hard minimum time to manifestation or victory.
3. **Causal legibility (#41/#44):** Preserve grounded focus and cause-equivalent cues. Playtest whether players can see enough routine, their own devices' physical consequences and actual participant behavior before autonomous effects arrive. Record seed, preparations, orders and ticks, mic focus, and whether the report came from a caption or listening so another reported opening cue can be matched to development traces. Keep exact scores and hidden origin labels out of the player view.

This spike changes only development investigation tools and evidence. The original cue needs a reproducible playtest record for attribution; pacing or mechanics changes require separate approval.
