extends SceneTree

const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Projector = preload("res://observation/observation_projector.gd")
const House = preload("res://simulation/house_layout.gd")
const Emergence = preload("res://simulation/supernatural_emergence.gd")

const TICK_USEC := 100
const A := &"test_a"
const PARLOR := &"parlor"
const STUDY := &"study"
const PHONE := Vector3i(-2, 0, 1)
const PREPARATIONS := {
	"thermostat_rooms": [PARLOR, STUDY],
	"telephone": {"cell": PHONE, "disconnected": true, "ringer_prepared": true},
}
const ANOMALOUS := Runtime.RingAppraisal.ANOMALOUS
const STAGED := Runtime.RingAppraisal.STAGED
const UNEXPLAINED := Runtime.RingAppraisal.UNEXPLAINED

var _failures := 0
var _cast: Dictionary[StringName, Dictionary]


func _initialize() -> void:
	var loaded := Loader.load_file(Loader.DEFAULT_PATH)
	if not loaded.error.is_empty():
		push_error(loaded.error)
		quit(1)
		return
	_cast = loaded.scenario.cast
	_test_no_emotional_input()
	_test_house_and_local_input()
	_test_episode_cadence()
	_test_seeded_emergence()
	if _failures == 0:
		print("PASS: seeded private emergence, localized conditions, belief, and observation isolation")
	quit(0 if _failures == 0 else 1)


func _fixture(seed_value: int, cast: Dictionary[StringName, Dictionary]) -> Dictionary:
	var trace: Array[Dictionary] = []
	var clock := Scheduler.new(seed_value, TICK_USEC, 2, 4, Callable.create(trace, &"append"))
	var projector := Projector.new(House.ROOMS.keys(), House.ROOMS.keys())
	projector.focus_room(PARLOR)
	var runtime := Runtime.new(cast, clock, {}, {}, {}, &"front", PREPARATIONS, projector)
	return {"clock": clock, "runtime": runtime, "trace": trace}


func _test_no_emotional_input() -> void:
	var fixture := _fixture(21, {&"test_b": _cast[&"test_b"]})
	var runtime: Runtime = fixture.runtime
	runtime.perceive_event(PHONE, Runtime.Cue.ANOMALOUS_EVIDENCE, [&"test_b"])
	runtime.queue_temperature(PARLOR, Runtime.Temperature.HOT)
	runtime.queue_telephone_ring()
	fixture.clock.advance(TICK_USEC)
	var sounds := runtime.take_audible_events()
	_check(sounds.size() == 1 and sounds[0].kind == &"telephone_ring"
			and sounds[0].location.room_id == PARLOR, "an unwitnessed prepared ring is still house audio")
	_check(runtime._actors[&"test_b"].supernatural_belief > 0
			and runtime._emergence._room_energy == _room_energy(0, 0)
			and runtime._emergence._entity.is_empty() and _events(fixture, &"emergence_check").is_empty(),
			"belief alone, an empty hot room and an unwitnessed ring cannot supply energy or a roll")


func _test_house_and_local_input() -> void:
	var fixture := _fixture(21, _cast)
	var runtime: Runtime = fixture.runtime
	runtime.queue_temperature(PARLOR, Runtime.Temperature.HOT)
	runtime.queue_temperature(STUDY, Runtime.Temperature.COLD)
	fixture.clock.advance(2 * TICK_USEC)
	var checks := _events(fixture, &"emergence_check")
	_check(runtime._emergence._room_energy == _room_energy(2, 2),
			"accumulated stress supplies energy in each occupied room without a scare")
	_check(not checks.is_empty() and checks[0].details.house_energy == 2
			and checks[0].details.chance == 3,
			"first chance uses the house total and one selected local concentration")


func _test_episode_cadence() -> void:
	var trace: Array[Dictionary] = []
	var clock := Scheduler.new(21, TICK_USEC, 2, 4, Callable.create(trace, &"append"))
	var emergence := Emergence.new(clock)
	var local_stress: Dictionary[StringName, int] = {PARLOR: 1}
	var no_input: Dictionary[StringName, int] = {}
	for tick in range(1, 16):
		clock.advance(TICK_USEC)
		var stressed := (tick >= 3 and tick <= 11) or tick == 15
		emergence._step(local_stress if stressed else no_input, no_input)
	var checks := _events({"trace": trace}, &"emergence_check")
	_check(checks.map(func(entry: Dictionary) -> int: return entry.tick) == [3, 11, 15]
			and emergence._entity.is_empty(),
			"roll on onset, eight eligible ticks later, and immediately after a depleted episode")

	# With the same live input and no producer orders, a seed can succeed at
	# onset. The fixture controls psychic conditions, not the victory state.
	var unaided := false
	for seed_value in range(128):
		var seeded_clock := Scheduler.new(seed_value, TICK_USEC, 2, 4)
		var ghost := Emergence.new(seeded_clock)
		seeded_clock.advance(TICK_USEC)
		ghost._step(local_stress, no_input)
		if ghost._entity.get("emerged_tick") == 1:
			unaided = true
			break
	_check(unaided, "live psychic input can cause immediate emergence without any live orders")


