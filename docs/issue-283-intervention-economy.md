# #283 — Rowan House intervention economy playtest

## Scope and method

[#283](https://github.com/williamwhorton/The-Producer/issues/283) is an evidence and balance-proposal assignment. The owner-published scope was verified against native Task, High priority, Design/QA/Simulation and completed dependencies [#175](https://github.com/williamwhorton/The-Producer/issues/175), [#281](https://github.com/williamwhorton/The-Producer/pull/290) and [#282](https://github.com/williamwhorton/The-Producer/pull/291). Source baseline: `74cb9cf3df24bc8ea67c4045dcf405441cdc0122`. This uses the [#278 ledger](issue-278-intervention-ledger.md), #253 physical sites, [#257 unified controls](https://github.com/williamwhorton/The-Producer/issues/257), [#173 pacing](issue-17-simulation-pacing.md), and [#26 observation boundary](issue-26-observation-workflow.md).

The [economy replay](../game/tests/intervention_economy_trace.gd) runs `main.tscn` with the unchanged [two-person](../game/scenarios/house_preview.json) and [four-person](../game/scenarios/rowan_house_four.json) scenarios. Seeds **21, 22, 47** match [earlier Rowan pacing work](issue-213-strategic-pacing.md). Installations use the same validated preparation model as world drops. Live orders use the actual bottom-bar controls and scheduler; nightly plans use the scene's validated draft and commit. Scripted timing and preselected sites make the comparison repeatable. There are no injected perceptions, occupants, supernatural events or clock overrides in the matrix. The X11 replays exercise drag, drop, previews and cancellation separately.

| Loadout | Preparation and plan |
| --- | --- |
| Quiet | No equipment; no player disturbances; commit empty nights. |
| Silent | Parlor phone, Parlor/Study bulbs and thermostats; leave them idle, with no prepared boards or nightly additions. Tests whether installations by themselves create changes. |
| Kit-heavy, near / spread | 22 points, 1 left, 3/4 kit space. Parlor ringer, two thermostats, two bulbs and one passive creak; retain one doll and one bulb spare. Use night 1 to reset the Parlor bulb, night 2 to place the doll, night 3 to recover, night 4 to redeploy, if reached. |
| Installed-heavy, near / spread | Same 22 points. Swap the doll and spare for two extra installed bulbs, empty kit. Skip nightly modifications. Use the extra bulbs instead of rearming Parlor. |

Parlor equipment is the anchor. The near plan puts the second thermostat and bulb in the Study, the board in the Parlor and the doll on the Parlor table. The spread plan moves the second thermostat and bulb to the upper landing, selects the stair tread, and puts the doll on the Study floor. When used, the extra fixtures are Dining + Kitchen (near) or Dining + Reading Room (spread). This is a footprint/route exposure comparison; proximity is bundled with physical site and room use. It does not isolate a generic density effect. Orders are sent after ticks 24 (ring), 120 (two pops), 600/616 (hot, then comfortable in both zones), 1450 (one pop and repeat ring), and for installed-heavy only after 3250 (one additional pop). Study mic focus is used during live sampling; checkpoint entry clears context. The rapid-opening comparator instead queues both zones hot, both pops and one ring at tick zero using the existing pacing replay.

## Measured play

The quiet and silent pairs had matching behavior and haunting samples. Both stayed active through the hour cutoff with **zero stored energy, no emergence, no avoidance reactions or staging suspicion**; natural footsteps still produced 270–588 creaks in the pair and 527–1,181 in the four-person fixture. The larger cast is a bounded fixture without four assigned overnight accommodations. This sample does not estimate unaided rarity.

For each disturbed run below: **peak total stored energy / peak anchor / first emergence tick**. A dash means no emergence before the cutoff. These are diagnostic measurements, separate from player-visible evidence.

| Cast | Seed | Kit near | Kit spread | Installed near | Installed spread |
| ---: | ---: | --- | --- | --- | --- |
| 2 | 21 | 62 / 0 / — | 79 / 3 / 657 | 62 / 0 / — | 79 / 0 / 657 |
| 2 | 22 | 65 / 4 / 609 | 49 / 9 / 609 | 65 / 4 / 609 | 49 / 9 / 609 |
| 2 | 47 | 31 / 4 / 609 | 3 / 0 / — | 31 / 4 / 609 | 2 / 0 / — |
| 4 | 21 | 151 / 0 / 657 | 16 / 0 / — | 151 / 0 / 657 | 16 / 0 / — |
| 4 | 22 | 110 / 3 / 633 | 31 / 3 / 633 | 110 / 0 / 633 | 31 / 3 / 633 |
| 4 | 47 | 110 / 9 / 609 | 31 / 9 / 609 | 110 / 9 / 609 | 31 / 9 / 609 |

All **36** distinct staged runs remained active at the 60-minute cutoff, including **18** runs with an emergence. None became resident. With equipment in use, the pair logged **0–3 avoid** and **1–17 investigate** decisions per run; the larger cast logged **2–7 avoid** and **1–26 investigate** decisions. Peak staging suspicion stayed zero in every run. Each kit run recorded a first doll encounter per participant by cutoff; that includes participants with no known doll hook. This is evidence that the kit adds a decision and a discoverable cue, not that either allocation is optimal or that one should win.

- **Footprint versus participation:** the near board fired 139 times in seed 21 with the pair (kit-near), compared with 24 crossings of the prepared stair tread in kit-spread. With four participants the same comparison was 257 versus 54. Yet the two-person seed-21 spread plan emerged and the near plan did not; with four participants seed 21 reversed. More creaks or more equipment in one area do not reliably convert into haunting progress.
- **Installed access versus adaptation:** four bought fixture units pop four times; three bought bulb units pop three times, including one reuse of the Parlor endpoint. The repeated ringer and temperature changes do not consume units or nightly effort. In the kit run, nightly effort was **3 → 1 → 1 → 1** and committed kit occupancy was **3 initially → 2 after reset → 0 after placement → 2 after recovery → 0 after redeployment**. The rearmed bulb was spent by the next checkpoint; a new allowance did not provide a spare. Installed-heavy used **0** effort and had nothing in the kit to adapt. The second deploy does not create a second doll or a new first sighting for someone who already saw that unit.
- **Player perspective and ambiguity:** seed 21's first Study-mic line in the kit runs was “I heard a phone ring.” (tick 89 in the pair, 33 in the larger cast). The actual Parlor ring was not captured as a telephone ring by the Study mic. Four-person seed-21 kit-near first logged an autonomous entity action at tick 667 and a ward attempt at 700; the Study mic recorded no unexplained knock in that run. Test traces can explain differences that a player could only infer from coverage and performance.
- **Rapid opening:** the existing concentrated pacing replay with sustained heat reached residency at ticks **775/609/840** with two participants and **712/1002/661** with four (seeds 21/22/47). That's **5m04.5s–8m21s** at Normal, before the first checkpoint in all six runs. Victory and results occurred on the residency tick. Finite stock creates decisions if the run reaches night, but does not guarantee that the player needs nightly choices to win. Neither this deliberately intense opening nor a fixed one-hour cutoff establishes a typical human play duration.

## Timing and verification

The matrix supplies each unmodified Normal tick its full **0.5 active seconds** (48 in-world seconds). It stops at victory or **7,200 ticks / 60 active minutes**, excluding setup and deliberation. That is a playback budget, separate from measured host runtime (`headless_elapsed_ms` in each row); the first completed measurements ranged from **7.650–13.701 seconds** per two-person run and **15.046–21.838 seconds** per four-person run. The first regular checkpoint arrives at **11m15s Normal** (Day 2 · 02:00), then every **15 active minutes**. The 02:00–03:00 interval takes **75 ticks / 37.5 active seconds**. The replay checks attempted advancement does nothing during deliberation, and that commit itself uses no clock ticks. At Very Fast, the expected first checkpoint is about **2m49s** of active playback.

The rendered Normal-speed sample (two participants, seed 21) reached tick **60 / Day 1 · 08:48 in 29.885 actual seconds**. A further **4.996 actual seconds** paused left the tick unchanged. This is a wall-clock spot check, not an hour-long human playtest.

Run from the repository root with Godot **4.7.2**:

```sh
godot --headless --path game --editor --import
godot --headless --path game --script res://tests/intervention_economy_trace.gd > game/.godot/issue-283-two.jsonl
for seed in 21 22 47; do
  godot --headless --path game --script res://tests/intervention_economy_trace.gd -- --rowan-house-four --seed="$seed" > "game/.godot/issue-283-four-$seed.jsonl" || break
done
godot --headless --path game --script res://tests/strategic_pacing_trace.gd -- --matrix baseline concentrated
godot --headless --path game --script res://tests/strategic_pacing_trace.gd -- --matrix baseline concentrated --rowan-house-four
bash game/tests/headless.sh
```

The focused commands `godot --headless --path game --script res://tests/intervention_ledger.gd`, `godot --headless --path game --script res://tests/initial_preparation_resources.gd -- --scenario-seed=21`, and `godot --headless --path game --script res://tests/nightly_resources.gd -- --scenario-seed=21` passed. `bash game/tests/headless.sh` passed and exercised #281 allocation/refund and incompatible targeting, the #278 ledger’s exact budget/capacity/duplicate rejection, #282 nightly rejection and commit/recovery/reset, no carryover or new acquisition, cancel/abort and same-seed restart, #184 timing and ordinary activity, live observation/access, immediate results, and the Linux privacy export and isolated player boot. Keep the diagnostic matrix out of the player experience; its causal, stress, suspicion, and energy figures are test evidence. The pack excludes `tests/*`; the export gate inspects it and boots it with diagnostic arguments without output. The first combined four-person run exceeded the host's 240-second timeout; the seed-sharded commands bound each run separately.

Rendered evidence commands (use an X11 session, or prefix each with `xvfb-run -a -s '-screen 0 1920x1080x24'` and run them sequentially):

```sh
godot --path game --display-driver x11 --audio-driver Dummy --resolution 1248x768 --script res://tests/initial_preparation_resources.gd -- --scenario-seed=21 --screenshots
godot --path game --display-driver x11 --audio-driver Dummy --resolution 1600x900 --script res://tests/nightly_resources.gd -- --scenario-seed=21 --screenshots
godot --path game --display-driver x11 --audio-driver Dummy --resolution 1248x768 --script res://tests/intervention_economy_trace.gd -- --gui-pace
```

The two controls replays passed with X11/OpenGL (Mesa llvmpipe). Inspected generated `game/.godot/issue-281-1248x768-{installed,retained,paused}.png` and `issue-282-1600x900-{same-cell-draft,same-cell-committed,reset-draft}.png`. An earlier concurrent `xvfb-run -a` nightly replay lost display `:99` and produced shutdown errors. It passed on a dedicated display. Xvfb reported unsupported VSync. Headless ObjectDB cleanup warnings occurred in some traces and on the unchanged baseline. The controls replays shorten the checkpoint and use viewport input and dummy audio; physical input and audible playback remain for human testing.

## What the player can plan

- **Before Start:** points, kit capacity, installed and retained units are readable in one inventory. The two inspected setup screens showed **0 points / empty kit** with floor-qualified installed controls, and **21 points / 2 of 4 kit space used** with no remote installations. At 1248×768 the grouped equipment strip needed horizontal scrolling to read the full temperature control; look at reachability with the room selector and scrollbar, rather than treating UI width as an equipment limit. Point prices are listed before purchase. Bulk comes across through the occupancy total and enabled buttons; the tested screen did not list a bulk cost beside each item.
- **Live:** a paused order is visibly pending while the bulb is still available. Listen deliberately, choose timing from visible activity and actually attended speech, and operate from the equipment strip without moving microphone focus. The existing live-control tests verify independent order cancellation and offscreen use; no private meter or cause label was exposed by the inspected screens.
- **At the checkpoint:** the paused clock, remaining effort, available quantities, preview and draft list show the opportunity cost. The captured reset listed `Reset bulb · Parlor (3)` at **0/3** and zero unassigned spares while the room remained dimmed and the fixture still said **spent**. `Clear draft` and `Undo last` give a way back before commit. Two valid placements on one tabletop used two actions; a rejected overlapping revision preserved both proposals. The generic drop error lists several possible reasons at once (surface, occupation and effort), so a player may still need to inspect the plan to diagnose the rejection. Marking the cause of an invalid drop could be a separate usability follow-up, subject to the existing observation boundary.
- **Behavior:** in seed 21 the Parlor ring was perceived by Mara at tick 25; her cue-driven decision led toward the Study at tick 25 in the pair and tick 28 in the larger cast. She later reported the ring to Daniel at ticks 90 and 34 respectively. The installed-near and kit-near variants produced the same early avoidance. The two-person seed-21 kit-near run first logged the doll seen by Mara at tick 3362; kit-spread first logged it seen by Daniel at tick 3192. An encounter is not proof of a scare, belief or long-term room avoidance. Runtime [_choose and _remember](../game/simulation/contestant_runtime.gd) route avoidance through an actual pending cue and update staging suspicion from evidence/appraisal. There is no installed-count input to either path. [#174/#279](issue-279-participant-cognition.md) still need contextual weighting, graded associations and differentiated social credibility before this slice can validate durable learned avoidance or downstream interactions. [#280](issue-280/README.md) supplies candidate design records only; the deployed vocabulary gives few evening alternatives and does not test a bigger catalogue.

## Balance proposals for Creative Director review

**Retain the current provisional baseline for now:** 23 points, four abstract kit spaces and three fresh actions nightly. The equal-spend swap already distinguishes purchasing access to more rooms from rearming one known fixture and retaining a reusable prop. The latter spends its entire first night if it prioritizes a reset. Natural effects continue to cost nothing. No new quantity or room caps.

| Axis | Proposal for a follow-up comparison |
| --- | --- |
| Initial points | Keep **23** as the control; try **20** in an isolated replay to remove one 3-point board from a 22-point loadout or one 2-point bulb/kit unit. Use **18** only as a tighter comparison that forces giving up both 2-point extras or reshuffling the common equipment. The 15-point phone/two thermostats/two bulbs core still fits; a points cut alone is unlikely to prevent the rapid opening. |
| Kit space / quantities | Keep **4** to support two dolls, one doll plus up to two spares, or up to four spares if points permit (those are capacity arithmetic, not targets for loadout frequency). Only spares and dolls are retained in the playable slice. The two-doll control replay shows a genuine benefit from four space; a **3-space** comparison keeps the measured one-doll/one-spare loadout but removes the two-doll and doll/two-spare choices. Installed quantities remain subject to points and compatible real endpoints; spend-heavy runs exercised four different bulbs and the early pacing fixture exercised two thermostats. |
| Point costs | Keep floorboard **3**, phone **3**, thermostat **4**, bulb **2** and doll **2** as controls. Before considering a bulb price change, compare used-and-witnessed pops and missed pops with the same observed targeting behavior; a spare costs the same as a directly installed bulb but buys reuse of that room at additional nightly effort. Do not infer relative values for a larger catalogue from these replays. |
| Nightly effort | Keep place/recover **1**, relocate **2**, reset **3**. If unguided players consistently skip resets in favor of placement, trial **reset 2** alone in a disposable comparison: it explicitly permits reset + one placement but still consumes a real spare and blocks double resets. Check whether that meaningfully improves adaptation or just makes resets automatic. Current 3 already allows place + move or two separate placements. |

Review the reset comparison first if the observed decision friction warrants tuning. Separate analysis is needed for the fastest sustained-stress route and the amount of expressive feedback before escalation. These are proposals; #283 does not change resource values, catalogue, cognition, supernatural rates or any other production rules.

| #283 criterion | Evidence |
| --- | --- |
| Compare quiet and disturbed runs, allocations, phases, pacing and outcomes | Six plans per cast and seed; measured play and timing above. |
| Legible strategic choices and cue-based behavior | Rendered setup/live/night states, paired idle control, and seed-21 perception, decision and attended speech. Persistent learned avoidance and broader catalogue coverage are unverified because the corresponding features are outside this slice. |
| Conservation, rejection, deterministic replay, privacy, victory, cleanup | Matrix conservation, unaffected idle run, fixed boundaries and repeat; focused integration and full export checks; rapid-opening actual residency. Independent exact-head review and physical input/audio acceptance remain pending. |
| Recommend adjustable economy parameters from evidence | Proposed one-factor comparisons above, with current values as the provisional control. |
