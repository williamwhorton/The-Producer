# Rowan House multi-day skirmish regression (#245)

## Coverage audit

| Existing evidence | What it covers |
| --- | --- |
| [`nightly_checkpoint.gd`](../game/tests/nightly_checkpoint.gd) (#184, #218) | Exact pauses at all rates, off-grid orders, drag/drop and discovery, a staged doll carried to the next night, a controlled routine across a checkpoint, and attended-only dialogue. These cases usually start minutes before the first checkpoint and some place actors explicitly. |
| [`furniture_rest.gd`](../game/tests/furniture_rest.gd), [`participant_motion.gd`](../game/tests/participant_motion.gd) (#234, #235) | Controlled chair eligibility, actual pose and floor visibility, interruption/seat release, and interpolation and pause checks. |
| [`rowan_house_cast.gd`](../game/tests/rowan_house_cast.gd), [`skirmish_outcome.gd`](../game/tests/skirmish_outcome.gd) (#168, #51) | Both authored casts, local observation, departures, seeded victory and clean restart. The cast replay covers the opening 160 ticks; the outcome replay also exercises victory at a checkpoint and during the nightly hour. |
| [`strategic_pacing_window.gd`](../game/tests/strategic_pacing_window.gd) (#213) | Rendered opening play at real elapsed Normal speed, with quiet, low and concentrated intervention routes. |

The missing link was a single run from the authored opening through two full calendar checkpoints, with the same unmodified cast and preparations. [`rowan_house_multi_day.gd`](../game/tests/rowan_house_multi_day.gd) reuses the nightly test's scene input/capture helpers and advances the production scheduler through `Main._process`. It selects the doll by dragging to the Parlor table and the bulb by clicking its fixture in initial preparation. It does not seed actor positions or decisions, change timing, inject cues, or load a synthetic checkpoint. Both modes run in the existing headless CI suite.

## Measured seed-21 milestones

| Evidence | Default two participants | Opt-in four participants |
| --- | --- | --- |
| Paused opening | Day 1 · 08:00, tick 0 | Same |
| First checkpoint and staged doll | Day 2 · 02:00, tick 1,350; window ends at 03:00, tick 1,425 | Same |
| Eight consecutive camera samples of rest in the upstairs Reading Room chair | Mara, ticks 1,762–1,769 | Leena, ticks 1,526–1,533 |
| Second checkpoint, persistent doll, unused second slot, ready bulb | Day 3 · 02:00, tick 3,150; window ends at 03:00, tick 3,225 | Same |
| Observed Parlor rest, then one-use bulb on the next Normal tick | Daniel at 3,268; pop at 3,269 | Owen at 3,230; pop at 3,231 |
| Terminal and reset | Confirmed abandonment, then a fresh Day 1 · 08:00 start with no staged doll, prepared bulb, orders, or history | Same |

Each tick is 48 simulated seconds. An eight-sample seated bout covers seven consecutive 48-second intervals from first to last sample. The two checkpoints are 1,800 ticks apart. The first eligible observed rest for the Day 3 intervention occurred 43 ticks (34m24s simulated) after the second window for two participants and 5 ticks (4m simulated) after it for four. These are fixture observations, not reaction or pacing guarantees.

The regression pairs simulation assertions (legal chair approach, prop encounter, firsthand bulb cue, terminal outcome) with player evidence (seated figure in the authored chair, focused mic and caption, local flash, dimming, and results). The monitored camera payloads are restricted to physical observations. Unfocused play leaves the second checkpoint's dialogue record empty; the focused bulb cue does not enter it as speech. Existing speech tests cover attended fragments, missed fragments and overlap.

## Reproduction and verification

From the repository root with Godot `4.7.2.stable.official.ed1daf0bf` on `PATH`:

```sh
godot --headless --path game --editor --import
godot --headless --path game --script res://tests/rowan_house_multi_day.gd
godot --headless --path game --script res://tests/rowan_house_multi_day.gd -- --rowan-house-four
bash game/tests/headless.sh
```

Both focused commands and the full suite passed locally, including the existing outcome, departure, and player pack privacy checks. The focused script exits nonzero on failed assertions. The full suite reported ObjectDB leak warnings in existing scripts, with no failed checks.

On a working graphical display:

```sh
godot --path game --audio-driver Dummy --script res://tests/rowan_house_multi_day.gd -- --screenshots
godot --path game --audio-driver Dummy --script res://tests/rowan_house_multi_day.gd -- --rowan-house-four --screenshots
```

Both rendered runs passed locally. Captures are written to `game/.godot/issue-245-{2,4}-*.png`. Reviewed captures show the upstairs seated figures, the Parlor tabletop placement, the second checkpoint card, the local bulb cue and dimming, and the clean starting world. These are scripted rendered checks with dummy audio; they do not establish real-time pacing, physical input feel, or sound quality.

This route ends in voluntary abandonment. The existing separate outcome and departure regressions cover victory and autonomous exits. The test adds no gameplay or release scope; #56 and #57 retain their outstanding release checks, including save/resume and Creative Director pacing acceptance.