func _run(seed_value: int, appraisal: Runtime.RingAppraisal, heat: bool, fast := false,
		emergence_seed := -1) -> Dictionary:
	var cast := _cast.duplicate(true)
	cast[A]["ring_appraisal"] = appraisal
	var fixture := _fixture(seed_value, cast)
	var runtime: Runtime = fixture.runtime
	# Keep the short paired belief/roll fixture independent of production cadence.
	runtime._emergence._check_interval = 1
	if emergence_seed != -1:
		# Vary the emergence roll without changing who walks where before it.
		runtime._emergence._rng.seed = emergence_seed ^ runtime._emergence._SEED_SALT
	var clock: Scheduler = fixture.clock
	var elapsed := TICK_USEC
	if fast:
		clock.set_speed(Scheduler.Speed.FAST)
		elapsed /= 2
	if heat:
		runtime.queue_temperature(PARLOR, Runtime.Temperature.HOT)
	clock.set_paused(true)
	clock.advance(10 * TICK_USEC)
	_check(clock.current_tick() == 0 and runtime._emergence._room_energy.is_empty(),
			"paused wall time does not update emergence")
	clock.set_paused(false)

	var frames: Array[Dictionary] = []
	var audio: Array[Dictionary] = []
	var energy: Array[Dictionary] = []
	for tick in range(1, 19):
		if tick == 4:
			runtime.queue_telephone_ring()
		if tick == 5 and heat:
			runtime.queue_temperature(PARLOR, Runtime.Temperature.COMFORTABLE)
		clock.advance(elapsed)
		frames.append(runtime.camera_snapshot())
		audio.append_array(runtime.take_audible_events())
		energy.append(runtime._emergence._room_energy.duplicate())
	return {"trace": fixture.trace, "entity": runtime._emergence._entity, "energy": energy,
		"frames": frames, "audio": audio, "history": runtime._observations.attended_speech_history()}


func _test_seeded_emergence() -> void:
	var comfortable := _run(21, STAGED, false)
	_check(comfortable.energy[2][PARLOR] == 0 and comfortable.energy[3][PARLOR] == 2,
			"an acute startle supplies energy even when the only witness suspects staging")
	var hot := _run(23, ANOMALOUS, true)
	var unexplained := _run(23, UNEXPLAINED, true)
	var miss := _run(23, ANOMALOUS, true, false, 8)
	var checks := _events(hot, &"emergence_check")
	var unassisted_checks := _events(unexplained, &"emergence_check")
	_check(checks.size() == 4 and unassisted_checks.size() >= 4,
			"the one-tick fixture checks while eligible and stops rolling after emergence")
	if checks.size() != 4 or unassisted_checks.size() < 4:
		return
	var check: Dictionary = checks[3].details
	var unassisted: Dictionary = unassisted_checks[3].details
	_check(check.house_energy == 11 and check.room_energy == _room_energy(11, 0)
			and unassisted.room_energy == check.room_energy and hot.energy[3] == check.room_energy,
			"chronic pressure builds up locally; the amplified ring adds to it and emergence spends none")
	_check(check.roll == 25 and unassisted.roll == 25 and check.chance == 27
			and unassisted.chance == 22 and check.local_believers == 1
			and unassisted.local_believers == 0,
			"belief changes the chance, without changing the emotional contribution or seeded roll")
	var creations := _events(hot, &"entity_emerged")
	_check(hot.entity.get("emerged_tick") == 4
			and creations.size() == 1 and creations[0].tick == 4
			and creations[0].details == {"emerged_tick": 4, "origin_room": PARLOR, "imprint_cell": PHONE}
			and unexplained.entity.get("emerged_tick", 0) != 4
			and miss.energy[3] == hot.energy[3] and miss.entity.is_empty(),
			"only the successful seeded check creates an entity; the same pressure can produce none")
	_check(hot == _run(23, ANOMALOUS, true, true), "the same seed and orders replay at either speed")
	_check(miss.energy.back() == _room_energy(0, 0),
			"pressure dissipates under relief in the absence of new disturbances")
	var audio_at_emergence: Array = hot.audio.filter(func(event: Dictionary) -> bool: return event.tick <= 4)
	_check(audio_at_emergence == [{"kind": &"telephone_ring", "source": Projector.HOUSE_AUDIO, "tick": 4,
		"location": {"room_id": PARLOR, "cell": PHONE}, "freshness": &"current"}]
			and audio_at_emergence == miss.audio and hot.frames.slice(0, 4) == miss.frames.slice(0, 4)
			and hot.history.is_empty(),
			"no genuine event or private announcement is projected before or during emergence")
	var later_knocks: Array = hot.audio.filter(func(event: Dictionary) -> bool: return event.kind == &"knock")
	var actions := _events(hot, &"entity_action")
	_check(not later_knocks.is_empty() and later_knocks.all(func(event: Dictionary) -> bool:
		return event.location == {"room_id": PARLOR} and event.tick > 4
	) and not actions.is_empty() and actions[0].details.event.cell == PHONE,
			"a later action uses the imprint privately while the mic reports only a knock")
	if _failures == 0:
		print("Fixture: tick 4 seed 23 rolled 25 (chance 27 with belief, 22 without); emergence seed 8 stayed entity-free on the same ordinary routes.")


func _room_energy(parlor: int, study: int) -> Dictionary:
	var expected := {}
	for room: StringName in House.ROOMS:
		expected[room] = 0
	expected[PARLOR] = parlor
	expected[STUDY] = study
	return expected


func _events(fixture: Dictionary, kind: StringName) -> Array:
	return fixture.trace.filter(func(entry: Dictionary) -> bool: return entry.kind == kind)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
