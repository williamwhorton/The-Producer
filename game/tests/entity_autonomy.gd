extends SceneTree

const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Projector = preload("res://observation/observation_projector.gd")
const House = preload("res://simulation/house_layout.gd")

const TICK_USEC := 100
const PARLOR := &"parlor"
const STUDY := &"study"
const A := &"test_a"
const SEED := 21

var _failures := 0
var _cast: Dictionary[StringName, Dictionary]


func _initialize() -> void:
	var loaded := Loader.load_file(Loader.DEFAULT_PATH)
	if not loaded.error.is_empty():
		push_error(loaded.error)
		quit(1)
		return
	_cast = loaded.scenario.cast
	var run := _run(SEED)
	var control := _run(SEED, false, [PARLOR, STUDY], false, 1181)
	_check(run == _run(SEED, true), "the private trace and observations replay at 2×")
	_test_manifestation(run, control)
	_test_constraints(run)
	if _failures == 0:
		print("Fixture: seed 21 emerged on tick 10 and knocked on tick 11; test_a took refuge in the Study earlier than in the quiet control.")
		print("PASS: autonomous territorial action, producer conflict, and observation isolation")
	quit(0 if _failures == 0 else 1)


func _run(seed_value: int, fast: bool = false, audio_rooms: Array = [PARLOR, STUDY],
		add_companion := false, emergence_seed := -1) -> Dictionary:
	var cast := _cast.duplicate(true)
	if add_companion:
		cast[&"companion"] = cast[A].duplicate()
	var trace: Array[Dictionary] = []
	var clock := Scheduler.new(seed_value, TICK_USEC, 2, 4, Callable.create(trace, &"append"))
	var projector := Projector.new(House.ROOMS.keys(), audio_rooms)
	projector.focus_room(PARLOR)
	var runtime := Runtime.new(cast, clock, {}, {}, {}, &"front",
			{"thermostat_rooms": [PARLOR]}, projector)
	# Preserve the paired routes and early knock; this fixture tests agency.
	runtime._emergence._check_interval = 1
	if emergence_seed != -1:
		# Isolate manifestation from chance differences in ordinary movement.
		runtime._emergence._rng.seed = emergence_seed ^ runtime._emergence._SEED_SALT
	var elapsed := TICK_USEC
	if fast:
		clock.set_speed(Scheduler.Speed.FAST)
		elapsed /= 2
	runtime.queue_temperature(PARLOR, Runtime.Temperature.HOT)
	var sounds: Array[Dictionary] = []
	var energy: Array[Dictionary] = []
	var frames: Array[Dictionary] = []
	for tick in range(39 if add_companion else 16):
		clock.advance(elapsed)
		sounds.append_array(runtime.take_audible_events())
		frames.append(runtime.camera_snapshot())
		energy.append(runtime._emergence._room_energy.duplicate())
	return {"trace": trace, "sounds": sounds, "frames": frames, "energy": energy,
		"history": projector.attended_speech_history()}


func _test_manifestation(run: Dictionary, control: Dictionary) -> void:
	var births := _events(run, &"entity_emerged")
	var actions := _events(run, &"entity_action")
	_check(births.size() == 1 and births[0].details == {"emerged_tick": 10, "origin_room": PARLOR}
			and actions.size() == 1 and actions[0].tick == 11, "one entity with silent emergence")
	if actions.is_empty():
		return
	var first: Dictionary = actions[0]
	var cell := Vector3i(-3, 0, 0)
	_check(first.details == {"event": {"kind": &"knock", "room": PARLOR, "cell": cell, "tick": 11},
		"reason": &"repel_lone_intruder", "emerged_tick": 10}
			and _events(run, &"live_trigger").size() == 1,
			"the entity acts on its own goal with no live command after the initial heat order")
	var perceptions := _events(run, &"perception")
	var expected_witnesses: Array[StringName] = [A]
	_check(not perceptions.is_empty() and perceptions[0].tick == 11
			and perceptions[0].details.cell == cell and perceptions[0].details.cue == "UNEXPLAINED_KNOCK"
			and perceptions[0].details.witnesses == expected_witnesses,
			"only the lone Parlor occupant perceives an ordinary unexplained startle")
	_check(not run.sounds.is_empty() and run.sounds[0] ==
			{"kind": &"knock", "source": Projector.HOUSE_AUDIO, "tick": 11,
			"location": {"room_id": PARLOR}, "freshness": &"current"}
			and run.history.is_empty(), "house audio reveals the noise without its cause or a transcript")
	_check(_events(control, &"entity_emerged").is_empty() and control.sounds.is_empty()
			and run.frames.slice(0, 10) == control.frames.slice(0, 10)
			and run.energy[10][PARLOR] == control.energy[10][PARLOR] + 3,
			"same orders without emergence are quiet; the knock adds only the loaded startle input")
	var avoidance := _events(run, &"decision").any(func(entry: Dictionary) -> bool:
		return (entry.tick == 11 and entry.details.contestant_id == A
				and entry.details.activity == &"avoid" and entry.details.reason == &"avoid_perceived_cue")
	)
	# The knock ends A's exposure earlier than A's ordinary activity would.
	_check(avoidance and run.frames[13].contestants[0].location.room_id == STUDY
			and control.frames[13].contestants[0].location.room_id == PARLOR,
			"the knock interrupts the producer's deliberate exposure plan")


func _test_constraints(run: Dictionary) -> void:
	var no_parlor_mic := _run(SEED, false, [STUDY])
	_check(no_parlor_mic.sounds.is_empty() and no_parlor_mic.frames == run.frames
			and no_parlor_mic.trace == run.trace,
			"producer coverage controls capture, not the knock or its appraisal")
	var crowd := _run(21, false, [PARLOR], true)
	_check(crowd.sounds.map(func(sound: Dictionary) -> int: return sound.tick) == [26, 31, 35]
			and _events(crowd, &"entity_action").size() == 3,
			"the same entity waits around a group and spaces its knocks for a lone occupant")
	var waits := _events(crowd, &"entity_wait")
	for wait_reason: StringName in [&"quiet_interval", &"avoid_group", &"territory_empty"]:
		_check(waits.any(func(entry: Dictionary) -> bool: return entry.details.reason == wait_reason),
				"expected a deliberate wait: " + wait_reason)


func _events(fixture: Dictionary, kind: StringName) -> Array:
	return fixture.trace.filter(func(entry: Dictionary) -> bool: return entry.kind == kind)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
