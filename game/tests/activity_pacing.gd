extends SceneTree
## Replay the #176 pacing measurements and compare #183 daytime and nighttime routines.

const House = preload("res://simulation/house_layout.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Projector = preload("res://observation/observation_projector.gd")
const Preparations = preload("res://simulation/skirmish_preparations.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Calendar = preload("res://simulation/scenario_calendar.gd")

const SEEDS := [21, 22, 47]
const SAMPLE_TICKS := 120
const RING_AFTER_TICK := 4
const TRACE_KINDS := [&"decision", &"reading_destination", &"book_retrieved", &"ordinary_finished",
	&"perception", &"live_trigger", &"entity_emerged"]

var _failed := false


func _initialize() -> void:
	if not OS.has_feature("editor") or DisplayServer.get_name() != "headless":
		printerr("Run activity pacing headlessly from the Godot development project.")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and args != PackedStringArray(["--print-trace"]):
		printerr("Usage: activity_pacing.gd [-- --print-trace]")
		quit(1)
		return
	var loaded := Loader.load_file(Loader.DEFAULT_PATH)
	if not loaded.error.is_empty():
		printerr(loaded.error)
		quit(1)
		return
	for seed_value: int in SEEDS:
		for mode: String in ["quiet", "ring"]:
			_measure(loaded.scenario, seed_value, mode, SAMPLE_TICKS, not args.is_empty())
		var night: Dictionary = loaded.scenario.duplicate(true)
		night.timing.start_second = 22 * Calendar.SECONDS_PER_HOUR
		var quiet := _measure(night, seed_value, "quiet", SAMPLE_TICKS, not args.is_empty())
		# Seed 22 now gives an ordinary upstairs rest after Daniel's book trip.
		var rest_room := &"bedroom" if seed_value == 22 else &"parlor"
		var resting_id := &"test_b" if seed_value == 22 else &"test_a"
		var rest_sample := _first_night_rest(quiet, resting_id, rest_room)
		_check(rest_sample > 0, "a quiet night gives voluntary rest in " + rest_room)
		if rest_sample > 0:
			var disturbed := _measure(night, seed_value, "ring", SAMPLE_TICKS,
				not args.is_empty(), rest_sample)
			var interrupted: bool = disturbed.trace.any(func(event: Dictionary) -> bool:
				return event.tick == rest_sample + 1 and event.kind == &"ordinary_finished" \
					and event.details.contestant_id == resting_id and event.details.outcome == &"interrupted")
			_check(interrupted == (rest_room == &"parlor"),
					"the prepared ring interrupts ongoing night rest locally, not in the upstairs Bedroom")
	# Preserve #176's matched comparison window, even if residency occurs earlier.
	_measure(loaded.scenario, 21, "quiet", 37, not args.is_empty())
	_measure(loaded.scenario, 21, "five_orders", 37, not args.is_empty())
	if not _failed:
		print("PASS: activity pacing samples, legal ordinary routes and replay at all speeds")
	quit(1 if _failed else 0)


func _measure(scenario: Dictionary, seed_value: int, mode: String, ticks: int, verbose: bool,
		ring_after := RING_AFTER_TICK) -> Dictionary:
	var run := _play(scenario, seed_value, mode, ticks, Scheduler.Speed.NORMAL, ring_after, false)
	for speed: Scheduler.Speed in Scheduler.Speed.values():
		_check(run == _play(scenario, seed_value, mode, ticks, speed, ring_after, true),
			"same seed and tick-indexed inputs reproduce trace and observations through pauses at every speed")
	var actors := {}
	for id: StringName in scenario.cast:
		var metrics := _participant(run, id)
		actors[scenario.dossiers[id].name] = metrics
		if mode == "quiet" and ticks == SAMPLE_TICKS:
			_check(metrics.camera.closed_activity_bouts.values().any(
				func(bouts: Array) -> bool: return bouts.max() > 3),
				"each quiet participant completes an occupation longer than the #176 baseline")
	if mode == "quiet" and ticks == SAMPLE_TICKS:
		_check(actors.values().any(func(metrics: Dictionary) -> bool: return metrics.ordinary_leg_ticks.has(0)),
			"quiet runs include someone staying at a suitable spot after reconsideration")
	var accepted := 0
	for event: Dictionary in run.trace:
		if event.kind == &"live_trigger" and event.details.accepted:
			accepted += 1
	_check(accepted == {"quiet": 0, "ring": 1, "five_orders": 5}[mode], "all fixture orders executed")
	_check((run.outcome == Runtime.Outcome.VICTORY) == (mode == "five_orders"),
		"the accepted #49 route reaches victory; control and single-ring samples do not")
	var listened := {}
	for sound: Dictionary in run.audio:
		_count(listened, sound.kind)
	print(JSON.stringify({"seed": seed_value, "input": mode, "ticks": ticks,
		"start_second": scenario.timing.start_second, "ring_after": ring_after if mode == "ring" else null,
		"normal_wall_seconds": ticks * scenario.timing.normal_tick_usec / 1_000_000.0,
		"outcome": Runtime.Outcome.keys()[run.outcome], "victory_tick": run.victory_tick, "accepted_orders": accepted,
		"focused_mic": run.mic, "audible_events": listened, "actors": actors}))
	if verbose:
		for event: Dictionary in run.trace:
			if event.kind in TRACE_KINDS:
				print(JSON.stringify(event))
		for camera: Dictionary in run.camera:
			print(JSON.stringify({"kind": "camera", "snapshot": camera.contestants}))
		for event: Dictionary in run.audio:
			print(JSON.stringify({"kind": "focused_audio", "event": event}))
	return run


func _play(scenario: Dictionary, seed_value: int, mode: String, ticks: int,
		speed: Scheduler.Speed, ring_after: int, pause_replay: bool) -> Dictionary:
	var trace: Array[Dictionary] = []
	var timing: Dictionary = scenario.timing
	var calendar := Calendar.new(timing.start_second, timing.calendar_seconds_per_tick)
	var clock := Scheduler.new(seed_value, timing.normal_tick_usec, timing.fast_multiplier,
		timing.very_fast_multiplier, Callable.create(trace, &"append"), timing.slow_divisor)
	var setups := Preparations.new()
	if mode != "quiet":
		setups.set_prepared(&"phone", &"parlor", true)
	if mode == "five_orders":
		for room: StringName in [&"parlor", &"study"]:
			for effect: StringName in [&"thermostat", &"floorboards", &"bulb"]:
				setups.set_prepared(effect, room, true)
	var projector := Projector.new(scenario.surveillance.camera_rooms, House.ROOMS.keys())
	var mic := &"study" if mode == "five_orders" else &"parlor"
	projector.focus_room(mic)
	var runtime := Runtime.new(scenario.cast, clock, scenario.motives, scenario.trusted_contacts, {},
		scenario.parameters.required_exit_id, setups.runtime_setup(), projector,
		scenario.parameters.additional_reading_spots, Runtime.DEFAULT_ANCHOR_THRESHOLD, [], calendar)
	clock.set_speed(speed)
	if mode == "five_orders":
		# Preserve the short #49 route for this activity comparison.
		runtime._emergence._check_interval = 1
		runtime._emergence._anchor_threshold = 24
		clock.set_paused(true)
		runtime.queue_temperature(&"parlor", Runtime.Temperature.HOT)
		runtime.queue_temperature(&"study", Runtime.Temperature.HOT)
		runtime.queue_telephone_ring()
		runtime.queue_bulb_pop(&"parlor")
		runtime.queue_bulb_pop(&"study")
		clock.advance(timing.normal_tick_usec)
		_check(clock.current_tick() == 0, "paused orders wait")
		clock.set_paused(false)
	var camera := [runtime.camera_snapshot()]
	var audio: Array[Dictionary] = []
	var victory_tick := 0
	var elapsed: int = [timing.normal_tick_usec, timing.normal_tick_usec / timing.fast_multiplier,
		timing.normal_tick_usec / timing.very_fast_multiplier, timing.normal_tick_usec * timing.slow_divisor][speed]
	for tick in ticks:
		if mode == "ring" and tick == ring_after:
			runtime.queue_telephone_ring()
		if pause_replay and tick in [ring_after, 60]:
			clock.set_paused(true)
			clock.advance(elapsed * 100)
			_check(clock.current_tick() == tick and runtime.camera_snapshot() == camera.back(),
				"paused wall time never advances dwell, motion or queued disturbances")
			clock.set_paused(false)
		clock.advance(elapsed)
		camera.append(runtime.camera_snapshot())
		audio.append_array(runtime.take_audible_events())
		if victory_tick == 0 and runtime.outcome() == Runtime.Outcome.VICTORY:
			victory_tick = clock.current_tick()
	_check(clock.current_tick() == ticks, "sample resolves exactly one tick per step")
	return {"trace": trace, "camera": camera, "audio": audio, "mic": mic,
		"outcome": runtime.outcome(), "victory_tick": victory_tick}


func _first_night_rest(run: Dictionary, id: StringName, room: StringName) -> int:
	for event: Dictionary in run.trace:
		if event.kind == &"contestant_state":
			var actor: Dictionary = event.details.active[id]
			if (actor.ordinary.get("night_rest", false) and actor.get("action_tick") == event.tick
					and House.room_at(actor.cell) == room):
				return event.tick
	return 0


func _participant(run: Dictionary, id: StringName) -> Dictionary:
	var decisions := {}
	var finishes := {}
	var targets := {}
	var next_cell: Variant = null
	var previous_cell: Variant = null
	var leg_lengths: Array[int] = []
	var movement_ticks := 0
	var ordinary_move_ticks := 0
	var next_step_is_ordinary := false
	var was_night_rest := false
	var room := &""
	var room_ticks := 0
	var room_stays := {}
	var transitions := {}
	var night_rest_ticks := 0
	for event: Dictionary in run.trace:
		var data: Dictionary = event.details
		if event.kind == &"contestant_state":
			var actor: Dictionary = data.active.get(id, data.departed.get(id, {}))
			var cell: Vector3i = actor.cell
			if actor.get("action_tick") == event.tick and was_night_rest:
				night_rest_ticks += 1
			was_night_rest = actor.ordinary.get("night_rest", false)
			if previous_cell != null and cell != previous_cell:
				_check(House.can_step(previous_cell, cell) and cell == next_cell,
					"each move is legal and follows the previously selected step")
				movement_ticks += 1
				ordinary_move_ticks += int(next_step_is_ordinary)
			previous_cell = cell
			next_cell = actor.route.front() if not actor.route.is_empty() else null
			next_step_is_ordinary = not actor.ordinary.is_empty()
			var new_room := House.room_at(cell) if id in data.active else &""
			if new_room != room:
				if room != &"":
					_append(room_stays, room, room_ticks)
					if new_room != &"":
						_count(transitions, "%s>%s" % [room, new_room])
				room = new_room
				room_ticks = 0
			if event.tick > 0 and room != &"":
				room_ticks += 1
		elif data.get("contestant_id") == id:
			if event.kind == &"decision":
				_count(decisions, "%s:%s" % [data.reason, data.activity])
			elif event.kind == &"ordinary_finished":
				_count(finishes, "%s:%s" % [data.activity, data.outcome])
			if (event.kind == &"decision" and data.reason == &"ordinary_routine") \
					or event.kind == &"reading_destination":
				# The onward route is traced before _begin removes its starting cell;
				# the initial decision is traced after _begin.
				var steps: Array = data.route.slice(1) if event.kind == &"reading_destination" else data.route
				var goal: Vector3i = previous_cell if steps.is_empty() else steps.back()
				_check(steps == House.find_route(previous_cell, goal).slice(1),
					"ordinary legs take shortest legal paths")
				leg_lengths.append(steps.size())
				_count(targets, "%s %s" % [House.room_at(goal), goal])
	return {"choices": decisions, "ordinary_ends": finishes, "ordinary_leg_ticks": leg_lengths,
		"night_rest_ticks": night_rest_ticks,
		"ordinary_targets": targets, "move_ticks": movement_ticks, "ordinary_move_ticks": ordinary_move_ticks,
		"crossings": transitions,
		"closed_room_stays": room_stays, "open_room_stay": [room, room_ticks],
		"camera": _camera_metrics(run.camera, id)}


func _camera_metrics(camera: Array, id: StringName) -> Dictionary:
	var bouts := {}
	var previous := &""
	var length := 0
	var parlor_order_ticks := 0
	var parlor_order_ticks_during_activity := 0
	# Only an actual camera caption at an end-of-tick sample counts as dwell.
	for index in camera.size():
		var current := &""
		for actor: Dictionary in camera[index].contestants:
			if actor.contestant_id != id:
				continue
			if actor.activity in [&"reading", &"resting"]:
				current = actor.activity
			# A live order runs before the next tick's movement. Count only
			# observations with that next tick still inside the sample.
			if index < camera.size() - 1 and actor.location.room_id == &"parlor":
				parlor_order_ticks += 1
				parlor_order_ticks_during_activity += int(current != &"")
		if current != previous:
			if previous != &"":
				_append(bouts, previous, length)
			length = 0
			previous = current
		length += 1
	return {"closed_activity_bouts": bouts,
		"open_activity_bout": [previous, length] if previous != &"" else [],
		"parlor_order_ticks": parlor_order_ticks,
		"parlor_order_ticks_during_activity": parlor_order_ticks_during_activity}


func _count(counts: Dictionary, key: String) -> void:
	counts[key] = counts.get(key, 0) + 1


func _append(groups: Dictionary, key: String, value: int) -> void:
	var values: Array = groups.get_or_add(key, [])
	values.append(value)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failed = true
		push_error("FAIL: " + description)
