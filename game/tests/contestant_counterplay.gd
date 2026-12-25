extends SceneTree

const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Projector = preload("res://observation/observation_projector.gd")
const House = preload("res://simulation/house_layout.gd")

const TICK_USEC := 100
const PARLOR := &"parlor"
const A := &"test_a"
const B := &"test_b"
const SEED := 67
const FIRST_ATTEMPT := 16
const PAIRED_ATTEMPT := 59

var _failures := 0
var _cast: Dictionary[StringName, Dictionary]


func _initialize() -> void:
	var loaded := Loader.load_file(Loader.DEFAULT_PATH)
	if not loaded.error.is_empty():
		push_error(loaded.error)
		quit(1)
		return
	_cast = loaded.scenario.cast
	var run := _run()
	_check(run == _run(House.ROOMS.keys(), House.ROOMS.keys(), true),
			"same seed and orders replay exactly at 2×")
	_check_reactions(run)
	_check_ward(run)
	_check_observations(run)
	if _failures == 0:
		print("Seed 67: lone ward fails on tick 16; paired ward suppresses knocks on ticks 60–67; knock returns on tick 70.")
		print("PASS: autonomous contestant counterplay, conditional ward, and observation isolation")
	quit(0 if _failures == 0 else 1)


func _run(camera_rooms: Array = House.ROOMS.keys(),
		audio_rooms: Array = House.ROOMS.keys(), fast: bool = false,
		split_after_ward: bool = false) -> Dictionary:
	var trace: Array[Dictionary] = []
	var clock := Scheduler.new(SEED, TICK_USEC, 2, 4, Callable.create(trace, &"append"))
	var projector := Projector.new(camera_rooms, audio_rooms)
	projector.focus_room(PARLOR)
	var runtime := Runtime.new(_cast, clock, {B: Runtime.Motive.UNDERSTAND_CUE},
			{}, {}, &"front", {"thermostat_rooms": [PARLOR]}, projector)
	var elapsed := TICK_USEC
	if fast:
		clock.set_speed(Scheduler.Speed.FAST)
		elapsed /= 2
	runtime.queue_temperature(PARLOR, Runtime.Temperature.HOT)
	var sounds: Array[Dictionary] = []
	var frames: Array[Dictionary] = []
	for tick in range(70):
		if split_after_ward and tick == PAIRED_ATTEMPT + 1:
			# The revised layout naturally sends both actors out together.
			# Isolate the lone-occupant opportunity while the real ward is active.
			runtime._actors[A].cell = Vector3i(2, 0, 2)
			runtime._actors[A].route.clear()
			runtime._actors[B].route.clear()
		clock.advance(elapsed)
		sounds.append_array(runtime.take_audible_events())
		frames.append(runtime.camera_snapshot())
	return {"trace": trace, "sounds": sounds, "frames": frames,
		"history": projector.attended_speech_history()}


func _check_reactions(run: Dictionary) -> void:
	var perceptions := _events(run, &"perception")
	_check(perceptions.size() >= 3 and perceptions[0].tick == 2
			and perceptions[0].details.witnesses == [A] and perceptions[2].details.witnesses == [B]
			and perceptions[0].details.cue == "UNEXPLAINED_KNOCK",
			"only the actual occupant perceives each unexplained knock")
	var reactions := _events(run, &"decision").filter(func(entry: Dictionary) -> bool:
		return entry.details.reason in [&"avoid_perceived_cue", &"investigate_perceived_cue"])
	_check(reactions.size() >= 3 and reactions[0].tick == 4
			and reactions[0].details.contestant_id == A
			and reactions[0].details.reason == &"avoid_perceived_cue"
			and not reactions[0].details.route.is_empty()
			and reactions[2].tick == 13 and reactions[2].details.contestant_id == B
			and reactions[2].details.reason == &"investigate_perceived_cue",
			"two actual witnesses choose different routes based on their own motives")
	_check(run.frames[13].contestants[1].location.room_id == PARLOR
			and not run.frames[13].contestants[1].has("gesture"),
			"one witnessed knock is not enough to attempt the ward")


func _check_ward(run: Dictionary) -> void:
	var attempts := _events(run, &"ward_attempt")
	_check(not attempts.is_empty() and attempts.front().tick == FIRST_ATTEMPT
			and attempts.front().details == {"contestant_id": B, "room": PARLOR, "reason": &"alone"}
			and attempts.has({"tick": PAIRED_ATTEMPT, "kind": &"ward_attempt",
				"details": {"contestant_id": B, "room": PARLOR, "reason": &"territorial_entity_suppressed"}}),
			"a lone investigator fails; the same investigator succeeds with a companion")
	var suppressed := _events(run, &"entity_wait").filter(func(entry: Dictionary) -> bool:
		return entry.details.reason == &"ward_active")
	_check(suppressed.map(func(entry: Dictionary) -> int: return entry.tick)
			== range(PAIRED_ATTEMPT + 1, PAIRED_ATTEMPT + 9), "only the successful attempt grants eight quiet ticks")
	var sound_ticks: Array = run.sounds.map(func(sound: Dictionary) -> int: return sound.tick)
	_check(sound_ticks == [2, 6, 11, 15, 19, 23, 27, 36, 40, 44, 48, 52, 57, 70],
			"knocks continue after failure, stay quiet after success, and return")
	var split := _run(House.ROOMS.keys(), House.ROOMS.keys(), false, true)
	var lone_frame: Dictionary = split.frames[PAIRED_ATTEMPT + 1]
	_check(lone_frame.contestants[0].location.room_id == &"entry_hall"
			and lone_frame.contestants[1].location.room_id == PARLOR
			and _events(split, &"entity_wait").any(func(entry: Dictionary) -> bool:
				return entry.tick == PAIRED_ATTEMPT + 2 and entry.details.reason == &"ward_active")
			and not split.sounds.any(func(sound: Dictionary) -> bool:
				return sound.tick == PAIRED_ATTEMPT + 2),
			"the active ward stays quiet with a lone occupant")
	_check(_events(run, &"entity_emerged").size() == 1
			and _events(run, &"live_trigger").size() == 1,
			"one entity remains and the only producer order is the original heat order")


func _check_observations(run: Dictionary) -> void:
	for tick in [FIRST_ATTEMPT, PAIRED_ATTEMPT]:
		var observation: Dictionary = run.frames[tick - 1].contestants[1]
		_check(observation.keys().size() == 7 and observation.facing is Vector2i
				and observation.gesture == &"raises_hands"
				and observation.contestant_id == B and observation.source == Projector.HOUSE_CAMERAS
				and observation.tick == tick and observation.location.room_id == PARLOR
				and observation.location.size() == 2 and observation.activity == &"moving",
				"both outcomes expose only the same physical gesture with normal camera fields")
	_check(run.frames[PAIRED_ATTEMPT].contestants[1].get("gesture") != &"raises_hands" and run.history.is_empty(),
			"gesture is current-tick only and produces no transcript")
	var blind := _run([], [])
	_check(blind.trace == run.trace and blind.sounds.is_empty() and blind.history.is_empty()
			and blind.frames.all(func(frame: Dictionary) -> bool: return frame.contestants.is_empty()),
			"no source means no public evidence and does not affect perception or outcome")


func _events(fixture: Dictionary, kind: StringName) -> Array:
	return fixture.trace.filter(func(entry: Dictionary) -> bool: return entry.kind == kind)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
