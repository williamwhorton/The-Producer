# Simulation boundary

This module owns simulation timing, event ordering, house routing, and prototype
contestant autonomy. It runs without a scene tree, renderer, HUD, or persistence.
The [house preview](../README.md) runs the scheduler and contestants and renders
the known floor plan and authorized live camera observations.

## House layout and routing (#29)

### Rowan House floor plans (#167)

Original geometry in [`house_layout.gd`](house_layout.gd), based on
[#186](../../docs/issue-186-residential-layout-research.md#rowan-house-concept-for-167)
and amended by [#239](https://github.com/williamwhorton/The-Producer/issues/239).
Each letter is one cell of the drawn footprint, including furniture cells.
Coordinates are `(column, floor, row)`; the street is at the bottom.

```text
          Ground (0)              Upper (1)
 column   -4 -3 -2 -1 0 1 2 3 4 5  -4 -3 -2 -1 0 1 2 3 4 5
 row -6    K  K  K  K D D D D W W   R  R  R  R B B B B B B
     -5    K  K  K  K D D D D W W   R  R  R  R B B B B B B
     -4    K  K  K  K D D D D W W   N  N  L  L L L L L L L
     -3    K  K  K  K H H H H S S   N  N  L  L L L L L L ^
     -2    P  P  P  P T T T T S /   M  M  M  M G G G G G .
     -1    P  P  P  P T T T T S v   M  M  M  M G G G G G .
      0    P  P  P  P T T T T S S   M  M  M  M G G G G G .
      1    P  P  P  P T T T T S S   M  M  M  M G G G G G .
      2    P  P  P  P T T T T S S   M  M  M  M G G G G G .
      3    .  .  E  E E E E E E E   .  .  .  . . . . . . .
      4                 exit
```

Ground: **P** Parlor, **T** Study, **E** Entry Hall, **S** Stair Hall,
**H** Rear Hall, **K** Kitchen, **D** Dining Room, **W** Powder Room.
Upper: **L** Landing, **M** Primary Bedroom, **G** Bedroom,
**N** en-suite, **R** Reading Room, **B** Shared Bathroom.
`v` and `^` are the lower and upper landings; `/` is the stair run below the
upper opening; `.` is outside the floor.

Doorways follow the front gallery into Parlor and Stair Hall. Parlor also
opens into Study, which has its own Stair Hall door. The back of the Stair
Hall serves the powder room and Rear Hall; Rear Hall reaches Kitchen and
Dining independently, and Kitchen and Dining also share a serving doorway.
Upstairs the Landing serves both bedrooms, Reading Room and Shared Bathroom;
the en-suite opens only into the Primary Bedroom. The ground powder room and
upstairs shared bath cluster on the right at the rear. The compact en-suite
sits directly above the Kitchen and uses a shower and combined WC/basin.

The default paid study suits two unrelated adults, each with a separate
bedroom and access to a shared bathroom. Four participants are an opt-in
occupancy and behavior test; this plan has no four-adult overnight arrangement.
The cutaway compresses floor height and renders the single flight on both
views. Furniture and architecture are original Godot primitives; doorway
gaps represent openings without a door-swing or latch simulation.

`find_route()` returns a shortest route by step count, including both endpoints,
or an empty array for invalid, blocked or unreachable endpoints. Callers can
exclude obstructed cells for a query without mutating the plan. The `front`
exit in the Entry Hall is an opening from `(3, 0, 3)` toward `(3, 0, 4)`;
`route_to_exit()` ends at the interior cell. An exterior cell is never a route
destination, and reaching the threshold does not decide whether someone leaves.

The single authored flight connects the Stair Hall `(5, 0, -1)` to the
Landing `(5, 1, -3)` in both directions.
Both landings must be walkable, one floor apart and connected by the prototype's
two-cell cardinal stair run with a clear approach and upper opening. Only that
edge changes floors. The cell under the rising treads cannot be traversed.
Simulation ticks move occupancy from one landing to the
other as a legal route step; the dollhouse animates the traverse between
consecutive camera observations and allows picking again after arrival.
Room bounds and furniture occupancy are floor-specific. The route model does
not implement door locks or actor collision avoidance.
The #145 placeholder furniture uses the same room-relative floor selection and
authored blocked footprints. Door mouths, stair approaches and reading
destinations stay walkable; decorative furniture adds no activity destination.

Both authored casts authorize camera and deliberately selectable microphone
coverage for every interior room and all four circulation zones (Entry Hall,
Stair Hall, Rear Hall and Landing). The exit threshold is part of the Entry
Hall; there is no exterior feed. An open stair flight is one acoustic adjacency, with the
same thresholds as a door. Ordinary cues stay local; loud cues cross one
connection without remote source attribution; very loud cues can reach the
house without attribution. Rooms do not become adjacent by stacking or through
multiple connections. Producer microphone reach is separate from contestant
perception: prepared effects retain their existing source-room witness rules.
The previous Parlor and Study device sites and Study natural timber candidates
still match their original cells. New rooms have no added installed device
sites. Existing portable placement uses walkable floor or the Parlor table
and Study desk; stair and furniture clearance still applies. Floor plans and
camera views carry no private cognition or hidden natural-board positions.

```sh
godot --headless --path game --script res://tests/house_navigation.gd
```

## Event scheduler (#28)

`event_scheduler.gd` implements the clock and live-trigger portion of the
[approved #17 pacing model](../../docs/issue-17-simulation-pacing.md):

- Construct with a seed, positive fixed tick duration (microseconds), and
  increasing fast/very-fast integer multipliers. Normal speed is 1×. There are
  no production defaults for duration or multipliers.
- A caller supplies elapsed time via `advance()` and applies pause/speed
  changes between calls. Speed changes how quickly ticks become due, not what
  a tick does. Pause discards elapsed time without clearing sub-tick progress
  from before the pause. No event pauses or slows the clock.
- Resolve each tick in order: pending manual live triggers first in submission
  order, then due autonomous events in registration order. Each trigger
  revalidates against current domain state immediately before execution, after
  any earlier trigger has resolved. Requests made during pause may be cancelled
  while paused; remaining requests are tried on the first update after resume.
  Running requests are tried on the next tick too.
- Only simulation code schedules autonomous work for future ticks. Resolvers
  cannot extend the current tick's batch. This is not a player API for timed
  or conditional triggers.

`advance()` does not publish raw events or logs to callers. Only explicitly
wired [headless development fixtures](#causal-trace-and-private-state-inspector-43)
can receive the private trace. Any future player view of live events must go through the approved
[observation boundary](../../docs/decisions/ADR-0004-producer-observation-boundary.md),
not the scheduler or test fixture.

Run from the repository root:

```sh
godot --headless --path game --script res://tests/scheduler.gd
```

On Godot `4.7.2.stable.official.ed1daf0bf`, this exited 0 with
`PASS: seeded scheduler ordering, tactical pause, live triggers, and speed invariance`.
The fixture compares ordered traces and final state for the same seed and
simulation-time inputs across reruns, elapsed-time chunks, speeds and pause
durations. A different seed changes actual results, not just metadata.
Same-version determinism is tested; cross-version determinism and save/load are
not claimed.

## Prototype contestant autonomy (#31, #133, #136)

`contestant_runtime.gd` consumes the validated cast from `ScenarioLoader` (#30)
without changing its IDs or starting cells. It schedules decisions in authored
cast order on the #28 clock and follows #29 routes one cell per tick. In the
absence of a cue, each actor uses the scheduler's seeded randomness to choose
an eligible ordinary intention. Resting takes one trip to a quiet spot, such
as the sofa-side area in the Parlor. Reading takes a trip to the walkable end
of the Study bookshelf, a physical pickup, and a separate trip to a reading
spot chosen after pickup. Both activities use the same shortest-route travel
and one- to three-tick stationary action. Each contestant advances their own
activity on the shared clock. The spots and weights are provisional.

The runtime checks each move and uses actual arrival to resolve the action.
Picking up a book records a held book; execution requires it before reading.
An interrupted, failed or finished activity clears its pending steps and sets
down any held book at the current cell. Loose books are not modeled and the
shelf has no stock limit. A failed pickup or unfulfilled travel leg does not
count as completion.

A simulation-only startle input names a walkable cell and the actual witnesses,
not a goal or chosen reaction. Each witness considers their latest startle once
at the next decision point after their current travel leg, before the
next ordinary step or during a dwell.
Voluntary departure still takes priority over cue response and ordinary activity.
Private placeholder motives favor
either investigating a nearby lead or avoiding the cue by taking refuge in the
a room away from the cue. If the cue blocks the only path to refuge, the avoider waits for
that reaction instead of crossing it. From #5, circumstances and motives
determine the response, and equally near investigation leads use the same
scheduler for tie-breaking. After the reaction, ordinary activity resumes.

The preview uses authorized camera data under ADR-0004 to display a pickup
caption at the bookshelf and **Reading** or **Resting** during the sustained
action. Plans, targets and timers stay private. `--show-navigation` draws the
fixed route example. With seed 22 and no orders, the scene replays show Mara
pick up a Study book at tick 9 and read in Dining at 27. Daniel picks up a
book at 47, takes the stairs at 59, reads beside the upstairs chair at 70,
then descends at 100. These destinations still require a book from the Study.

From the repository root:

```sh
godot --headless --path game --script res://tests/contestant_runtime.gd
```

Expect `PASS: authored contestant autonomy, seeded choices, legal movement, and preview isolation`.

## Private perception and memory (#32)

`perceive_event()` accepts a walkable event cell, a perceived cue category, and
the IDs of the contestants who actually witnessed it. The simulation or test
fixture supplies this list; being in the cast or visible to a producer camera
does not imply witnessing an event. An empty list changes nothing and an unknown
or departed ID rejects the delivery. The original `present_disturbance()` remains
the #31 shared fixture: it assumes all active contestants perceived the same startle.

Each witness keeps a private bounded history of the cue, cell and simulation
tick. Fear, stress, belief in a haunting, and suspicion of deliberate staging
are distinct. A startle raises fear without assigning a cause; apparent anomalous
evidence and signs of staging support separate suspicions that can coexist.
Synthetic chronic exposure raises that witness's effective stress baseline and
makes the same startle more frightening. Synthetic relief removes that chronic
stress without erasing the acute fear. Appraisal is not an action order: routes and motives
still govern decisions, including opposite reactions at identical fear.

The integer values, history cap and immediate synthetic relief are
implementation/test placeholders. See #35 below for the running temperature,
recovery and ring-specific familiarity fixture. The preview receives camera
observations without memories or appraisals.

```sh
godot --headless --path game --script res://tests/contestant_perception.gd
```

Expect `PASS: private witness memory, separate appraisals, autonomous decisions, and no preview leakage`.

## Selective evidence sharing and spoken dialogue (#33, #140)

`consider_sharing_evidence()` resolves one simulation-only contact opportunity
between two contestants for one cue category and evidence cell. The provisional
rule is directional: a speaker shares retained, first-hand anomalous or staging
evidence with a trusted contact; otherwise they withhold it. The constructor
accepts optional private setup data mapping each speaker ID to an array of
trusted IDs, empty by default. The preview gives `test_a` a trusted contact in
`test_b` using this same directional rule.

Only the listener gains a new memory, marked with the speaker's ID
(`reported_by`) and the receipt tick. This supports the relevant private theory
with the existing provisional appraisal, but is not a direct sighting, a
verified cause, or an order to react. It cannot be relayed as first-hand
evidence. The fixture exercises sharing in both directions, withholding, and
an uninvolved third contestant who learns nothing.

The #33 synthetic contact has no producer source. In the live runtime, a
contestant free to make a decision can choose to speak to a trusted contact
in the same room. They can also report a ring they heard firsthand. A report
uses the recipient's existing ring appraisal without simulating another ring,
startle or increase in familiarity.

Speech uses two short placeholder fragments on consecutive simulation ticks.
Priority reactions and departure can interrupt it; losing the intended
listener before completion prevents delivery. Completed claims go only to the
addressed listener and are not repeated to that listener while retained.
The current speech location can differ from the evidence location. All spoken
fragments go through the #41 room microphone projector at the time they are
spoken. Only attended intelligible words enter History, even when an
interruption or focus change leaves a partial line. Placeholder voices don't
establish speaker identification.

```sh
godot --headless --path game --script res://tests/contestant_sharing.gd
godot --headless --path game --script res://tests/live_speech.gd
```

Expect `PASS: selective evidence sharing, attributed memory, recipient isolation, and no public report`.

## Voluntary departure (#34)

At a decision point, when no route is in progress, a contestant weighs their
private reason to stay against evidence of staging and existing chronic stress.
The prototype follows #5's distrust example: fear alone never triggers quitting,
and a motivated contestant can stay despite fear and suspicion. The headless
fixture assigns `test_a` a weak reason to stay (weight 1) and `test_b` a strong
reason (weight 3, also the default). When staging suspicion is present, the
contestant tries to leave if twice that suspicion plus stress exceeds the stay
weight; a tie favors staying. These are provisional fixture values and criteria,
not final character motives or balance.

The runtime takes the named exit from the simulation caller (the fixture uses
the authored scenario's `required_exit_id`, `front`). If a route exists, leaving
uses the usual one-cell-per-tick movement and ends at the interior threshold.
The contestant is still an active occupant and can perceive events and share
evidence along the way. If already at the threshold, the choice can complete
that tick. With no valid route the contestant can still choose another activity.

On arrival, the runtime moves the contestant record from active occupancy to a
private archive under the same ID, preserving their memory and recording one
`voluntary_departure` with the exit ID and completion tick. The archived
contestant no longer receives perceptions, shares evidence, moves, or makes
decisions. This is an ordinary exit; no outside location, other fate, or season
resolution is simulated. Once a departed contestant is absent from the camera
snapshot, the preview removes their marker. It exposes no departure record.

```sh
godot --headless --path game --script res://tests/contestant_departure.gd
```

Expect `PASS: autonomous voluntary departure, legal exit travel, and active-cast isolation`.

## Prepared temperature and telephone ring (#35)

The runtime takes setup-only `thermostat_rooms` and an optional single
`telephone` (cell, disconnected state and prepared independent ringer). The
fixture models the physical means as installed capabilities. An unprepared room,
unknown setpoint, invalid phone location, connected phone or missing ringer
cannot be activated.

`queue_temperature()` and `queue_telephone_ring()` return scheduler tickets,
not success results. On the next running tick the existing scheduler validates
each action before execution, including after tactical pause. An invalid request
leaves the world unchanged; a valid temperature setting persists until changed.
A valid trigger emits a simulated audible event at the phone's cell and tick,
even in an empty room. The provisional hearing area is the source room only.
The ring has no speech or call semantics, and there is no audio playback in the
headless fixture.

Each tick samples the active contestant's occupied room before movement. Hot
and cold both set a stress target of 3 (comfortable: 0); current thermal load
moves by one point per tick toward that target. Restoring comfort or walking to
a comfortable room lowers the target, with gradual recovery. A ring resolves
before that tick's exposure sample, so only accumulated load can amplify it.
The first ring's fear spike is 2 plus current stress; each previous witnessed
ring reduces that spike by one, with familiarity capped at 2 and a minimum
spike of 1. It can raise current fear; fear decays by one on subsequent ticks.
Familiarity with the ring affects neither thermal load nor other cues.

The ring enters each witness's existing private memory. Provisional appraisal
preferences supplied by the cast fixture let one witness read the same sound
as anomalous and another suspect staging; an unspecified preference leaves the
cause unexplained. Existing motives and routes still govern decisions. A
witness who can act on the cue while still in the source room may visibly turn
toward the sound before moving. An occupant who has built up thermal load can
fan themselves or rub their arms when choosing their next ordinary activity.
The gestures represent physical actions sampled on the tick they occur. The
raw sound record and witness data remain inside the simulation. The audible
projection below can report a covered ring; it creates no listening focus or
transcript.

Run `godot --headless --path game --script res://tests/prepared_effects.gd`.
The paired runs use seed 21, 100 µs fixture ticks, the authored house and cast
plus one colocated skeptic, and the phone at `(-2, 0, 1)` in the parlor. Queue
the parlor setpoint during pause, cancel an extra ring, resume, and ring on
ticks 4 and 6. Compare comfortable, hot and cold runs and repeat the hot run
at 2× with the same tick inputs. Expected first-ring fear: 2 comfortable,
5 hot and 5 cold; repeated hot ring: 4. Separate runs verify no-witness and
post-departure isolation, invalid commands and recovery via both comfort reset
and leaving the room. All numbers and room-level hearing are fixture choices.

## Prepared creaky floorboards (#121)

Setup can supply walkable `Vector3i` coordinates in `creaky_cells`. An actual
step onto one of those cells emits one creak at the destination and movement
tick. The hearing fixture uses occupants of the source room after that tick's
movement, including the stepper. Each listener remembers the sound and can
experience one point of brief unease on first exposure. Familiarity is private
and specific to creaks; subsequent creaks are still heard and projected. This
provisional appraisal adds no stress, pending reaction, or acute emergence input.

House audio projects the cue only where authorized. The original two-room
regression fixture uses the eligible Parlor cell at `(-2, 0, 0)`, near the doorway.
In the normal preview, the player must prepare that patch first. Some ordinary routes
step on it; others reach their destination without touching it. With seed 21
and no orders, crossings in the first 40 ticks occur at ticks 5, 10, 23, 24 and
29. With the Parlor mic selected, the preview captions `Creak` without
marking a specific floorboard. Run the live-scene regression with
`godot --headless --path game --script res://tests/live_interventions.gd`
and the deterministic hearing and appraisal fixture with
`godot --headless --path game --script res://tests/creaky_floorboards.gd`.
P1 floorboards, P4 popping bulb and P5 overnight placement remain separate slices.

## Natural floorboards (#212)

The optional scenario `natural_floorboards` object holds `candidates` as
`[column, floor, row]` cells and an inclusive `count_range`. Candidates must
be distinct and walkable, in rooms the layout identifies as timber. Rowan
House provisionally draws one to three boards without replacement from four
Study candidates, including the existing preparation site as a possible
overlap. This puts the example on ordinary routes; frequent crossings can
make creaks repeat. The count and uniform draw are fixture choices, with
no global quota or final distribution. An omitted object means no natural
boards. The scenario seed and unchanged candidate order reproduce placement
on the pinned Godot version without advancing the simulation's random draws.

A successful step onto a natural board uses the same hearing, appraisal and
room-local audio path as a prepared board. If both apply to the step, one
creak is emitted and the development trace records both contributors. Natural
boards are separate from installations and do not generate psychic input.
The briefing mentions timber in the Study; the live cue gives no exact board,
source classification, visual marker or history.

## Private supernatural emergence (#36)

The live runtime evaluates emergence once per simulation tick after live
orders and contestant updates. It uses the stress of active occupants in their
pre-movement rooms, plus the intensity of actually witnessed acute startles
at the cue's source. An unwitnessed phone ring is still audible to the house
microphones, but supplies no psychic input. Fearful skeptics contribute too;
only belief in a haunting facilitates emergence.

The provisional fixture loses one prior energy point per room per tick (floor
zero), then adds the current stress and acute contributions. Only rooms with
positive energy are eligible: select the highest local energy plus five points
per local believer, breaking ties in house layout order. The house total plus
that local score gives the percentage chance, capped at 35%. A separate RNG
derived from the scheduler seed leaves contestant route tie-breaks intact.
One successful roll records an entity, its origin room, and the last witnessed
startle cell in that room if present. The simple place imprint can outlast
the buildup. Emergence doesn't spend energy, and manifestations have no energy
cost. Anchoring and the season result are separate. There is no player-facing
emergence feedback.

```sh
godot --headless --path game --script res://tests/supernatural_emergence.gd
```

The authored-house fixture sets the Parlor to hot on tick 1, rings the prepared
phone on tick 4, and restores comfort on tick 5. Seed 23 rolls 25 on tick 4;
the chance is 27 with belief and 22 without it. Using seed 8 for emergence
while keeping the same ordinary routes produces no entity in the 18-tick
window. Also check the `PASS` line
for same-seed replay at 2×, localized contribution and no observation leaks.

## Autonomous manifestation (#37)

The first entity tries to repel a lone occupant in its origin room, but
keeps quiet around groups or in an empty room. Before permanence, it also
needs positive energy in that room from the previous tick. Its only action is a knock at
the imprinted cell, or at the lone occupant's cell when no startle left an
imprint. The four-tick minimum between knocks is provisional. The entity never
moves through the house or responds to producer commands.

On each running tick, live orders resolve first; an existing entity then
considers occupancy before contestant movement. Emergence is evaluated at the
end of the tick, so a new entity can't act until a later tick. The knock uses
the existing startle appraisal with source-room witnesses: a witness may change
plans without learning the cause. Manifestation doesn't spend psychic energy;
a witness's startle can add to it through the usual path. The house microphones
can expose a brief `Knock` caption from the focused room, independent of camera
coverage. The cue gives no exact location, entity identity, cause, goal, or speech history. Entity decisions are visible
only in the private development trace.

```sh
godot --headless --path game --script res://tests/entity_autonomy.gd
godot --path game --script res://tests/live_interventions.gd
```

With identical orders to heat the Parlor, seed 1 emerges silently at tick 4
and knocks at tick 7; `test_b` chooses avoidance at tick 9 and leaves the
hot room a tick earlier than in the quiet control. The control uses emergence
seed 1181 and the same seed for ordinary activity. The headless fixture also
checks the group and empty-room constraints,
same-seed replay at 2×, and sound coverage. The scene fixture exercises the
live cue through the configured preview. These tests cover G-05, G-06 and
the approved S-03 direction.

## Permanent residency (#45)

`ContestantRuntime.has_established_haunting()` returns the binary simulation
outcome. The existing headless trace can inspect changes to anchoring; camera,
audio and History still receive only authorized evidence. See the [design rules
and provisional tuning](../../docs/systems/season-outcomes-and-continuity.md).

```sh
godot --headless --path game --script res://tests/haunting_outcome.gd
```

Seed 1 produces a temporary ghost at tick 4 and an autonomous knock at tick 7.
The fixture with threshold 4 becomes permanent at tick 8; the fixture with default
threshold 24 stays temporary and regresses after comfort is restored. After two
voluntary exits and 64 vacant ticks, the temporary ghost has zero energy and
fails the outcome check; the quiet resident stays capable and gains 64 net
energy with no orders or participant input.

## Contestant counterplay (#38)

An unexplained knock uses ordinary startle appraisal and records what the
source-room witness heard, without revealing who caused it. At their next
decision break, a distance-seeking contestant can take refuge while a curious
one can take the existing route to an investigation lead. The preview gives
`test_b` the curious motive and leaves `test_a` distance-seeking.

On reaching a knock lead, a contestant with two retained firsthand knock
memories from distinct ticks in that room tries a provisional ward: they raise
their hands. The attempt quiets this territorial entity for the next eight
ticks if it's in that room and another contestant is still there at the end of
the tick. The companion need not share the investigator's knowledge. A lone
attempt grants no protection. The ward neither removes the entity nor changes
psychic energy, and an active ward can't be extended. This is a prototype
countermeasure under G-02/G-06/G-07, with no final ritual or balance implied.

Cameras can show **Raises hands** regardless of the result. The cause of the
knock, private memories, investigation route, and ward outcome stay in the
simulation. Only authorized camera motion, gestures and house sound cues
reach the preview.

```sh
godot --headless --path game --script res://tests/contestant_counterplay.gd
godot --path game --script res://tests/live_interventions.gd
```

The seed-47 fixture heats the Parlor on tick 1, then issues no more orders.
`test_b` investigates on tick 16, and `test_a` avoids a knock on tick 30.
`test_b` tries the ward alone on tick 17 and with company on tick 33. Knocks
continue after the first attempt, are suppressed on ticks 34–41, and return
on tick 42.
The fixture also checks replay at 2× and a synthetic run without any cameras
or microphones, where the simulation resolves identically with no public evidence.

## Prepared bulb pop (#122)

The preview prepares one fixture in the Parlor at cell `(-3, 0, 1)`. A live
order checks availability on execution: the first valid order spends the
bulb and leaves the room dim. A completed physical replacement through the
trusted runtime action restores lighting but doesn't rearm the preparation.
There is no player repair action or automatic reset.

The pop and flash share one world event. The prototype limits contestant
hearing and sight to the source room and appraises the combined cue once per
witness through the existing acute-startle path. No witness or visible reaction
is required. Camera coverage independently gates the flash and persistent
lighting observations; house audio coverage independently gates the pop.
The fixture location, cue timing, sound, dimming and appraisal magnitudes
are provisional.

## Live producer observations (#39)

For each simulation run, the application can provide a new
`observation/observation_projector.gd` instance to `ContestantRuntime`. Pass the
validated scenario's `surveillance.camera_rooms` and the authorized house audio
rooms (`House.ROOMS.keys()` for this house). With no supplied projector, both
sources are disabled. Camera and audio coverage are independent.

- After advancing the simulation, call `camera_snapshot()`. Its tick and
  detached contestant records replace the previous frame. Each marker contains
  only the contestant ID, camera source, tick, room/cell and visible activity
  (stationary, moving, reading or resting). The optional `facing` is the physical
  horizontal heading after an executed step or turn. The optional `gesture`
  is a physical gesture on this tick. Executed speech can produce a visible
  speaking gesture even with the microphone off; the camera reports no words,
  listener or cause. A missing record means there is no current camera evidence.
  `dimmed_room_observations()` separately lists currently dimmed rooms with camera coverage.
- `focus_room()` sets the one room microphone. Ordinary sounds stay local,
  loud sounds can cross an authored doorway, and very loud sounds can reach
  any house room. Call `take_audible_events()` after each advance to consume
  the focused feed once. It includes sound kind, microphone source and tick,
  with location only when established. `current` means the latest simulation
  tick; `stale` means an earlier cue delivered in this batch. Changing focus
  clears the old live captions; it does not change the camera coverage.
- `take_bulb_flashes()` consumes camera-captured flashes once, using the same
  tick, location and freshness convention and the house camera source.
- The trusted speech input receives the simultaneous speech batch for one tick.
  Whispers or overlapping audible voices yield an indistinct caption; the
  prototype does not isolate voices or capture the remote side of a phone call.
  Executed room speech is captured independently of the visual gestures.
  The projector retains only intelligible
  words, with observation time and established attribution. Attested audible
  continuity can group consecutive lines; gaps split them. Dialogue records
  are in-memory for the current run and have no replay or missed-speech lookup.

```sh
timeout 60s godot --headless --path game --script res://tests/live_observations.gd
```

Expect `PASS: live camera motion and departure, localized ringing, coverage, and attended-only text`.

## Causal trace and private-state inspector (#43)

From the repository root, run the standalone developer fixture with the pinned
native Godot editor executable:

```sh
timeout 60s godot --headless --no-header --path game \
  --script res://tests/causal_trace.gd -- --print-trace --seed 21
```

The fixture writes one JSON record per line to stdout for 12 simulation ticks.
The first record includes the seed, engine version, and tick duration. Compare
two runs with seed `21`: their records should match byte for byte. With seed `22`,
the first random draw picks the other equally near investigation lead. Neither
seed changes `test_a`'s reason for investigating or `test_b`'s reason for leaving.
The trace shows the ring's witnesses, accepted/rejected trigger tickets in
resolution order, and the actual reason and result of each decision. Initial
and end-of-tick `contestant_state` entries retain detached private memory,
fear, stress, separate beliefs, routes and completed departures. Coordinates
appear as Godot vector strings and the private snapshots retain the existing
prototype enum values. The trace is a diagnostic, not a save/replay format.

The simulation only accepts a trace sink at scheduler construction in a
headless editor process. Other test fixtures can pass their own sink as the
final `Scheduler.new()` argument; it receives detached records as above.
The normal scene has no trace sink or CLI flag for enabling one. Player
camera, sound, and attended-history APIs still use only the observation projector.
The **Linux privacy check** export preset excludes `tests/` from its player
pack, and exported executables also lack the editor feature required by the
trace sink. To verify the pack and its startup, run the headless suite
(`bash game/tests/headless.sh`); no native export templates are required for
that pack check.
