extends SceneTree

const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const House = preload("res://simulation/house_layout.gd")
const Preview = preload("res://observation/house_preview.gd")
const Projector = preload("res://observation/observation_projector.gd")

const TICK_USEC := 100
const ORDINARY_TICKS := 240
const CUE := Vector3i(-2, 0, 1)
const A := &"test_a"
const B := &"test_b"
const ORDINARY := [&"rest", &"read"]
const SHELF := Vector3i(0, 0, -2)
const READING_SPOTS := [Vector3i(-2, 0, 1), Vector3i(2, 0, 0), Vector3i(0, 0, -1)]
const REST_SPOTS := [Vector3i(-3, 0, 0), Vector3i(-4, 0, 1), Vector3i(3, 0, 1)]
const MOTIVES := {A: Runtime.Motive.UNDERSTAND_CUE, B: Runtime.Motive.KEEP_DISTANCE}
const SWAPPED := {A: Runtime.Motive.KEEP_DISTANCE, B: Runtime.Motive.UNDERSTAND_CUE}

var _failures := 0


func _initialize() -> void:
	var original := Loader.load_file(Loader.DEFAULT_PATH)
	var modified := Loader.load_file("res://tests/fixtures/modified_scenario.json")
	_check(original.error.is_empty() and modified.error.is_empty(), "both scenarios load")
	if _failures == 0:
		_test_authored_runtime(original.scenario)
		_test_ordinary_choices(original.scenario.cast)
		_test_dwell_priorities(original.scenario.cast)
		_test_reading_failures(original.scenario.cast)
		_test_motives(original.scenario)
		_test_avoiding_blocked_door(original.scenario.cast)
		var other := Runtime.new(modified.scenario.cast, _new_clock(21), {})
		_check(other._actors.keys() == [&"test_c"]
				and other._actors[&"test_c"].cell == Vector3i(2, 0, 1),
				"modified fixture supplies a different cast and start")
	if _failures == 0:
		print("PASS: authored contestant autonomy, seeded choices, legal movement, and preview isolation")
	quit(0 if _failures == 0 else 1)


func _test_authored_runtime(scenario: Dictionary) -> void:
	var clock := _new_clock(21)
	var runtime := Runtime.new(scenario.cast, clock, MOTIVES)
	_check(runtime._actors.keys() == [A, B], "authored cast IDs and order are retained")
	_check(runtime._actors[A].cell == Vector3i(-3, 0, 2)
			and runtime._actors[B].cell == Vector3i(1, 0, 1), "authored start cells are retained")

	var before := _snapshot(runtime)
	_check(not runtime.present_disturbance(Vector3i(-4, 0, -2))
			and not runtime.present_disturbance(Vector3i(3, 0, 4))
			and _snapshot(runtime) == before, "blocked and exterior cues are ignored")
	clock.advance(TICK_USEC)
	_check(runtime._actors[A].activity in ORDINARY and runtime._actors[B].activity in ORDINARY,
			"without a cue the actors choose ordinary activities")
	_check(runtime.present_disturbance(CUE), "walkable cue is accepted during ordinary activities")

	var crossed_door := false
	var saw_investigation := false
	for tick in range(40):
		var previous := _snapshot(runtime)
		clock.advance(TICK_USEC)
		for id: StringName in runtime._actors:
			var actor: Dictionary = runtime._actors[id]
			var from: Vector3i = previous[id].cell
			var to: Vector3i = actor.cell
			_check(House.is_walkable(to) and (from == to or House.can_step(from, to)),
					"tick %d contestant %s stays inside and takes at most one legal step" % [tick, id])
			crossed_door = crossed_door or House.room_at(from) != House.room_at(to)
		var investigator: Dictionary = runtime._actors[A]
		saw_investigation = saw_investigation or investigator.activity == &"investigate"
	_check(crossed_door, "ordinary movement uses the actual doorway")
	_check(saw_investigation and runtime._actors[A].activity in ORDINARY,
			"the investigation ends and ordinary activities resume without a new cue")


