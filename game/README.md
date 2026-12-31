# The Producer — production project

[#27](https://github.com/williamwhorton/The-Producer/issues/27) starts the
production Godot project. [ADR-0002](../docs/decisions/ADR-0002-engine-and-presentation-approach.md)
provisionally selects Godot 4, GDScript and a fixed-angle 3D orthographic view.
The [approved prototype-first roadmap](../docs/roadmap.md) defers MVP scope
(#20). The projects under `spikes/` are experiments, not dependencies or
production content. The playable prototype uses the authored two-floor Rowan House.

See the [asset inventory and sourcing checks](../docs/asset-provenance.md)
for the prototype's graphics, typography, audio and provenance records.

## Launch and inspect

Use the pinned **Godot `4.7.2.stable.official.ed1daf0bf`** executable on Bazzite
Linux. From the repository root, with `godot` on `PATH`:

```sh
godot --version
godot --headless --path game --editor --import --quit
godot --path game
```

The provisional native game window minimum is **1248×768 client pixels**
([#251](https://github.com/williamwhorton/The-Producer/issues/251)). This gives
the current HUD and dollhouse 20% more room on each axis than the **1040×640**
logical canvas while keeping the same layout and aspect ratio. On a small
display the minimum shrinks proportionally to fit the available work area,
accounting for window decorations (with a conservative panel/title-bar
allowance on Wayland, where those extents are unavailable). Fractional display
scaling can round the native client by a pixel. This is a prototype sizing
choice, not a supported-display or distribution-platform requirement.

1. The window opens to **The Producer** title screen. **Load Game** is disabled.
   **Settings** offers the same effect mute and reduced-flash options as **F6**;
   they apply until you exit the game. Choose **New Game** to open **The Rowan
   House Study** briefing. Read the cover
   story and private production objective, open **Participant dossiers** for
   Mara Ellis and Daniel Shaw, then choose **Continue to preparation**.
   The Parlor and Study are in front; the Kitchen, Dining Room and Powder Room
   are behind them. Find **EXIT** in the furnished Foyer beside **STAIRS UP**
   and **BACK DOOR** in the Kitchen. Use the floor selector to inspect both
   bedrooms, the Shared Bathroom off the Landing, the Master Bathroom
   off the Master Bedroom, and the Reading Room furnished as a home office.
   See the [dimensioned as-built plans](simulation/rowan-house-plan.md).
   The clock and live camera markers appear when you choose **Start skirmish**
   or **Start paused**.
2. After starting, the footer reads **Mic off**. Mara wears a rust-colored coat
   and has a narrow silhouette; Daniel is taller and wears blue-green. Their
   stride, facing and poses show the latest visible actions. A participant
   absent from the latest camera snapshot has no figure.
3. The toolbar shows the scenario day and time. The house light softens and
   cools at night. Click **Pause** to freeze the calendar and latest camera
   view. **Resume** continues from that point without catching up on paused
   wall time. Choose **Slow**, **Normal**, **Fast**, or **Very Fast**. The
   **Start paused** option lets you plan and confirm orders before the first tick.
4. Left-click an exposed floor, contestant or prepared fixture. A compact
   contextual menu opens and the footer names that target's room as the
   microphone focus. In preparation or live play, hover to highlight one target,
   hold **Alt** for all visible interactive targets, or press **H** to toggle the
   same highlight without holding a key. Press **H** again to return to ordinary
   hover highlighting (or release **Alt** if using hold alone). The toggle stays
   on through navigation, menu dismissal and the switch to live play for this
   run. Live fixtures highlight only while their prepared action is available.
5. Use **Rotate left** and **Rotate right** above the floor selector to turn
    the orthographic view by a quarter turn. Near exterior walls are cut low
    at each angle. Right-drag to pan and scroll to zoom. The mic remains in the
    selected room even offscreen or when a selected contestant walks away. Click the
   background or press **Esc** to dismiss the menu without changing focus.
   Navigation and selection also work while paused.

**New Game** and **New skirmish** draw a new seed. The briefing and
results show the run's seed. For reproduction, launch with
`godot --path game -- --scenario-seed=21` and repeat the same orders at the
same ticks. The override also applies to **New skirmish** in that launch.
On seed 22 with no orders, Mara takes a book from the Study and reads in Dining
around 08:16. Daniel reads upstairs around 08:56. Bathroom fixtures are scenery.

For QA, bypass the title screen with `godot --path game res://main.tscn`.
The import command prepares the local dossier portraits. No asset downloads,
plugins, or runtime services are needed.

See the [house viewport comparison for #252](../docs/issue-252-viewport-evidence.md)
for same-window captures and measured magnification.

For the four-participant Rowan House playtest (#168), run from the repository root:

```sh
godot --headless --path game --editor --import --quit
godot --path game -- --scenario-seed=21 --rowan-house-four
```

Choose **New Game** to see Mara Ellis, Daniel Shaw, Leena Rao and Owen Price
in the briefing's **Participant dossiers**. The launch flag selects that
authored fixture for the session, including **New skirmish**. The four-person
briefing marks it as a QA fixture; there are two bedrooms suitable for two
unrelated overnight participants, with no assumed bed sharing. Without the
flag, the game starts the two-participant residential study.

**Playtest evidence (Godot `4.7.2.stable.official.ed1daf0bf`):**

| Replay | Two participants | Four participants |
| --- | --- | --- |
| Seed 21, no equipment, through tick 160 | Both read or rest; first shared cell at tick 32; active | All four read or rest; Owen and Leena descend at ticks 11 and 12; first shared cell at tick 18; active |
| Seed 21, five orders from the skirmish outcome walkthrough below | Study speech at ticks 9–11; first manifestation at tick 10; victory at tick 34 | Same observed speech and outcome timing |
| Controlled voluntary departure, seed 21 | Mara exits through the Foyer at tick 8 | Leena descends and leaves by the Foyer at tick 14 |
| Parlor heat only | Seed 67: Daniel's lone ward fails at tick 16; successful ward at 59 | Seed 65: Daniel wards successfully at tick 85 with company, then fails alone at tick 95 |

In both casts' ward replays, a successful ward suppresses the following eight
entity opportunities. In the seed-21 quiet comparison, every participant ended at
zero stress and belief. With five orders, all ended at stress 3 except Owen
at 0; belief remained 0 at victory, with no ward gesture. These are fixture observations, not balance
targets. In the departure check, a QA cue and low stay motivation isolate the
existing exit decision; after the actor leaves, the camera target disappears
and the run remains active. Victory and abandonment both allow a clean restart.

The full suite (`bash game/tests/headless.sh`) includes both cast replays and
controlled four-person conversations. Two disjoint pairs stay isolated across
rooms; switching mic focus captures only subsequent intelligible fragments.
Reciprocal and same-listener offers mask both speakers; no claims or transcript
are recovered. With unmasked speech only the addressee appraises the report.
If the listener departs mid-report, the mic retains the fragment it actually
heard, but the listener does not receive a completed claim.

```sh
godot --path game --audio-driver Dummy --single-window --script res://tests/rowan_house_cast.gd --quit-after 2400 -- --scenario-seed=21 --screenshots
godot --path game --audio-driver Dummy --single-window --script res://tests/rowan_house_cast.gd --quit-after 2400 -- --scenario-seed=21 --rowan-house-four --screenshots
```

Both graphical replays passed on OpenGL Compatibility. Inspected
`game/.godot/issue-168-{2,4}-*-plan.png` captures of the two floors, as well as
shared-cell figures, Study room-mic history and the new exit approach.
The replay drives the controls and clock
programmatically, with viewport mouse events for figure picks. Physical mouse
operation and audible playback were not assessed.

### Participant presentation (#182, #235)

This provisional style uses angular, flat-colored miniatures that share the
house's lighting. A lowered posture indicates resting; a light open book and
downward head angle show reading. Travel has a stride and the heading of the
step just taken. A speaking gesture appears only on a visible participant who
actually speaks. A turn or raised hands is observable evidence, with no mood,
intention, or cause label. Select a figure's body to open its context and dossier.
Figures sharing a cell are drawn side by side for selection; their actual room
and cell are unchanged. During same-room travel, click the visible body. At a
doorway, the figure becomes selectable on reaching the destination side, so a
click cannot tune the mic to a room the picture hasn't entered. During a stair
flight the figure does not take room clicks. Doll placement still checks the
latest observed occupancy, independently of the visible figure.

- Seed **47**, no equipment: at about **09:04**, Mara rests while Daniel reads
  in the Parlor. With **Mic · Parlor**, observe their book exchange at 09:05–09:06.
  With **Mic · Study**, the actions still occur and the Parlor words are missed.
- Seed **21**, no equipment: from about **08:25**, the pair shares a Parlor cell.
  Pause and click each figure at default zoom and after scrolling in. Switch
  floors: the figures disappear upstairs and the mic stays in the selected room.
- Seed **21**, only the Parlor ringer: queue the ring before starting time.
  Mara turns before changing course; Daniel does not match the turn. Follow
  the Study exchange around **08:07–08:08** with the Study microphone already
  selected. History attributes the words to the room mic.
- Seed **22**, no equipment: Daniel heads upstairs around **08:47** and reads
  there around **08:56**. Change floors without retuning the mic.

The camera interpolates the last executed step over the next tick interval
(0.5 seconds at Normal), using only consecutive authorized observations and
legal walking edges or the authored stair flight. Gait and turns follow that
same playback clock and stop in place on pause. The upper cutaway shows the
figure only on its exposed part of the flight. Missing coverage removes the
figure immediately. Catch-up displays only the newest segment, so a slow
frame or fast playback can skip brief poses; the camera does not queue old
motion, dialogue, or actions.

Changes of gesture and occupation blend into the next pose. Seat transfers
keep discrete chair/floor support at the observed tick while the upper body
blends; there is no sit-down or stand-up footwork through the chair. The
provisional gait does not lock feet to individual treads. There is no facial
or eye tracking, lip reading, or carried-book display between pickup and
reading. Daytime and nighttime rest use the same poses.

The bodies, clothing and book are original The Producer / William Whorton
placeholders built from Godot primitives. See `participant-miniatures` in the
[asset manifest](../docs/asset-manifest.json) for provenance and terms.

### Skirmish preparation (#149)

Every new skirmish starts with no preparations installed. Once in preparation, pan,
zoom, and switch floors at your leisure. **Participant dossiers** opens the same
authored research cards available from participant markers after starting.

Choose an effect under **Prepare fixture**, then click a teal-highlighted
physical target. Select that effect again and click an amber target to undo
its preparation. Change floors while targeting to see eligible sites upstairs;
press **Esc** to cancel. The nightly doll still uses drag-and-drop.

| Effect | Provisional sites and live use |
| --- | --- |
| Creaky floorboards | Authored exposed timber patches on both floors and a stair tread. Creaks on actual footsteps and traversal only. |
| Remote thermostat | Parlor, Study and upper Landing wall controls. Each starts comfortable; choose its zone's setpoint live. |
| Disconnected phone ringer | One fixed Parlor telephone; its prepared ringer does not connect a call. |
| Popping bulb | Overhead lights in Parlor, Study, Kitchen, Dining, Stair Hall and Landing; existing lamps in both bedrooms and Reading Room. Each prepared bulb can be popped once. |

You can install any combination, including none. This slice has no setup
timer or financial budget. **Start skirmish** commits the choices and starts
normal play at tick zero. **Start paused** commits the same choices and waits
for **Resume**. Tune the room mic intentionally after starting.
Preparations cannot be added or removed during play. After results, **New
skirmish** returns to the briefing and a fresh setup. Choose **Main Menu**
on results to return to the title screen.

### Skirmish outcome (#51)

Victory is confirmed when the haunting becomes permanent. The cameras continue
in observation-only mode, with the same focus, history and playback controls.
**View results** is available immediately. Before victory, **Abandon…** asks for
confirmation and shows a distinct abandoned result if confirmed.

To reproduce victory, use seed 21:

```sh
godot --path game -- --scenario-seed=21
```

1. Choose **New Game**, continue from the briefing, then use **Prepare fixture**
   to select and target the **Creaky floorboards**, **Remote thermostat** and
   **Popping bulb** in each of Parlor and Study. Prepare the **Disconnected
   phone ringer** at the red Parlor phone.
2. Choose **Start paused** to hold at **Day 1 · 08:00** (tick 0). Using **Confirm for resume** for
   each action, queue **Set hot** in Parlor then Study, **Ring disconnected
   phone** and **Pop prepared bulb** in Parlor, then **Pop prepared bulb** in Study.
   Expect **Orders (5)** and a still-bright house until resuming.
3. Resume with the Study microphone focused. Both rooms dim at tick 1. Watch the
   participants and listen for a knock without a visible source or a new player order.
    Expect **VICTORY / HAUNTING ESTABLISHED** at tick 34 (Day 1 · 08:27).
   Selecting either room still focuses it but offers no intervention.
   **View results** confirms victory.
4. Choose **New skirmish**. Continue through the briefing, verify no preparation
   is installed, and start without equipment. On the same seed, ordinary activity
   continues and the skirmish is still active at tick 80. **Abandon…** with
   confirmation gives a distinct result and another clean restart.

The same route and contrast are covered in a bounded main-scene test:

```sh
godot --headless --path game --script res://tests/skirmish_outcome.gd
godot --path game --single-window --script res://tests/skirmish_outcome.gd -- --scenario-seed=21 --screenshots
```

The graphical test saves briefing/dossier captures as `game/.godot/issue-49-*.png`
and queue, aftermath and results captures as `game/.godot/issue-51-*.png`.

### Two floors and stairs (#144)

1. Start the skirmish, pause, select the **Study** floor, and use the lower-right floor selector
   to choose **Upper floor**. Both bedrooms, the two bathrooms, Landing
   and Reading Room are displayed. **Mic · Study** stays in the footer, and the Study
   contextual menu closes. The Reading Room has a chair and bookcase.
   Click the reading chair for its contextual label
   and to retune the mic to **Reading Room**. Switch back to **Ground floor**:
   the mic remains upstairs until you click a ground-floor target.
2. With `--scenario-seed=22` and no orders, Daniel takes a book at tick 47,
   ascends the hall stair at tick 59, reads beside the chair at tick 70,
   and descends at tick 100. Switch to **Upper floor** by tick 58 on
   **Normal**; the floor view and mic stay where you set them.
3. To see those states without waiting on the live clock, run:

   ```sh
   godot --path game --script res://tests/second_floor.gd --quit-after 1200 -- --screenshots
   ```

   Expect `PASS: two-floor traversal, camera selection, offscreen microphone,
   acoustics and witnesses` and `game/.godot/issue-144-*.png` captures for the two
   views, chair, stair crossings and upstairs reading. The test uses controlled
    acoustic and intervention inputs as well as the seed-22 ordinary
    replay. Stair adjacency uses the same qualitative audio rules as doors
   ([details](simulation/README.md#house-layout-and-routing-29)).

Both bedrooms' and bathrooms' furniture and the upstairs bookcase are scenery.
Click exposed floor to focus those rooms; the scenery itself has no contextual
actions or Alt highlight. Contestants still get their books from the Study.

### Live prepared effects (#42, #122)

To try all the live effects below, prepare the thermostat, phone ringer and
bulb in the **Parlor**, then start the skirmish. Select the exposed floor for
the installed equipment, or the blue thermostat, red phone or pale raised bulb
for just that fixture.
Choose **Set hot**, **Set cold**, **Set comfortable**, or **Ring disconnected
phone**, then confirm.
Each confirmed order retains its target and reaches the scheduler on the next
running tick. While paused you can confirm several orders, then open **Orders**
to select and cancel one. Pending orders do not execute until the simulation
resumes.

The thermostat readout shows the producer's setpoint. Watch for a hand raised
near the face or arms held across the chest after sustained exposure;
changing the setpoint alone does not guarantee a visible response. The phone's
**BRRING!** cue can be captured with the mic in the Parlor, even if the room
is empty. A nearby witness may turn toward the sound and change course.

Choose **Pop prepared bulb** and confirm to see a brief flash and persistent
Parlor dimming on the cameras. The Parlor mic can localize the pop; the Study
mic captures a sharp pop without marking a source. The Bedroom and Bathroom
mics and the upstairs Reading Room mic are not adjacent to the Parlor and
miss the pop. The HUD shows **Bulb: spent**
in the Parlor menu and stops offering the order.
The repair transition is exercised by the tests; the preview has no repair control.

### Room surveillance (#41)

**History** opens the attended conversation records. The phone ring itself is
an environmental sound; only a contestant's actual intelligible speech can
enter History.

To hear autonomous speech (#140), launch `godot --path game -- --scenario-seed=21`, prepare just the
Parlor ringer and floorboards (matching the relevant parts of the original
fixture), then choose **Start paused**. Select the Parlor
floor, choose **Ring disconnected phone**, and click **Confirm for resume**.
Select the Study floor, dismiss the context with **Esc**, and
resume at **Normal**. Listen for “I heard a phone
ring.” and “It was in the Parlor.” in the Study at ticks 9 and 10. Open **History**
to reread both lines. If you leave the microphone in the Parlor through
tick 11, the conversation is missed; selecting Study afterward does not
recover it. The lines are temporary captions, without recorded voices.

The following test uses the actual preview and the same producer order. With
graphics enabled, it saves `game/.godot/issue-140-caption.png` and
`game/.godot/issue-140-history.png`:

```sh
godot --path game --script res://tests/live_speech.gd --quit-after 500 -- --screenshots
```

The separate #41 controlled acoustic fixture still exercises whispers,
adjacent speech and other capture cases:

```sh
godot --path game --script res://tests/room_surveillance.gd --quit-after 500 -- --screenshots
```

The fixture exits automatically and writes `game/.godot/issue-41-context.png`
and `game/.godot/issue-41-history.png`. The first shows locally captured speech
with known attribution; the second shows records at 08:00, 08:03 and 08:04.
The 08:03 speech is unattributed; whispers, missed speech and environmental sounds are
absent. The spoken words and very-loud category are exercised with QA inputs.
The scene smoke test also compares local, adjacent and house-wide reach from
the Dining Room across actual doors:

```sh
godot --path game --script res://tests/smoke.gd -- --show-navigation --screenshots
```

This saves the overview, room selections and seed-22 reading frame to
`game/.godot/issue-143-*.png`.

### Static navigation preview (#29)

```sh
godot --path game res://main.tscn -- --show-navigation
```

Follow the cyan line from near the front of the Parlor through its front
doorway into the Foyer to the marked exit. Click the line inside the
Foyer: room selection works through the overlay. The ordinary launch shows the same openings
without the line. This is a fixed route example, not an actor's intent or a
player movement control. See the [authored layout](simulation/README.md#house-layout-and-routing-29).

### Authored scenario (#30, #49)

The preview loads [`scenarios/house_preview.json`](scenarios/house_preview.json)
on startup. It references the existing `preview_house` topology by ID and
defines the study briefing, participant IDs and starting cells, camera
coverage for all rooms, and the exit and origin of the static route example.
The final interview is a cover-story detail. There is no countdown or
automatic failure at that time. Cells are
`[column, floor, row]`; `0` is ground and `1` is upstairs. A start must be inside the named
room, clear of furniture, and able to reach the named exit's interior threshold.
Every room must appear once in `surveillance.camera_rooms`. A failed load
reports the file and the offending field (or JSON line) and exits nonzero.
Optional `parameters.additional_reading_spots` lists walkable, exit-connected
cells eligible for the existing read-after-pickup activity.

In the live preview, click a contestant marker and choose **View dossier** (#141).
The fixed card presents authored pre-contest research separately from live
captions and History. Close it with **Close dossier**, Escape, or another
world selection. Opening or closing it leaves the selected microphone room and
manual playback state alone.

An optional `cast[].dossier` object supplies `name`, `age` (whole years),
`sex`, `occupation`, `background`, and a `portrait` texture under
`res://scenarios/portraits/`. Add `known_hook` only when the intake research
documents one. The reserved value `porcelain_doll_fear` displays as a documented
fear of porcelain dolls and is required on the participant named by
`nightly_doll_for`. Other hook text is displayed as written and does not qualify
for the doll placement. If a scenario supplies a `briefing` (`title`, `premise`,
`surveillance`, `objective`), every participant needs a dossier. Older test
fixtures can omit both. Malformed supplied cards fail scenario validation.
Optional `cast[].motive` (`keep_distance` or `understand_cue`) and
`cast[].trusted_contacts` (other participant IDs) set initial conditions for
existing behavior and evidence sharing. These inputs are separate from the
player's dossier and camera data. The illustrated portraits are provisional.

These are authored scenario inputs, not a save format. The preview starts the
existing deterministic runtime with this cast and camera coverage. The
[modified test fixture](tests/fixtures/modified_scenario.json) uses the same
house with a different cast and a route example that starts in the study; it
is not used at startup or offered as another playable property.
The [original activities fixture](tests/fixtures/original_activities.json) keeps
the Parlor/Study activities and timing for the prepared-effects and dialogue
regressions.

### Scenario calendar and pacing (#178)

The optional `timing` object in the scenario JSON allows independent changes
to calendar compression and playback cadence. Omitted fields use the Rowan
House defaults below. The calendar starts on Day 1; dawn fades in 06:00–07:00
and dusk fades out 18:00–19:00. The live clock and attended dialogue timestamps
use the same calendar. The cooler nighttime key light leaves the ambient fill
and local effects such as room dimming in place.

| Setting | Provisional Rowan House value | Meaning |
| --- | ---: | --- |
| `start_second` | 28800 | Seconds after midnight at tick zero (08:00) |
| `nightly_checkpoint_second` | 7200 | Provisional seconds after midnight for the nightly pause (02:00) |
| `calendar_seconds_per_tick` | 48 | In-world seconds per completed scheduler tick |
| `normal_tick_usec` | 500000 | Active wall microseconds per tick at Normal |
| `slow_divisor` | 2 | Slow takes twice as much wall time per tick |
| `fast_multiplier` | 2 | Fast resolves twice as many ticks per wall second as Normal |
| `very_fast_multiplier` | 4 | Very Fast resolves four times as many ticks per wall second |

The **15-minute day at Normal** is an experimental preview setting. That is
30 minutes at Slow, 7½ at Fast, and 3¾ at Very Fast for a full 24-hour cycle.
From 08:00, the first midnight is after about 10 minutes on Normal or 2½
minutes on Very Fast. These are active, unpaused times at ordinary frame rates.
For an hour-long calendar calibration, setting `calendar_seconds_per_tick` to
`12` with the same wall cadence gives a full in-world day in 3,600 active wall
seconds at Normal. The test advances those elapsed seconds deterministically
with no orders; this is a calibration example, not an ordinary-play duration
measurement or a scenario timer.

Calendar settings do not change movement, activity dwell, or supernatural
progression in ticks. The scheduler resolves the same seed and orders confirmed
at the same ticks in the same order at every speed. At faster speeds, several
ticks can resolve between rendered frames, compressing opportunities to
observe brief events. The existing five-order seed-21 route still wins at
tick 34 (17 seconds at Normal), well before the hour-long ordinary-play aim.
Later pacing work needs representative playtests and tuning of activity and
emergence rates; changing compression alone cannot make the current victory
route longer. Victory is immediate and takes precedence over the nightly pause.

```sh
godot --headless --path game --script res://tests/scenario_calendar.gd --quit-after 1200
godot --path game --audio-driver Dummy --single-window --script res://tests/scenario_calendar.gd --quit-after 1200 -- --screenshots
```

The rendered test writes `game/.godot/issue-178-day.png` and
`game/.godot/issue-178-night.png` using the main scene with controlled elapsed
time. Expect warmer daylight at Day 1 · 08:00 and a cooler but readable
house at Day 1 · 23:59.

### Nightly rounds and preparation (#180, #184, #218)

An active skirmish pauses at the next configured nightly checkpoint. The
default 08:00 start reaches **Round 1 complete** at **Day 2 · 02:00** (about
11¼ active minutes on Normal, 5⅝ on Fast, or about 2 minutes 49 seconds on
Very Fast). Each subsequent round ends one
calendar day later. The round view shows the day/time and round number, with
optional access to the same attended dialogue as live **History**.

Choose **Continue to nightly preparation**. Both screens can stay open
indefinitely with the world frozen. Rowan House offers one provisional minor
change per night, and Mara's dossier makes a porcelain doll available for
nightly placement. Hold **Drag porcelain doll** and release over a green
preview. The doll snaps to open floor grid cells, the Parlor table or the
Study desk. Walls, stairs, unsupported furniture, and occupied space block
placement. Right-drag pans and scrolling zooms; use the floor selector before
dragging, or **1 / 2** while holding the doll.

Drag again to reposition the proposal, or press Esc or **Clear proposed
placement** to discard it. Invalid or pending drops spend nothing.
**Stage doll and resume** stages one doll for the rest of the skirmish;
**Resume without a change** spends no slot. Participants can notice the result
when they reach the same or a neighboring cell in that room. The placement
itself is unseen; discovery and reactions are conditional.

The normal simulation runs
through the configured one-hour window (02:00–03:00 in Rowan House), then
continues without another pause. The selected speed, microphone, queued orders
and ongoing simulation persist. If a boundary falls between world ticks, the
partial tick is preserved; pending orders resolve at the first ordinary tick
after resuming. Victory still takes effect as soon as the scenario earns it.

```sh
godot --headless --path game --script res://tests/nightly_checkpoint.gd --quit-after 1200
godot --path game --audio-driver Dummy --single-window --script res://tests/nightly_checkpoint.gd --quit-after 1200 -- --screenshots
```

The rendered fixture saves checkpoint and window captures as
`game/.godot/issue-184-*.png` and contrasting spatial drops as
`game/.godot/issue-218-*.png`.

## Boundaries

| Path | Responsibility in this slice |
| --- | --- |
| `main.tscn`, `main.gd` | Load the scenario, commit player preparations on start, route HUD time and intervention orders to the runtime, and send the known floor plan and authorized observations to the world view. |
| `observation/` | Project the producer-known floor plan and, separately, the runtime's [authorized live evidence](simulation/README.md#live-producer-observations-39) under ADR-0004/0005. |
| `world/` | Preview geometry, observed contestant markers, camera, lighting, cutaway and target picking. Picks emit the target, its room and the world-space menu anchor. |
| `ui/` | Room focus, contextual equipment and orders, time controls, live captions and attended history. |
| `scenarios/` | Local authored scenario input; no gameplay scene or saved state. |
| `simulation/` | Scenario validation and [private seeded scheduler, authored house topology, routing, and contestant runtime](simulation/README.md). |
| `persistence/` | Reserved for save/load and campaign state. No save API, format or storage is chosen or used. |

The preview uses local Godot scenes/scripts only. It runs the authored cast's
autonomous movement and decisions. Marker removal is exercised by
the headless live-dollhouse test with a controlled
[voluntary departure fixture](simulation/README.md#voluntary-departure-34).

## Smoke checks

From the repository root on Bazzite, with the pinned native `godot` above on
`PATH`, run the same check as [GitHub Actions](../.github/workflows/godot-headless.yml):

```sh
bash game/tests/headless.sh
```

CI verifies the official Linux x86_64 archive checksum before running this
script on Ubuntu 24.04. The script checks the full engine version, keeps Godot's
output visible, and fails on a nonzero exit, a 60-second command timeout, or a
Godot error in the logs. It includes these scene and foundation checks:

```sh
godot --headless --path game --editor --import
godot --headless --path game --quit-after 2
godot --headless --path game --script res://tests/smoke.gd
godot --headless --path game --script res://tests/smoke.gd -- --show-navigation
godot --headless --path game --script res://tests/scheduler.gd
godot --headless --path game --script res://tests/house_navigation.gd
godot --headless --path game --script res://tests/scenario_loading.gd
godot --headless --path game --script res://tests/skirmish_preparation.gd --quit-after 1200
godot --headless --path game --script res://tests/second_floor.gd
godot --headless --path game --script res://tests/live_dollhouse.gd
godot --headless --path game --script res://tests/live_interventions.gd
godot --headless --path game --script res://tests/room_surveillance.gd
```

The first two commands should exit successfully without script/scene errors.
The smoke test loads the configured main scene and checks the active orthographic
camera, pan/zoom, room picking, furniture occlusion, background dismissal,
door openings and nearby walls, the opt-in route, Dining reading,
microphone reach and observation of the Parlor effects from the Kitchen. Expect exit 0 and
`PASS: configured main scene, room picking, pan/zoom, doorway, exit, and route overlay`.
The scheduler test runs separately from the scene; expect exit 0 and
`PASS: seeded scheduler ordering, tactical pause, live triggers, and speed invariance`.
The scene-free navigation test expects exit 0 and
`PASS: house cells, doorway constraints, shortest routes, and exit threshold`.
The scenario test loads both JSON files, checks that the modified parameters
change the static route, and rejects invalid references and locations. Expect
exit 0 and `PASS: authored and modified scenarios, reference, location and dossier validation`.
The skirmish test exercises the normal main scene twice with different choices.
Expect `PASS: frozen setup, dossier, invalid placements, removal, start and distinct live effects`.
For rendered captures in `game/.godot/issue-149-*.png`, run
`godot --path game --script res://tests/skirmish_preparation.gd --quit-after 1200 -- --screenshots`.
The live-dollhouse test checks projected position, orientation and pose, clock
controls, private-state isolation, departure, and same-cell selection.
Expect exit 0 and `PASS: live dollhouse poses, time controls, observation isolation and same-cell selection`.
The live-interventions test checks target availability, confirmation and
cancellation, first-tick execution on resume, and source-projected ring and
contestant reactions. Expect exit 0 and
`PASS: live prepared targets, confirmed orders, cancellation, pause, and visible reactions`.
The disposable `spikes/` are not used as substitutes. Headless checks do not
verify rendered output.
To repeat the scene smoke test with graphics enabled and the route visible, run
`godot --path game --script res://tests/smoke.gd -- --show-navigation`.

## Recorded evidence for the #27 preview

- On Bazzite `45.20261117.1` (Kinoite), using the pinned executable above,
  editor import and headless launch completed without script/scene errors.
  The smoke test printed `PASS` both headlessly and with graphics enabled.
- `godot --path game --quit-after 120` launched the configured scene on the
  X11 display at 1040×640, using the Compatibility renderer on an NVIDIA
  GeForce RTX 3080 Ti (OpenGL 3.3, NVIDIA 620.70.06).
- Inspected in-window captures of the initial preview, each room selected,
  and the selection cleared after a desk click. The captures showed both
  rooms and their furnishings, a gold highlight only on the selected floor
  with the matching HUD label, and original floor colors after clearing.
  Input was injected into the real window's Godot viewport; physical mouse
  verification and Creative Director acceptance remain separate.
