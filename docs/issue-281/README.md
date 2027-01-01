# Rowan House preparation resources (#281)

Both authored Rowan House scenarios start with **23 preparation points** and **6 units of abstract kit space**, configured in each scenario's `preparation_resources` block. These are provisional values: 23 points preserves the historical Parlor + Study replay loadout (21 points) with room for one retained doll (2 points). A scenario that omits the block keeps legacy preparation behavior for older authored scenarios and fixtures. An explicit block accepts nonnegative whole numbers, including zero. Neither the initial catalogue nor the budget depends on the cast.

| Capability | Points per unit | Kit space per retained unit | Supported in this slice |
| --- | ---: | ---: | --- |
| Creaky floorboards | 3 | 2 | Drag to eligible timber or stair tread; passive |
| Remote thermostat | 4 | 2 | Drag to an authored wall control; remote Hot, Cold, or Normal |
| Remote phone ring | 3 | 2 | Drag to the house phone; the existing ringer and disconnection are installed together |
| Popping bulb | 2 | 1 | Drag to an authored light; one pop |
| Porcelain doll | 2 | 2 | Retain for the existing one-change nightly placement when available |

Dropping a fixture capability installs it directly using points. Dropping onto the same installed site removes it and refunds its points. `+` retains a unit in the kit and `−` refunds a retained unit, releasing both points and space. Invalid drops and canceled drags leave the inventory unchanged. Installed units occupy physical sites; retained units occupy abstract kit space. Natural floorboards use neither. Start freezes acquisition and refunds, including any unspent points. Results → New Skirmish creates a separate, fresh scenario.

The current runtime offers no nightly installation of retained infrastructure or bulb reset. Only the retained doll is usable in the existing checkpoint. Its preview can be cleared without consuming stock; explicit commit moves one acquired unit from kit to the house. One doll may be staged through the existing operation. This slice leaves multi-action nights, recovery, relocation, and prepared bulb resets for later integration. The live bulb is spent when the existing scheduler actually executes the pop, including when an ordinary light replacement later restores illumination.

## Rendered evidence

Godot 4.7.2, Linux/X11, OpenGL Compatibility. These are rendered viewport captures from the replay below, driven by synthetic input with dummy audio.

| Desktop client | Installed allocation | Retained allocation | Other inspected states |
| --- | --- | --- | --- |
| 1248×768 | [0 points, empty kit](issue-281-1248x768-installed.png) | [13 points, full kit, zero installations](issue-281-1248x768-retained.png) | [Fixture targeting](issue-281-1248x768-targeting.png), [nightly proposal](issue-281-1248x768-nightly.png) |
| 1600×900 | [0 points, empty kit](issue-281-1600x900-installed.png) | [13 points, full kit, zero installations](issue-281-1600x900-retained.png) | [Paused order](issue-281-1600x900-paused.png) |

```sh
godot --headless --path game --editor --import
godot --path game --display-driver x11 --audio-driver Dummy --resolution 1248x768 --script res://tests/initial_preparation_resources.gd -- --scenario-seed=21 --screenshots
godot --path game --display-driver x11 --audio-driver Dummy --resolution 1600x900 --script res://tests/initial_preparation_resources.gd -- --scenario-seed=21 --screenshots
bash game/tests/headless.sh
```

New captures are written to `game/.godot/issue-281-<width>x<height>-<state>.png`. Add `--record-evidence` after `--screenshots` to refresh the checked-in captures. The replay advances the checkpoint to the opening minutes to exercise nightly preparation quickly; normal gameplay keeps the authored time.

Both rendered replays and the full headless suite passed; the suite includes the privacy export, pack content verification and isolated player boot. The separate `godot --headless --path game --script res://tests/strategic_pacing_trace.gd -- --matrix baseline spaced` replay passed for seeds 21, 22, and 47.
