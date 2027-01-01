extends SceneTree

const Runtime = preload("res://simulation/contestant_runtime.gd")
const Emergence = preload("res://simulation/supernatural_emergence.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const House = preload("res://simulation/house_layout.gd")
const Projector = preload("res://observation/observation_projector.gd")

const PARLOR := &"parlor"
const PHONE := Vector3i(-2, 0, 1)
const TICK_USEC := 100
const EMPTY_TICKS := 64

var _failures := 0
var _cast: Dictionary[StringName, Dictionary]


func _initialize() -> void:
	var loaded := Loader.load_file(Loader.DEFAULT_PATH)
	if not _check(loaded.error.is_empty(), loaded.error):
		quit(1)
		return
	_cast = loaded.scenario.cast
	var temporary := _run(Emergence.DEFAULT_ANCHOR_THRESHOLD)
	var resident := _run(4)
	_check(resident == _run(4, true), "same seed, inputs and outcome replay at 2×")
	_test_outcomes(temporary, resident)
	_test_acceleration()
	if _failures == 0:
		print("PASS: deterministic anchoring, recovery, residency, and post-departure haunting outcome")
	quit(0 if _failures == 0 else 1)


func _fixture(threshold: int) -> Dictionary:
	var trace: Array[Dictionary] = []
	var clock := Scheduler.new(21, TICK_USEC, 2, 4, Callable.create(trace, &"append"))
	var projector := Projector.new(House.ROOMS.keys(), [PARLOR])
	projector.focus_room(PARLOR)
	var preparations := {"thermostat_rooms": [PARLOR],
		"telephone": {"cell": PHONE, "disconnected": true, "ringer_prepared": true}}
	var runtime := Runtime.new(_cast, clock, {&"test_a": Runtime.Motive.UNDERSTAND_CUE},
			{}, {&"test_a": 1, &"test_b": 1},
			&"front", preparations, projector, [], threshold)
	# Retain the early emergence roll while holding the investigator's local
	# ordinary occupation long enough to compare heating and subsequent relief.
	runtime._emergence._check_interval = 1
	runtime._emergence._rng.seed = 1 ^ runtime._emergence._SEED_SALT
	runtime.queue_temperature(PARLOR, Runtime.Temperature.HOT)
	return {"runtime": runtime, "clock": clock, "trace": trace}


func _sample(runtime: Runtime) -> Dictionary:
	return {"score": runtime._emergence._entity.get("anchoring", 0),
		"energy": runtime._emergence._room_energy.get(PARLOR, 0),
		"established": runtime.has_established_haunting(), "capable": runtime._emergence._can_manifest()}


func _run(threshold: int, fast := false) -> Dictionary:
	var fixture := _fixture(threshold)
	var runtime: Runtime = fixture.runtime
	var clock: Scheduler = fixture.clock
	var elapsed := TICK_USEC
	if fast:
		clock.set_speed(Scheduler.Speed.FAST)
		elapsed /= 2
	var samples: Array[Dictionary] = [_sample(runtime)]
	var observations: Array[Dictionary] = []
	for tick in range(1, 17):
		if tick == 9:
			runtime.queue_temperature(PARLOR, Runtime.Temperature.COMFORTABLE)
		clock.advance(elapsed)
		samples.append(_sample(runtime))
		observations.append(runtime.camera_snapshot())
		observations.append_array(runtime.take_audible_events())
	# Supply only the existing test evidence. Participants choose and execute
	# their ordinary voluntary exits themselves on the same running clock.
	for id: StringName in runtime._actors:
		runtime.perceive_event(runtime._actors[id].cell, Runtime.Cue.STAGING_EVIDENCE, [id])
	for _tick in range(80):
		if runtime._actors.is_empty():
			break
		clock.advance(elapsed)
	var departed := runtime._actors.is_empty() and runtime._departed.size() == _cast.size()
	var departure_tick := clock.current_tick()
	var departure := _sample(runtime)
	runtime.take_audible_events()
	var after_departure: Array[Dictionary] = []
	for _tick in range(EMPTY_TICKS):
		clock.advance(elapsed)
		var sample := _sample(runtime)
		sample["empty"] = runtime.camera_snapshot().contestants.is_empty()
		sample["quiet"] = runtime.take_audible_events().is_empty()
		after_departure.append(sample)
	if departure.established and departed:
		# Representation boundary, not a gameplay maximum. Continue the same
		# vacant house and verify that replenishment cannot wrap the room energy.
		runtime._emergence._room_energy[PARLOR] = 9223372036854775807
		clock.advance(elapsed)
		_check(_sample(runtime).energy == 9223372036854775807 and runtime.has_established_haunting(),
				"resident energy does not wrap at the integer limit")
	return {"samples": samples, "trace": fixture.trace, "departed": departed,
		"departure_tick": departure_tick, "departure": departure, "after": after_departure,
		"observations": observations, "history": runtime._observations.attended_speech_history()}


func _test_outcomes(temporary: Dictionary, resident: Dictionary) -> void:
	_check(temporary.samples[4].score == 0 and temporary.samples[4].capable
			and temporary.samples[4].energy > 0 and not temporary.samples[4].established,
			"an energy-supported ghost emerges unanchored")
	_check(temporary.samples[5].score == 1 and temporary.samples[8].score == 4
			and temporary.trace.any(func(entry: Dictionary) -> bool:
				return entry.kind == &"entity_action" and entry.tick == 5),
			"ongoing participant stress anchors gradually; the ghost already knocks before permanence")
	_check(temporary.samples[11].score < temporary.samples[10].score
			and temporary.samples[11].energy > 0,
			"restoring comfort lowers anchoring as participants recover, even with stored energy")
	_check(not resident.samples[7].established and resident.samples[8].established
			and resident.samples[8].score == 4 and resident.samples[16].score == 4,
			"the configured threshold latches on the crossing tick and survives ordinary recovery")
	var through_crossing := func(observation: Dictionary) -> bool: return observation.tick <= 8
	_check(temporary.observations.filter(through_crossing) == resident.observations.filter(through_crossing)
			and resident.history.is_empty()
			and temporary.history.is_empty(),
			"the crossing adds no public observation; subsequent relief can only execute in the active case")
	for run: Dictionary in [temporary, resident]:
		_check(run.departed and run.after.size() == EMPTY_TICKS, "both participants voluntarily exit")
		_check(run.after.all(func(sample: Dictionary) -> bool: return sample.empty and sample.quiet),
				"the empty house stays quiet under existing territorial behavior")
		_check(not run.trace.any(func(entry: Dictionary) -> bool:
			return entry.tick > run.departure_tick and entry.kind in [&"perception", &"live_trigger"]),
			"no witness inputs or interventions after departure")
	_check(not temporary.departure.established and temporary.after.back().energy == 0
			and temporary.after.back().score == 0 and not temporary.after.back().capable
			and not temporary.after.back().established,
			"temporary activity fails the outcome check and loses its energy-supported capability")
	var expected_energy: int = resident.departure.energy
	for sample: Dictionary in resident.after:
		expected_energy += 1
		if not _check(sample.established and sample.capable and sample.score == 4
				and sample.energy == expected_energy,
				"a permanent resident stays capable and adds net one energy each vacant tick"):
			break
	if _failures == 0:
		print("Fixture: emerged at tick 4, knocked at tick 5, crossed threshold 4 at tick 8.")
		print("After %d vacant ticks: temporary FAIL (energy %d); resident SUCCESS (energy %d, +%d)."
				% [EMPTY_TICKS, temporary.after.back().energy, resident.after.back().energy, EMPTY_TICKS])


func _test_acceleration() -> void:
	var fixture := _fixture(Emergence.DEFAULT_ANCHOR_THRESHOLD)
	var runtime: Runtime = fixture.runtime
	var clock: Scheduler = fixture.clock
	clock.advance(4 * TICK_USEC)
	runtime.queue_telephone_ring()
	clock.advance(TICK_USEC)
	_check(_sample(runtime).score == 3 and not runtime.has_established_haunting(),
			"a strong witnessed phone startle gives +3 rather than the baseline +1 at tick 5")


func _check(passed: bool, description: String) -> bool:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
	return passed
