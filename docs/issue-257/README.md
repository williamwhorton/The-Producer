# Unified gameplay controls — #257

The functional slice follows the Creative Director’s [#256 approval](https://github.com/williamwhorton/The-Producer/issues/256). The room dock reserves a 288-unit strip; Overview refits to the remaining view when the dock opens or closes. Equipment is shown directly when it fits. Overflow groups by floor-qualified room and scrolls within the bottom strip. The room filter operates on equipment only.

## Evidence

Godot 4.7.2 on Linux, X11, NVIDIA RTX 3080 Ti / OpenGL Compatibility. The native replay measured a 1248×768 minimum and a 3840×2056 maximized client on the 3840×2160 display at scale 1.0. Additional rendered replays ran at 1600×900.

`bash game/tests/headless.sh` passed, including the Linux privacy export, the exported-pack content check and the isolated player boot with no diagnostic output. Some headless replays reported non-failing Godot ObjectDB cleanup warnings.

**Separate historical probe:** `godot --path game --resolution 1600x900 --audio-driver Dummy --script res://tests/opening_pacing_window.gd -- --scenario-seed=21` verified the seed, loadout, five orders, tick-zero start and Study microphone. It reached victory at tick 37 but did not capture the `Knock` expected by the historical #172 timing assertion. This probe is outside the headless suite; the required caption privacy and outcome replays passed. The cause of the historical timing mismatch was not verified against a clean baseline.

| Criterion | Verification |
| --- | --- |
| Shell and camera | `game_window.gd` drives native resize/maximize/restore and dock open/close. `dollhouse_rotation.gd` exercises four orientations on both floors, with pan, zoom, fixture picking and portable placement. |
| Dossiers and observation | `contestant_dossiers.gd` exercises physical participant picks, the known-dossier route, and attributed recent dialogue (local intelligible words included; whispered and unattributed words excluded). `room_surveillance.gd` and `live_speech.gd` cover partial hearing, history gaps and source ambiguity. |
| Direct orders | `live_interventions.gd` checks multiple pending orders, individual cancellation, first-tick execution and persistent spent/replaced state. `second_floor.gd` clicks the downstairs bulb control while viewing and listening upstairs; the camera and microphone stay fixed. |
| Preparation and results | `skirmish_preparation.gd` exercises compatible/incompatible drops, removal, floor switching during the drag, staircase and upper fixtures, and the nightly proposal and commit. `rowan_house_multi_day.gd` exercises two authored nights per cast; `skirmish_outcome.gd` exercises victory and explicit abandonment. |
| Equipment density | `intervention_bar.gd` checks 27 distributed controls on four floors (six to eight rooms per floor, including a basement), and 40 controls across ten rooms. It drives every group and action, including overflow, at 1248×768 and 1600×900. All geometry is the existing Rowan House. |

### Rendered comparison

The baseline frames were retained from the earlier [#271 audit](../issue-271/README.md). Captures and replay output are local to this worktree under `game/.godot/`. The captures were inspected after rendered replay. They use synthetic input and dummy audio.

| At 1248×768 | Before | After | Observed |
| --- | --- | --- | --- |
| Initial setup | `issue-251-x11-setup.png` | `issue-257-x11-setup.png`, `issue-257-2-bulb-targeting.png` | The anchored overlay and competing footer hint give way to a dock, an installation legend, and highlighted matching fixtures. |
| Paused observation | `issue-251-x11-live.png` | `issue-257-x11-live.png`, `issue-257-x11-minimum-collapsed.png` | The room details no longer cover the house; the collapsed dock recovers width. |
| Nightly preparation | `issue-251-x11-nightly.png` | `issue-257-x11-nightly.png`, `issue-257-2-landing-proposal.png` | The same inventory dock offers the doll. The upper-floor proposal, clear/commit buttons and floor navigation are separately visible. |

Other inspected captures include `issue-257-x11-checkpoint.png`, `issue-257-x11-results.png`, `issue-51-two-orders.png` (new 1600×900 outcome replay), `issue-257-dossier-attributed-dialogue.png`, `issue-257-distributed.png` and `issue-257-concentrated.png`. The history and queue are docked; the round-end and results views are deliberate phase transitions.

```sh
bash game/tests/headless.sh
godot --path game --display-driver x11 --audio-driver Dummy --single-window --script res://tests/game_window.gd --quit-after 850 -- --scenario-seed=21 --screenshots
godot --path game --resolution 1248x768 --audio-driver Dummy --script res://tests/skirmish_preparation.gd --quit-after 850 -- --screenshots
godot --path game --resolution 1600x900 --audio-driver Dummy --script res://tests/skirmish_outcome.gd --quit-after 850 -- --scenario-seed=21 --screenshots
godot --path game --resolution 1600x900 --audio-driver Dummy --script res://tests/contestant_dossiers.gd --quit-after 850 -- --screenshots
godot --path game --resolution 1600x900 --audio-driver Dummy --script res://tests/intervention_bar.gd --quit-after 950 -- --screenshots
godot --path game --resolution 1248x768 --audio-driver Dummy --script res://tests/intervention_bar.gd --quit-after 850 -- --screenshots
```

Replaying the inventory density test at another size overwrites its same-named captures. Independent exact-head review and human acceptance are separate from these developer checks.