func _test_motives(scenario: Dictionary) -> void:
	var run := _trace(scenario.cast, 21, MOTIVES)
	_check(run == _trace(scenario.cast, 21, MOTIVES), "same seed and inputs repeat every state")
	_check(run == _trace(scenario.cast, 21, MOTIVES, true),
			"same simulation inputs repeat through pause and a faster speed")
	var swapped := _trace(scenario.cast, 21, SWAPPED)
	_check(run[0][A].cell == swapped[0][A].cell and run[0][B].cell == swapped[0][B].cell,
			"motive comparison keeps the environment and starting cells identical")
	_check(run[1][A].activity == &"investigate" and swapped[1][A].activity == &"avoid"
			and run[1][B].activity == &"avoid" and swapped[1][B].activity == &"investigate",
			"swapping only private motives reverses both actors' responses")
	var refuge: Array[Vector3i] = swapped[1][A].route
	_check(not refuge.is_empty() and House.room_at(refuge.back()) == &"study" and CUE not in refuge,
			"the avoidance route leads to the other room without passing the cue")
	var lead: Vector3i = run[2][A].cell
	_check(lead in [Vector3i(-3, 0, 1), Vector3i(-2, 0, 2)],
			"the investigation takes one of the two equally near leads")
	var other := _trace(scenario.cast, 22, MOTIVES)
	_check(other[2][A].activity == &"investigate" and other[2][A].cell != lead
			and other[2][A].cell in [Vector3i(-3, 0, 1), Vector3i(-2, 0, 2)],
			"another seed changes the lead, not the motive or activity")

	var plan := Preview.floor_plan(true, scenario.parameters.navigation_example_start,
			scenario.parameters.required_exit_id)
	_check(plan.keys() == ["rooms", "walls", "exits", "back_door", "stairs", "obstacles", "example_route"],
			"the player projection only contains static plan fields")
	_check(plan.example_route == House.route_to_exit(Vector3i(-3, 0, 2), &"front"),
			"the preview route is the fixed exit example, not either contestant's route")


func _test_avoiding_blocked_door(default_cast: Dictionary[StringName, Dictionary]) -> void:
	var cast := default_cast.duplicate(true)
	cast[A] = {"start_cell": House.BEDSIDE_SPOTS[1], "room_id": &"bedroom"}
	var clock := _new_clock(21)
	var runtime := Runtime.new(cast, clock, SWAPPED)
	var start: Vector3i = runtime._actors[A].cell
	# The only crossing to the refuge would go through the cue.
	_check(runtime.present_disturbance(Vector3i(-1, 1, -2)), "doorway cue is walkable")
	clock.advance(TICK_USEC)
	_check(runtime._actors[A].activity == &"avoid" and runtime._actors[A].route.is_empty()
			and runtime._actors[A].cell == start, "avoider stays put if no safe route exists")
	clock.advance(TICK_USEC)
	_check(runtime._actors[A].activity in ORDINARY, "waiting is a bounded response")


