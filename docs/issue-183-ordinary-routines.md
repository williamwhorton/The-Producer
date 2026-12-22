# #183 — Rowan House ordinary routines

Rowan House participants stay with a reading or resting activity longer, can remain at an appropriate spot when they reconsider, and still make actual trips for a book and somewhere to read it. At night, time spent awake, current conditions, and an available resting place can make an extended rest worthwhile. Darkness alone does not schedule rest or send everyone to the Bedroom. Participants can continue ordinary activities after dark, and priority cues, departure, and existing counterplay still take precedence at decision points. A current travel leg still finishes before reconsideration.

This is the bounded slice approved in [#173](https://github.com/williamwhorton/The-Producer/issues/173) and [#174](https://github.com/williamwhorton/The-Producer/issues/174), following [ADR-0007](decisions/ADR-0007-contestant-cognition-and-behavior.md) and requirements G-02, G-06, G-07, G-11 and G-15. Choice stays private; the camera still reports physical activity and gestures. Only attended intelligible speech appears in history.

## Provisional fixture calibration

- Ordinary reading and rests take 12–20 executed dwell ticks (6–10 seconds of uninterrupted Normal playback). Rest uses the closest reachable suitable spot, including the current cell. A completed book activity makes another immediate shelf trip less useful than a break. The shelf interaction is required before the separate choice of reading spot; Study spots are favored, with reachable alternatives in other rooms.
- The longer nighttime rest takes 36–56 executed dwell ticks (18–28 seconds at Normal) if the participant has spent enough ticks awake and is calm and comfortable. Executing night rest reduces that immediate need; a meaningful cue or sustained discomfort can interrupt it. There is no sleep lockout or new personality taxonomy. The nearest suitable spot can be local, or beside the bed when that is a nearby alternative.
- Travel still takes one legal step per world tick. The existing fixture uses 48 in-world seconds per tick, with a 0.5-second Normal wall-time tick and the existing Slow/Fast/Very Fast controls. The calendar determines when night rest is an option; playback speed does not change choices at the same ticks. These values are fixture calibration, with final pacing and balance deferred to #57.

## Comparison with #176

The table repeats the [#176 method](issue-176-activity-pacing.md) at 08:00: seeds 21/22/47, 120 ticks, quiet and one Parlor ring ordered after tick 4. It omits #186 natural boards to match the historical comparison; the separate main-scene tests use the production boards. Each actor entry is **move ticks / room crossings / visible Reading or Resting ticks**, including the partial bout at cutoff.

| Seed | Input | Mara | Daniel | Interrupted ordinary intentions |
| --- | --- | --- | --- | ---: |
| 21 | Quiet | 13 / 1 / 98 | 19 / 3 / 91 | 0 |
| 21 | Ring | 21 / 2 / 86 | 20 / 2 / 90 | 1 |
| 22 | Quiet | 31 / 5 / 80 | 51 / 6 / 58 | 0 |
| 22 | Ring | 54 / 8 / 54 | 28 / 2 / 82 | 1 |
| 47 | Quiet | 11 / 1 / 100 | 15 / 1 / 96 | 0 |
| 47 | Ring | 21 / 1 / 87 | 14 / 0 / 97 | 1 |

- **Stays, travel and recurrence:** Quiet completed room stays range from 3–94 ticks (median 21, 17 stays), versus 3–38 (median 9, 60 stays) in #176. The ring runs have completed stays of 3–100 ticks (median 17, 15 stays); Daniel stays in the Study for the entire seed-47 ring sample. Quiet movement is 140/720 participant-ticks (19%, down from 477/720 or 66%); all 140 are ordinary. The single-ring runs have 158 movement ticks, 144 ordinary, including the effect of changed subsequent choices. Quiet bouts last 12–20 ticks versus 1–3. Seed 21 Daniel chooses the shelf twice versus eight times. Seed 21 Mara is visibly occupied at 76 Parlor order opportunities versus 11; these are observation windows, with reactions still dependent on who is there and what they perceive.
- **Purposeful travel and interruption:** Seed 22 Mara reaches the Study shelf and picks up a book at tick 9, then crosses to the Bedroom and reads there from tick 15 for 13 ticks. Daniel later uses the stairs after a real pickup, reads upstairs at tick 61 and descends at 86. In the daytime ring runs only Mara hears the ring; seeds 21/47 interrupt her first rest at tick 5, while seed 22 interrupts her reading plan at tick 9 after the travel leg. This cue's delay is separate from the duration of the occupation.
- **Night and awake contrast:** At 22:00 with the same seeds and horizons, quiet long-rest ticks (Mara/Daniel) are 52/54, 47/32, and 54/40; at 08:00 they are zero. Seed 22 Daniel still reads and travels upstairs before taking a longer rest. Ringing after Mara's first visible night-rest tick (51/55/56) interrupts her on the next tick in all three replays. In seed 21 Daniel also hears the ring and investigates while Mara avoids it. The main-scene checkpoint fixture shows a harmless creak leaves rest intact, the 02:00 pause freezes its exact progress, and the queued phone can interrupt it once live ticks resume.
- **Balance at unchanged supernatural rates:** In the matched seed-21 37-tick window, the quiet/five-order runs have 11/14 combined moves and 56/51 visible occupation ticks. The original comparison had 47/55 moves and 12/3 occupation ticks. With five orders the Study entity still emerges at tick 10; the two participants spend more of the opening together in the hot Study, limiting early knocks. Residency occurs on tick 34 (17 seconds modeled at Normal) rather than 37. The quiet control remains active. The production scene confirms immediate victory even on the checkpoint tick and during the preparation hour. No rates or thresholds governing emergence, anchoring, or manifestation changed; different exposure can change balance, including making this deliberately heavy opening faster.

## Executed checks

Godot `4.7.2.stable.official.ed1daf0bf`; the full runner (including player-pack privacy and silent boot), activity trace, and the #179 social audit passed. Some scene tests emitted non-failing ObjectDB shutdown warnings.

```sh
godot --headless --path game --editor --import
bash game/tests/headless.sh
godot --headless --path game --script res://tests/activity_pacing.gd -- --print-trace
godot --headless --path game --script res://tests/social_audit.gd
```

The pacing harness compares private traces and authorized camera/audio samples at the same seed and inputs for all four speeds, with manual pauses inserted in the replays. The regression tests cover physical pickup and travel, concurrent activity, failed and interrupted reading, cue response, ward attempts, temperature gestures, queued orders, nightly continuity, and immediate residency. Passing existing integration tests required changing seeded expectations tied to ordinary routes or timing. The main-scene setup now forwards the already-authored doll hook to the runtime, restoring the existing nightly staging fixture.

```sh
godot --path game --quit-after 90 -- --scenario-seed=21
godot --path game --audio-driver Dummy --single-window --script res://tests/smoke.gd --quit-after 2400 -- --screenshots
godot --path game --audio-driver Dummy --single-window --script res://tests/nightly_checkpoint.gd --quit-after 2400 -- --screenshots
godot --path game --audio-driver Dummy --single-window --script res://tests/skirmish_outcome.gd --quit-after 2400 -- --scenario-seed=21 --screenshots
```

The desktop launch and rendered fixtures exited 0 in OpenGL Compatibility. Inspected screenshots in `game/.godot/`: `issue-143-reading.png` shows both participants reading in separate rooms during daylight, and `issue-183-reading-paused.png` shows Mara reading in the same spot five modeled Normal seconds later with time paused. `issue-183-rest-before-checkpoint.png` and `issue-183-rest-after-checkpoint.png` show the same two resting positions around the overnight pause; `issue-183-rest-interrupted.png` shows the Parlor ring and both markers no longer resting; `issue-51-two-orders.png`, `issue-51-aftermath.png`, and `issue-51-victory.png` show queued orders, live-camera victory, and the result card. The fixtures drive input and ticks programmatically. The suitability of live pacing with physical mouse input and audio remains for human acceptance.
