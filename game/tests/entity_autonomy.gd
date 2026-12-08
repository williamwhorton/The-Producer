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
const B := &"test_b"

var _failures := 0
var _cast: Dictionary[StringName, Dictionary]


func _initialize() -> void:
	var loaded := Loader.load_file(Loader.DEFAULT_PATH)
	if not loaded.error.is_empty():
		push_error(loaded.error)
		quit(1)
		return
	_cast = loaded.scenario.cast
	var run := _run(21)
	var control := _run(1181)
	_check(run == _run(21, true), "the private trace and observations replay at 2×")
	_test_manifestation(run, control)
	_test_constraints(run)
	if _failures == 0:
		print("Fixture: seed 21 emerged on tick 10, knocked on tick 11, and delayed test_b's return to the hot Parlor. Seed 1181 stayed entity-free through tick 20.")
		print("PASS: autonomous territorial action, producer conflict, and observation isolation")
	quit(0 if _failures == 0 else 1)


func _run(seed_value: int, fast: bool = false, audio_rooms: Array = [PARLOR, STUDY],
		add_companion: bool = false) -> Dictionary:
	var cast := _cast.duplicate(true)
	if add_companion:
		cast[&"companion"] = cast[A].duplicate()
	var trace: Array[Dictionary] = []
	var clock := Scheduler.new(seed_value, TICK_USEC, 2, 4, Callable.create(trace, &"append"))
	var projector := Projector.new(House.ROOMS.keys(), audio_rooms)
	var runtime := Runtime.new(cast, clock, {}, {}, {}, &"front",
			{"thermostat_rooms": [PARLOR]}, projector)
	var elapsed := TICK_USEC
	if fast:
		clock.set_speed(Scheduler.Speed.FAST)
		elapsed /= 2
	runtime.queue_temperature(PARLOR, Runtime.Temperature.HOT)
	var sounds: Array[Dictionary] = []
	var energy: Array[Dictionary] = []
	var frames: Array[Dictionary] = []
	for tick in range(1, 21):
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
			and actions.size() == 3 and actions[0].tick == 11 and actions[1].tick == 15
			and actions[2].tick == 19, "one entity, silent emergence, and spaced autonomous knocks")
	if actions.is_empty():
		return
	var first: Dictionary = actions[0]
	var cell := Vector3i(-3, 0, 0)
	_check(first.details == {"event": {"kind": &"knock", "room": PARLOR, "cell": cell, "tick": 11},
		"reason": &"repel_lone_intruder", "emerged_tick": 10}
			and _events(run, &"live_trigger").size() == 1,
			"the entity acts on its own goal with no live command after the initial heat order")
	var perceptions := _events(run, &"perception")
	var expected_witnesses: Array[StringName] = [B]
	_check(not perceptions.is_empty() and perceptions[0].tick == 11
			and perceptions[0].details.cell == cell and perceptions[0].details.cue == "UNEXPLAINED_KNOCK"
			and perceptions[0].details.witnesses == expected_witnesses,
			"only the lone Parlor occupant perceives an ordinary unexplained startle")
	_check(not run.sounds.is_empty() and run.sounds[0] ==
			{"kind": &"knock", "source": Projector.HOUSE_AUDIO, "tick": 11,
			"location": {"room_id": PARLOR, "cell": cell}, "freshness": &"current"}
			and run.history.is_empty(), "house audio reveals the noise without its cause or a transcript")
	_check(_events(control, &"entity_emerged").is_empty() and control.sounds.is_empty()
			and run.frames.slice(0, 10) == control.frames.slice(0, 10)
			and run.energy[10][PARLOR] == control.energy[10][PARLOR] + 3,
			"same orders without emergence are quiet; the knock adds only the loaded startle input")
	var avoidance := _events(run, &"decision").any(func(entry: Dictionary) -> bool:
		return (entry.tick == 16 and entry.details.contestant_id == B
				and entry.details.activity == &"avoid" and entry.details.reason == &"avoid_perceived_cue")
	)
	# Production wants B to return to the heated room for continued exposure.
	# The knock occupies B's usual rest decision; the control returns earlier.
	_check(avoidance and run.frames[18].contestants[1].location.room_id == STUDY
			and control.frames[18].contestants[1].location.room_id == PARLOR,
			"the knock interrupts the producer's deliberate exposure plan")


func _test_constraints(run: Dictionary) -> void:
	var no_parlor_mic := _run(21, false, [STUDY])
	_check(no_parlor_mic.sounds.is_empty() and no_parlor_mic.frames == run.frames
			and no_parlor_mic.trace == run.trace,
			"producer coverage controls capture, not the knock or its appraisal")
	var crowd := _run(21, false, [PARLOR], true)
	_check(_events(crowd, &"entity_action").size() == 1 and crowd.sounds.size() == 1,
			"the same entity can knock for a lone occupant, then keep quiet around a group")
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