func _test_ordinary_choices(cast: Dictionary[StringName, Dictionary]) -> void:
	var run := _ordinary_trace(cast, 21, Scheduler.Speed.NORMAL)
	for speed: Scheduler.Speed in Scheduler.Speed.values():
		_check(run == _ordinary_trace(cast, 21, speed),
				"ordered ordinary decisions, dwell, and state replay at speed %s" % speed)
	var other := _ordinary_trace(cast, 22, Scheduler.Speed.NORMAL)
	var states := {}
	for event: Dictionary in run:
		if event.kind == &"contestant_state":
			states[event.tick] = event.details.active
	var shared_tick := false
	for tick in range(1, ORDINARY_TICKS + 1):
		for id: StringName in cast:
			var before: Dictionary = states[tick - 1][id]
			var after: Dictionary = states[tick][id]
			_check(House.is_walkable(after.cell) and (before.cell == after.cell
					or House.can_step(before.cell, after.cell)), "ordinary travel makes only legal steps")
			if after.get("action_tick") == tick:
				var peer: Dictionary = states[tick][B if id == A else A]
				shared_tick = shared_tick or peer.get("last_move_tick") == tick
	_check(shared_tick, "one contestant performs a sustained activity while the other moves")
	_test_activity_observations(cast, states)
	var decision_ticks := {}
	for id: StringName in cast:
		var choices: Array = run.filter(func(event: Dictionary) -> bool:
			return event.kind == &"decision" and event.details.contestant_id == id)
		decision_ticks[id] = choices.map(func(event: Dictionary) -> int: return event.tick)
		var destinations := {}
		var activities := {}
		var dwell_lengths := {}
		var continued_locally := false
		var next_choice_tick := 1
		for choice: Dictionary in choices:
			var state: Dictionary = states[choice.tick][id]
			var route: Array[Vector3i] = choice.details.route
			var reading: bool = state.activity == &"read"
			var goal: Vector3i = state.ordinary.target
			var dwell: int = state.ordinary.remaining
			_check(choice.details.reason == &"ordinary_routine" and choice.tick == next_choice_tick
					and route == House.find_route(state.cell, goal).slice(1)
					and dwell >= 12 and dwell <= 20 and not state.ordinary.holds_book,
					"ordinary choices start a shortest route with a bounded dwell and no book")
			var arrival: int = choice.tick + route.size()
			if reading:
				_check(goal == SHELF, "the first reading leg leads to the bookshelf")
				if arrival + 2 > ORDINARY_TICKS:
					break
				var pickup: Dictionary = states[arrival + 1][id]
				var onward: Dictionary = states[arrival + 2][id]
				_check(not states[arrival][id].ordinary.holds_book
						and pickup.cell == SHELF and pickup.ordinary.holds_book
						and pickup.get("gesture_tick") == arrival + 1
						and pickup.visible_gesture == &"picks_up_book"
						and pickup.ordinary.phase == Runtime.OrdinaryPhase.BOOK_IN_HAND,
						"the actor arrives, then actually acquires a book before choosing where to read")
				_check(pickup.get("facing") == Vector2i.RIGHT,
						"the pickup turns toward the bookshelf east of the access cell")
				goal = onward.ordinary.target
				_check(goal in READING_SPOTS and goal != SHELF and onward.ordinary.holds_book
						and onward.route == House.find_route(SHELF, goal).slice(1),
						"the book is carried on a shortest second leg to a separate reading spot")
				arrival += 2 + onward.route.size()
			else:
				_check(goal in REST_SPOTS, "rest uses a meaningful destination")
				continued_locally = continued_locally or route.is_empty()
			var end_tick := arrival + dwell
			if end_tick > ORDINARY_TICKS:
				break
			for tick in range(choice.tick, arrival + 1):
				_check(states[tick][id].get("action_tick") != tick,
						"sustained activity cannot start during either travel leg")
			for tick in range(arrival + 1, end_tick + 1):
				var at_spot: Dictionary = states[tick][id]
				_check(at_spot.cell == goal and at_spot.get("action_tick") == tick
						and at_spot.visible_action == (&"reading" if reading else &"resting")
						and states[tick - 1][id].ordinary.holds_book == reading,
						"every dwell tick executes at the destination, with a book for reading")
			_check(states[end_tick][id].ordinary.is_empty()
					and run.has({"tick": end_tick, "kind": &"ordinary_finished",
						"details": {"contestant_id": id, "activity": state.activity,
							"outcome": &"completed", "cell": goal}}),
					"completion occurs once the entire dwell has executed and releases the book")
			next_choice_tick = end_tick + 1
			destinations[goal] = true
			activities[state.activity] = true
			dwell_lengths[dwell] = true
		_check(destinations.size() >= 2 and activities.size() == 2 and dwell_lengths.size() > 1
				and continued_locally, "each contestant varies occupation and dwells again at a suitable spot")
	_check(_first_route(run, A) != _first_route(other, A),
			"changing only the seed changes the first ordinary route")
	_check(decision_ticks[A] != decision_ticks[B],
			"contestants with the same default motive do not choose in lockstep")


