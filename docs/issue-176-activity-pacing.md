# #176 — Rowan House activity pacing

**Finding:** The “laps” reported in [#57] and [#173] reproduce without intervention. Participants take purposeful, legal trips, but ordinary activity selection repeatedly sends them to the same shelf and limited set of destinations for only **0.5–1.5 seconds of visible activity** at Normal. The short wall-time tick amplifies the problem; relabeling ticks as calendar time does not change the trips or their frequency. Heavy intervention adds reactive movement and cuts activities short.

## Scope and method

The baseline is `341b9d0`, including accepted [#133] / PR #135 (varied destinations), [#136] / PR #137 (ordered retrieval and reading), and [#49] / PR #169 (the playable, data-authored Rowan House approved in [#24]). #176 authorizes diagnostics and proposals. The fixture uses the ordinary scenario, cast, navigation, scheduler, preparation and live order APIs, and the camera/microphone projector. It does not set emotions, destinations or outcomes. [ADR-0007](decisions/ADR-0007-contestant-cognition-and-behavior.md) governs proposed changes.

```sh
godot --headless --path game --editor --import
godot --headless --path game --script res://tests/activity_pacing.gd
godot --headless --path game --script res://tests/activity_pacing.gd -- --print-trace
```

Each JSON summary starts a run. The optional output adds decisions, reading destinations, retrieval, endings, cue witnesses, and the authorized camera and focused-mic samples. The harness checks legal executed steps, shortest ordinary legs, accepted order counts, the #49 victory tick, and equal traces and observations with the same input ticks at 1×, 2× and 4×. It advances one tick per sample at each speed; it does not benchmark render cadence, input latency or CPU time. This entry point requires the headless development editor and is excluded from the player pack.

- **Quiet:** No preparation or orders, seeds 21/22/47, 120 ticks each. **Ring:** Same seeds and horizon, prepare only the Parlor phone and order one ring after tick 4 (resolves at tick 5 before movement). Both use a fixed Parlor mic. The single ring isolates a cue; later trajectories can diverge as choices consume the shared seeded draws in a different order.
- **Five orders:** Seed 21, prepare thermostat, bulb and floorboards in both rooms and the Parlor phone; queue both hot settings, the ring and both bulb pops at tick 0 in the #49 order. Stop at tick 37; compare with a quiet run cut off at the same tick. Study mic for the five orders. Passive floorboards and later autonomous knocking are part of this fixture, so the comparison cannot isolate any one effect.
- Movement counts actual cell changes, including doors and stairs. Leg lengths count planned movement ticks and include any last planned leg whose completion lies beyond the cutoff. Room stays count end-of-tick occupancy, including moving within a room; unfinished stays/bouts are reported separately. `parlor_order_ticks` counts camera-visible Parlor occupancy before the next eligible action tick, including tick 0 and excluding the terminal sample. `parlor_order_ticks_during_activity` is the subset with a `Reading` or `Resting` caption. These are exposure opportunities if a phone is prepared, not guaranteed behavior or recommended action timing.

## Measured results

Values per participant below are **move ticks / room crossings / visible Reading or Resting ticks**, including visible activity already sampled at cutoff.

| Seed | Input | Ticks | Mara | Daniel | Interrupted ordinary intentions |
| --- | --- | ---: | --- | --- | --- |
| 21 | Quiet | 120 | 78 / 10 / 20 | 72 / 8 / 23 | 0 |
| 21 | Ring | 120 | 73 / 9 / 21 | 81 / 9 / 19 | 0 |
| 22 | Quiet | 120 | 85 / 12 / 16 | 84 / 12 / 14 | 0 |
| 22 | Ring | 120 | 85 / 13 / 13 | 88 / 12 / 12 | 2 |
| 47 | Quiet | 120 | 80 / 10 / 16 | 78 / 8 / 21 | 0 |
| 47 | Ring | 120 | 83 / 11 / 13 | 81 / 12 / 18 | 1 |
| 21 | Quiet | 37 | 25 / 3 / 6 | 22 / 2 / 6 | 0 |
| 21 | Five orders | 37 | 27 / 4 / 2 | 28 / 2 / 1 | 3 |

- **Travel versus dwell:** Across the 120-tick quiet runs, each participant moved on 60–71% of ticks. The 98 planned ordinary legs were 1–19 ticks (median 5, or 2.5 seconds at Normal). The 60 closed room stays were 3–38 ticks (median 9, or 4.5 seconds), and some of that time was spent moving. Visible reading/resting came in 1–3-tick bouts. No ordinary activity failed in the sampled runs; the absence of sustained occupations follows from the provisional duration and choice rules.
- **Why the route looks purposeless:** At an activity break the runtime draws among reachable rest spots and a reading choice weighted by the number of reading locations. It excludes the current cell as a rest destination and has no preference for remaining in the room, continuing an activity, or avoiding a recently visited destination. Every new reading intention goes to the same Study shelf; the reading destination is chosen after pickup and may send the participant straight back through the door. In quiet seed 21, Mara rests on tick 4, picks up a book on tick 13, returns to the Parlor on tick 17, reads on ticks 20–22, chooses a Study rest spot on tick 23 and is moving again at tick 24. Daniel selects the shelf eight times in that minute. Seeds 22 and 47 also repeatedly select it but use different routes and can reach the upper reading room. The accepted multi-step behavior explains each leg; the ordinary decision policy does little to make the sequence as a whole feel purposeful.
- **Quiet opportunities exist, but the strongest cues are brief.** In quiet seed 21, Mara is visible in the Parlor on 53 pre-order camera samples, only 11 during a reading/resting caption. Her first Parlor window is ticks 0–9 (5 seconds before the camera first shows her in the Study); her first Resting caption is only tick 4. On that exact pause, a prepared ring can target her without requiring a fast follow-up click. In seed 22 the same tick-5 ring reaches both; Mara avoids and Daniel investigates at tick 9 after finishing their current travel legs (a 2-second delay at Normal). In seed 47 only Mara hears it and her reading plan is superseded at the shelf before pickup. In seed 21 Mara’s first rest has already completed when the cue arrives, so her avoidance is not logged as a cancelled activity. The ring sound itself is captured in all three runs; its caption does not establish who heard it or why they moved.
- **Heavy intervention shrinks sustained activity further.** In the matched seed-21 window, visible reading/resting drops from 12 combined ticks to 3, while movement rises from 47 to 55 combined ticks (20 of the 55 are reactive). The Study entity emerges at tick 10; the Study mic captures five knocks through tick 37. Victory occurs at tick 37 (18.5 modeled active wall seconds at Normal) against an active quiet control. This is a known high-intervention replay, not an estimate of typical victory time or evidence about rare unaided emergence.

## Clock and routine recommendations

Today a scheduler tick represents 500 ms of accumulated simulation time, corresponding to 0.5/0.25/0.125 seconds of active wall time at Normal/Fast/Very Fast; the baseline has no mapping to in-world minutes. Pausing adds wall time for deliberation without advancing any of those ticks. The headless fixture supplies wall-time deltas; the reported seconds are modeled active playback, not stopwatch timings.

- **[#178] — Keep calendar compression, wall speed and behavioral durations separately tunable.** A label-only calendar leaves the same 8–12 crossings per participant-minute in quiet play. For illustration only, a 15-wall-minute in-world day at the current Normal tick rate would assign 48 calendar seconds per tick; a 1–3-tick book/rest bout would be only 48–144 in-world seconds. Doubling wall seconds per tick would buy observation time, but stretch travel, cue response and emergence together while preserving the travel-heavy ratio. Test equivalent tick-indexed orders across speed bands, pause/resume and rollover. Test independent changes to activity duration and progression rates before using [#57] to calibrate ordinary hour-scale play. Preserve immediate victory and the nightly checkpoint’s unlimited deliberation under [#173]/#180.
- **[#183] — Start with purposeful local continuation and sustained occupations.** Evaluate staying at a suitable spot when the same goal remains useful, avoiding an immediate return trip when another credible local option exists, and separating activity duration from travel cadence. Preserve real pickup and reachable destinations. Add a bounded rest opportunity when the participant has a reason to rest at night; allow an awake or disturbed participant to act and preserve state over the nightly checkpoint. A calendar check alone cannot produce sleep, and a universal bedtime would replace autonomy with a scripted route.
- **[#174]/[#179] — Let individual circumstances influence choice before enlarging the repertoire.** These participants share the same ordinary selector but already differ on the same cue (seed 22). Keep selection in cognition and motion/retrieval/dwell in execution. Test visible physical or spoken evidence through existing authorized observations, rather than displaying a goal, timer or appraisal. The occasional evidence-sharing decision in these runs is a lead for #179, not a dialogue frequency audit.

Proposed follow-up acceptance fixtures:

1. Re-run quiet seeds 21/22/47 and record room-stay distributions, ordinary movement share, recurrences and observable activity. Show sustained local occupancy where credible, and at least one voluntary cross-room book trip with valid pickup, independent progress and a sufficiently long visible opportunity to pause and plan. Agree any quantitative thresholds with the Creative Director before tuning.
2. Re-run the single-cue cases during travel and occupation. Preserve individualized decisions, actual witness limits, legal steps and safe interruption. Measure cue-to-response delay separately from dwell; check a higher-priority cue can supersede rest, but harmless events do not universally cancel it.
3. Compare daytime and nighttime under identical seeds and approved calendar settings. Look for a sustained plausible rest opportunity and an awake/interrupted contrast; verify no forced route or state reset, unchanged traces at equivalent tick-indexed speeds, and no reconstructed missed observations.
4. Keep the five-order route as a separate regression for scheduler/queue and immediate victory; leave ordinary-duration and supernatural-rate calibration to their own playtests rather than requiring this exact victory time after approved tuning.

## Execution and rendered inspection

On Godot `4.7.2.stable.official.ed1daf0bf`, the activity harness (including `--print-trace`) and `bash game/tests/headless.sh` passed. The regression runner verified the player pack omits developer scripts and boots with no diagnostic output. Some existing playback tests reported non-failing ObjectDB shutdown warnings.

```sh
godot --path game --quit-after 90 -- --scenario-seed=21
godot --path game --audio-driver Dummy --single-window --script res://tests/smoke.gd --quit-after 2400 -- --scenario-seed=21 --screenshots
godot --path game --audio-driver Dummy --single-window --script res://tests/skirmish_outcome.gd --quit-after 2400 -- --scenario-seed=21 --screenshots
```

All three commands exited 0 in OpenGL Compatibility. Inspected rendered screenshots under `game/.godot/`: `issue-143-reading.png` shows Mara in the Bedroom and Daniel in the Study, both with **Reading** at tick 60; `issue-51-two-orders.png` shows the paused order state and both starting positions; `issue-51-aftermath.png` shows the dimmed rooms and **Creak**/**Knock** captions at tick 40; `issue-51-victory.png` shows seed-21 victory. These fixtures drove scene input and advanced ticks programmatically. Physical mouse operation, audible playback and live wall-time pacing were not independently assessed.

[#24]: https://github.com/williamwhorton/The-Producer/issues/24
[#49]: https://github.com/williamwhorton/The-Producer/issues/49
[#57]: https://github.com/williamwhorton/The-Producer/issues/57
[#133]: https://github.com/williamwhorton/The-Producer/issues/133
[#136]: https://github.com/williamwhorton/The-Producer/issues/136
[#173]: https://github.com/williamwhorton/The-Producer/issues/173
[#174]: https://github.com/williamwhorton/The-Producer/issues/174
[#178]: https://github.com/williamwhorton/The-Producer/issues/178
[#179]: https://github.com/williamwhorton/The-Producer/issues/179
[#183]: https://github.com/williamwhorton/The-Producer/issues/183
