# #272 — Original participant rig comparison

**Recommendation:** Use silhouette, orientation, posture, prop contact and movement as the overview readability targets. Treat coarse facial changes as supplemental evidence when close inspection gives a clear face. The rounded proxy adds identifiable head shapes and facial features, but the original box figures already communicate much of the turn and book action. Do not adopt this proxy as production art.

**Creative Director decision requested:** Under [#22](https://github.com/williamwhorton/The-Producer/issues/22), choose how far to exaggerate adult silhouettes and facial contrasts while preserving the grounded horror tone. Under [#233](https://github.com/williamwhorton/The-Producer/issues/233), decide whether to commission a production-quality original bind/animation proof for these cues at existing zoom, or defer face work pending a separate readability decision. If authorized, repeat with less exaggerated facial controls, a grounded stride and representative lower-end hardware. This comparison does not settle a facial vocabulary, camera change or production asset.

## Scope and provenance

[#272](https://github.com/williamwhorton/The-Producer/issues/272) authorizes the bounded follow-up to [#254](issue-254/README.md) and [#252](issue-252-viewport-evidence.md) (merged PRs #261 and #260). It also reuses the original #182 figures, #235 interpolated motion, #234 seat contacts and #168 four-person scenario. See [#246 provenance constraints](asset-provenance.md), [#26](issue-26-observation-workflow.md) and [ADR-0007](decisions/ADR-0007-contestant-cognition-and-behavior.md).

The [fixture](../game/tests/participant_rig_comparison.gd) instantiates the real Rowan House main scene. Its [original rig](../game/tests/participant_rig.gd) was authored for this spike in GDScript using Godot primitives, `SurfaceTool`, `Skeleton3D` and `Skin`; all geometry, proportions and colors are in the source under the [repository terms](../LICENSE.md). No external inputs, downloads, texture maps or animation clips. The narrow rust bob (Mara) and broader teal close-cropped figure (Daniel) share 18 joints with the purple tied-up hair/long coat (Leena) and ochre swept hair/contrast sleeves (Owen). All four use the same procedural pose sampler. Each vertex is weighted to one bone: useful for inspecting timing and contact, with segmented joints and no production-quality deforming skin or clothing.

The alternative visual shares the existing pick body's interpolated world position and yaw. It samples already-presented anchor points, book visibility and outward gesture transitions on the existing game clock. The legs move in place on the rig; the pick body supplies any observed displacement. Mouth and brow changes are a display treatment for the existing visible turn, not a new reaction or eye aim. Physics, picking, microphone, observations and floor visibility stay with the original scene. The fixture suppresses prototype identity labels in both renderings for fair inspection. The scripts live under `game/tests/`, excluded by the existing player export preset.

## Rendered A/B evidence

Godot `4.7.2.stable.official.ed1daf0bf`, OpenGL 3.3 Compatibility, NVIDIA RTX 3080 Ti driver `620.85.02`. Native viewport **1248×768** (logical canvas 1040×640). Both models render the same tick, camera, lighting and furniture per pair. The stock Overview span was **11.774** units downstairs and **11.428** upstairs; the stock wheel limit was **4.500**. Angles use the same quarter-turn controls and cutaway as regular play. Dim pairs apply the existing low daylight and room dimming at the same sample; this is a lighting comparison, not an extra disturbance in the replay.

`--capture` (below) writes 16 matched pairs as `game/.godot/issue-272-<view>-{baseline,rig}.png`. These are screenshots from a graphical run. Developer visually inspected representative captures; physical mouse operation and audible playback were not assessed.

| Views | What the captures show |
| --- | --- |
| `quiet-default`, `quiet-close`, `quiet-close-dim` (seed 47, tick 81) | Rust and teal figures partly overlap in projection. The book reads as a light shape at overview; at close, the bowed head and two bent arms around the book distinguish engagement from standing. The baseline already communicates it. The pale pages remain visible in dim light, but body edges lose contrast and these angles don't show usable faces. Individual fingers and exact grip are outside this proxy. |
| `ring-before`, `ring-after` (seed 21, ticks 0 and 1) | The rust figure changes heading and arm position while the teal figure doesn't match the turn. At overview, compare consecutive frames or watch the actual turn; don't rely on reading the mouth. The existing Parlor mic caption identifies the sound in this run. |
| `ring-before-close`, `ring-close-front`, `ring-close-front-dim`, `ring-close-profile`, `ring-close-back` | The thin neutral mouth and larger open shape are distinguishable with a favorable close view, including the dim frontal sample; raised brow detail is less robust. The nearest stock side angle is oblique and loses most features, and the rear view is for heading and arms. The views do not establish what the participant felt or where their eyes were looking. |
| `upper-default`, `upper-close`, `overlap-close` (seed 21, ticks 0 and 18) | The purple bun and ochre swept crop/contrast sleeves offer identity cues beyond color, particularly when zoomed. Furniture can obscure the lower body. The tick-18 shared cell uses the existing side-by-side presentation offset; the stronger projection overlap is in the downstairs quiet pair. |
| `chair-close`, `walk-close`, `walk-late-close` (seed 21, tick 2) | Seated hips align with the upper chair cushion and the feet are out in front; bent knees distinguish the pose from standing. Shadows and foot placement aren't a test of foot locking. Downstairs, the split stride and arm swing narrow as the same legal step progresses. Both renderings travel with the same observed pick body. |

For a blind comparison, first describe visible silhouette, facing, action and contact before reading the replay description or sound captions. Record each cue as **clear**, **ambiguous** or **couldn't see**. For faces, describe a visible shape change rather than naming an emotion. No human recognition rates were measured.

## Performance and pipeline

Same desktop, viewport, seed 21 and settings (VSync off, uncapped). Frozen replay sample at tick 0 for two visible bodies and tick 131 for four visible bodies, both on the ground floor. Both renderings keep computing the original pose targets. Per case: three runs, alternating A/B order, 60 warm-up frames and 240 samples each. Frame values below are median/p95 of wall-clock intervals between rendered frames, in ms; these include engine and fixture work. The adapter column is per-run median CPU time for the sampling/switching code, summarized as a range.

| Visible | Rendering | Frame median/p95, runs 1–3 (ms) | Adapter median (ms) | Participant material surfaces | Whole-frame draw calls | Whole-frame texture bytes |
| ---: | --- | --- | --- | ---: | ---: | ---: |
| 2 | Baseline | 0.793/0.842 · 0.888/1.029 · 0.890/1.031 | 0.007 | 28 | 522 | 11,020,259 |
| 2 | Rig | 0.838/0.880 · 0.927/1.076 · 0.930/1.056 | 0.044–0.070 | 2 | 496 | 11,020,259 |
| 4 | Baseline | 0.950/1.088 · 0.879/1.022 · 0.881/1.024 | 0.009 | 56 | 550 | 11,143,107 |
| 4 | Rig | 0.923/1.072 · 0.922/1.062 · 0.922/1.063 | 0.077–0.078 | 4 | 498 | 11,143,107 |

The rig had 3,844 weighted vertices for two figures and 7,762 for four. Fewer submissions did not consistently improve frame time. Adapter timing isolates CPU pose sampling from frame time; it does not separate renderer-side skinning/upload from other work. GPU skinning time was not isolated. There are no morph targets (the face uses bones) and no new textures; device-memory breakdown and shipping asset-pack size are unmeasured. The inspected privacy ZIP contains neither fixture script nor rig resources, so this spike adds no authored rig payload to that export. No shipping performance budget or platform extrapolation follows from this one GPU.

Creation work consisted of one procedural joint and contact pass, then per-look proportion, hair and clothing adjustments; there were no per-look motion edits, external import or clip retarget steps. This fixture incurred no import/retarget cleanup. Authoring time was not instrumented. This does not validate a DCC round trip: a production proof still needs a proper rest/bind pose, continuous weighting, material and silhouette work, glTF import and retarget/rest-axis checks, contact tuning across body sizes, and facial-track preservation. Test doors, chairs, stairs and book grip again on any new assets before making a production decision.

## Reproduction and check results

From the repository root, with the pinned Godot on PATH and enough desktop space for a 1248×768 client, run graphical modes one at a time:

```sh
godot --headless --path game --editor --import --quit
godot --headless --path game --script res://tests/participant_rig_comparison.gd --quit-after 600 -- --verify
godot --path game --audio-driver Dummy --single-window --script res://tests/participant_rig_comparison.gd --quit-after 1600 -- --capture
godot --path game --audio-driver Dummy --single-window --script res://tests/participant_rig_comparison.gd --quit-after 5000 -- --profile
godot --path game --audio-driver Dummy --single-window --script res://tests/participant_rig_comparison.gd
godot --path game --audio-driver Dummy --single-window --script res://tests/participant_rig_comparison.gd -- --ring
godot --path game --audio-driver Dummy --single-window --script res://tests/participant_rig_comparison.gd -- --four
```

The scripted verification passed (authorized turn, grip anchors, pause/speed, floor visibility, observation removal and stable public snapshot when swapping renderers). Both graphical batch modes passed; results are above. A graphical `--ring` launch with `--quit-after 120` also exited cleanly while paused. In interactive runs **R** swaps the two drawings at the same replay position. Use Pause/Resume, Normal/Fast, the floor selector, Overview, right-drag, wheel and Rotate left/right. Quiet starts paused with the book out; `--ring` starts paused with the ring queued; `--four` opens with two people per floor. The interactive controls are part of human acceptance.

```sh
godot --headless --path game --script res://tests/participant_motion.gd
godot --headless --path game --script res://tests/furniture_rest.gd
godot --headless --path game --script res://tests/live_observations.gd
godot --headless --path game --script res://tests/causal_trace.gd
python3 -m unittest discover -s tests -p test_asset_manifest.py -v
godot --headless --path game --export-pack 'Linux privacy check' "$PWD/game/.godot/issue-272-player.zip"
godot --headless --path game --script res://tests/causal_trace.gd -- --verify-pack "$PWD/game/.godot/issue-272-player.zip"
godot --headless --path game --main-pack "$PWD/game/.godot/issue-272-player.zip" --no-header --quit-after 2 -- --print-trace --seed 21
bash game/tests/headless.sh
```

The motion, furniture, live observation, causal trace, and manifest checks passed. Export and ZIP exclusion passed, and the exported entry point booted without diagnostic output. **Full suite is blocked at baseline `a7a901b`**: `main_menu.gd` reaches a missing `PreparationControls/Bulb` referenced by `house_hud.gd:149`; `headless.sh` detects the logged errors and exits 1. A direct `dollhouse_rotation.gd` run also logged that stale node and `_targeting_bulb` despite printing `PASS`; it is not counted as passing. The capture uses the existing live camera controls and does not exercise the broken preparation path.

**Review gate:** Request a fresh read-only Reviewer on the exact PR head through the host workflow, including scope, observation boundary, render evidence and the baseline failure. Developer evidence does not satisfy that gate.