func _test_activity_observations(cast: Dictionary[StringName, Dictionary], states: Dictionary) -> void:
	var cameras := Projector.new(House.ROOMS.keys(), [])
	var blind := Projector.new([], [])
	for tick in range(ORDINARY_TICKS + 1):
		var actors: Dictionary[StringName, Dictionary] = states[tick]
		var frame := cameras._project_cameras(tick, actors)
		_check(blind._project_cameras(tick, actors).contestants.is_empty(),
				"activity has no projection without a source")
		for observation: Dictionary in frame.contestants:
			var actor: Dictionary = actors[observation.contestant_id]
			var moving: bool = actor.get("last_move_tick") == tick
			var expected: StringName = &"moving" if moving else &"stationary"
			if actor.get("action_tick") == tick:
				expected = actor.visible_action
			var pickup: bool = actor.get("gesture_tick") == tick
			var keys := ["contestant_id", "source", "tick", "location", "activity"]
			if actor.has("facing"):
				keys.append("facing")
			if pickup:
				keys.append("gesture")
			_check(observation.keys() == keys and observation.activity == expected
					and observation.get("facing") == actor.get("facing")
					and observation.get("gesture", &"") == (&"picks_up_book" if pickup else &"")
					and observation.location.keys() == ["room_id", "cell"],
					"camera projects only current physical actions, never plans, book state or timers")
		_check(frame.contestants.size() == cast.size(), "both contestants are covered indoors")


func _ordinary_trace(cast: Dictionary[StringName, Dictionary], seed_value: int,
		speed: Scheduler.Speed) -> Array[Dictionary]:
	var trace: Array[Dictionary] = []
	var clock := Scheduler.new(seed_value, TICK_USEC, 2, 4, Callable.create(trace, &"append"))
	var runtime := Runtime.new(cast, clock, {})
	clock.set_speed(speed)
	# Compare the same simulation time, also batching multiple ticks at faster speeds.
	var normal_usec := TICK_USEC * ORDINARY_TICKS
	clock.advance(normal_usec * 2 if speed == Scheduler.Speed.SLOW else normal_usec / (1 << speed))
	_check(clock.current_tick() == ORDINARY_TICKS and runtime._actors.size() == cast.size(),
			"each bounded run advances the whole cast for the same number of ticks")
	return trace


func _first_route(trace: Array[Dictionary], id: StringName) -> Array:
	for event: Dictionary in trace:
		if event.kind == &"decision" and event.details.contestant_id == id:
			return event.details.route
	return []


func _test_dwell_priorities(cast: Dictionary[StringName, Dictionary]) -> void:
	var clock := _new_clock(21)
	var runtime := Runtime.new(cast, clock, MOTIVES, {}, {A: 1})
	clock.advance(3 * TICK_USEC)
	var actor: Dictionary = runtime._actors[A]
	_check(actor.route.is_empty() and actor.ordinary.remaining > 0, "A is poised to dwell after a short trip")
	runtime.perceive_event(CUE, Runtime.Cue.TELEPHONE_RING, [A])
	clock.advance(TICK_USEC)
	_check(actor.activity == &"investigate" and actor.ordinary.is_empty(),
			"a witnessed cue is considered during dwell at the next decision")

	clock = _new_clock(21)
	runtime = Runtime.new(cast, clock, MOTIVES, {}, {A: 1})
	clock.advance(3 * TICK_USEC)
	runtime.perceive_event(CUE, Runtime.Cue.TELEPHONE_RING, [A])
	runtime.perceive_event(CUE, Runtime.Cue.STAGING_EVIDENCE, [A])
	clock.advance(TICK_USEC)
	_check(runtime._actors[A].activity == &"leave" and runtime._actors[A].ordinary.is_empty(),
			"voluntary departure still outranks an active cue and dwelling")


