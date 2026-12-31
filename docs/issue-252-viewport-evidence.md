# Rowan House viewport and inspection zoom (#252)

The house fits between compact control strips in preparation and live play. Nightly preparation uses a shallow top panel, leaving both sides of the house available for drops. **Overview** clears camera pan and zoom on the selected floor. Switching floors keeps inspection magnification and pan; when already in Overview, each floor is fitted separately. None of these camera actions retunes the microphone.

## Before and after

[Open the 1040×640 comparison](issue-252-viewport-comparison.png). Left: baseline `9cd2fb99`. Right: this change. Rows from top: ground overview, ground maximum inspection, upper overview, upper maximum inspection.

Both runs used Rowan House's default two-person cast, seed 22, paused at tick 70 (Day 1 · 08:56). For each inspection frame, the camera was panned to the same participant on the same floor after reaching the wheel limit. These are Godot viewport captures from graphical runs on OpenGL Compatibility (RTX 3080 Ti, driver 620.85.02; Godot `4.7.2.stable.official.ed1daf0bf`).

| Client size | Rendered area | Before overview / max inspection | After ground / upper overview | After max inspection |
| --- | --- | ---: | ---: | ---: |
| 1040×640 | 1040×640 | 44.14 / 79.45 px/unit | 54.36 / 56.00 px/unit | 142.22 px/unit |
| 1600×900 | 1462×900 | 62.07 / 111.72 px/unit | 76.44 / 78.75 px/unit | 200.00 px/unit |

Scale is the rendered height divided by the orthographic camera's vertical span in world units. Overview went from 14.500 units to 11.774 downstairs / 11.428 upstairs; maximum inspection went from 8.056 to 4.500 units. The logical viewport was 1040×640 at both sizes; the second size retained the existing horizontal letterboxing. The room layout, navigation grid, furniture and participant geometry were unchanged. The same-angle cutaway can still occlude targets; alternate sightlines belong to #250 and native window sizing belongs to #251.

## Verification

`bash game/tests/headless.sh` passed on the baseline and with the viewport change, including both Rowan House cast replays and the player-export privacy checks. The suite still reported known ObjectDB exit warnings in nightly preparation, room surveillance and effect feedback.

Rendered replays, launched from the repository root after `godot --headless --path game --editor --import --quit`:

```sh
godot --path game --audio-driver Dummy --single-window --script res://tests/smoke.gd --quit-after 1200 -- --screenshots
godot --path game --audio-driver Dummy --single-window --script res://tests/skirmish_outcome.gd --quit-after 1200 -- --scenario-seed=21 --screenshots
godot --path game --audio-driver Dummy --single-window --script res://tests/nightly_checkpoint.gd --quit-after 1200 -- --screenshots
godot --path game --audio-driver Dummy --single-window --script res://tests/live_dollhouse.gd --quit-after 1200 -- --screenshots
godot --path game --audio-driver Dummy --single-window --script res://tests/room_surveillance.gd --quit-after 1200 -- --screenshots
```

The graphical runs passed. A concurrent graphical room-surveillance run missed the Alt-hold assertion; its standalone rerun passed. Run graphical fixtures one at a time because application focus loss clears the held highlight. The replays exercised viewport input for room picking, preparing a bulb under inspection zoom, participant selection, attended-only mic history, and dropping onto the same upstairs cell at Overview and at maximum zoom after panning. Screenshots were inspected for both floors, both magnifications, the paused order controls, mic/caption placement and the green upstairs doll preview. Input was injected into the rendered Godot window, with dummy audio; physical mouse operation and audible playback were not assessed.

## PR #260 review follow-up

With seed 22, clicking Mara opens the participant context menu and shows **Mic · Parlor**. Selecting **View dossier** then opens Mara Ellis's card and leaves the mic on Parlor. The graphical `contestant_dossiers.gd` replay verified both clicks; `game/.godot/issue-141-context.png` and `game/.godot/issue-141-with-hook.png` show the two states.

The full headless suite passed again, including player-export privacy. The graphical `skirmish_outcome.gd` and `nightly_checkpoint.gd` replays above also passed. Nightly preparation still reported the known ObjectDB exit warning.