func _test_reading_failures(cast: Dictionary[StringName, Dictionary]) -> void:
	# Use actual progression to exercise interruptions before pickup, in hand,
	# and on the first Reading tick independently of the chosen route length.
	for phase: String in ["arrived", "book_in_hand", "reading"]:
		var clock := _new_clock(21)
		var runtime := Runtime.new(cast, clock, MOTIVES, {}, {B: 1})
		var actor: Dictionary = runtime._actors[B]
		if not _advance_to_book_phase(clock, actor, phase):
			continue
		runtime.perceive_event(CUE, Runtime.Cue.STARTLE, [B])
		if phase == "reading":
			runtime.perceive_event(CUE, Runtime.Cue.STAGING_EVIDENCE, [B])
		clock.advance(TICK_USEC)
		_check(actor.ordinary.is_empty() and actor.get("action_tick") != clock.current_tick()
				and actor.get("gesture_tick") != clock.current_tick()
				and actor.activity == (&"leave" if phase == "reading" else &"avoid"),
				"priority reactions clear the reading action and book without a false pickup or dwell")

	for failure: String in ["blocked_step", "missing_arrival", "missing_book"]:
		var trace: Array[Dictionary] = []
		var clock := Scheduler.new(21, TICK_USEC, 2, 4, Callable.create(trace, &"append"))
		var runtime := Runtime.new(cast, clock, MOTIVES)
		var actor: Dictionary = runtime._actors[B]
		var phase := "reading" if failure == "missing_book" else "approaching"
		if not _advance_to_book_phase(clock, actor, phase):
			continue
		var cell: Vector3i = actor.cell
		match failure:
			"blocked_step":
				actor.route.assign([Vector3i(1, 0, -1)]) # Desk, not a walkable step.
			"missing_arrival":
				actor.route.clear()
			"missing_book":
				actor.ordinary.holds_book = false
		clock.advance(TICK_USEC)
		_check(actor.cell == cell and actor.route.is_empty() and actor.activity == &""
				and actor.ordinary.is_empty() and actor.get("action_tick") != clock.current_tick()
				and actor.get("gesture_tick") != clock.current_tick()
				and trace.has({"tick": clock.current_tick(), "kind": &"ordinary_finished",
					"details": {"contestant_id": B, "activity": &"read", "outcome": &"failed", "cell": cell}}),
				"a failed step cannot teleport, emit an action or count as completion")


func _advance_to_book_phase(clock: Scheduler, actor: Dictionary, phase: String) -> bool:
	for tick in range(1, ORDINARY_TICKS + 1):
		clock.advance(TICK_USEC)
		if actor.activity != &"read":
			continue
		match phase:
			"approaching":
				if actor.ordinary.phase == Runtime.OrdinaryPhase.RETRIEVE and not actor.route.is_empty():
					return true
			"arrived":
				if actor.ordinary.phase == Runtime.OrdinaryPhase.RETRIEVE and actor.cell == SHELF:
					return true
			"book_in_hand":
				if actor.ordinary.phase == Runtime.OrdinaryPhase.BOOK_IN_HAND:
					return true
			"reading":
				if actor.get("action_tick") == tick and actor.ordinary.holds_book:
					return true
	_check(false, "fixture reaches reading phase: " + phase)
	return false


func _trace(cast: Dictionary[StringName, Dictionary], seed_value: int, motives: Dictionary,
		alternate_pacing := false) -> Array[Dictionary]:
	var clock := _new_clock(seed_value)
	var runtime := Runtime.new(cast, clock, motives)
	var initial := _snapshot(runtime)
	_check(runtime.present_disturbance(CUE), "the same valid cue reaches all actors")
	for id: StringName in initial:
		var actor: Dictionary = runtime._actors[id]
		_check(actor.motive == initial[id].motive and actor.cell == initial[id].cell
				and actor.activity == initial[id].activity and actor.route.is_empty(),
				"the circumstance input cannot set an actor's motive, action, or destination")
	var trace: Array[Dictionary] = [_snapshot(runtime)]
	if alternate_pacing:
		clock.set_paused(true)
		clock.advance(99 * TICK_USEC)
		_check(clock.current_tick() == 0 and _snapshot(runtime) == trace[0],
				"paused contestants neither decide nor move")
		clock.set_speed(Scheduler.Speed.FAST)
		clock.set_paused(false)
	for tick in range(1, 25):
		clock.advance(50 if alternate_pacing else TICK_USEC)
		_check(clock.current_tick() == tick, "each sample corresponds to one simulation tick")
		trace.append(_snapshot(runtime))
	return trace


func _new_clock(seed_value: int) -> Scheduler:
	return Scheduler.new(seed_value, TICK_USEC, 2, 4)


# Privileged test snapshots, never passed to presentation.
func _snapshot(runtime: Runtime) -> Dictionary:
	return runtime._actors.duplicate(true)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
