extends SceneTree
## #18 experiment. Only this test can reconstruct its fixed checkpoint.

const Checkpoint = preload("res://tests/fixtures/season_checkpoint.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const Projector = preload("res://observation/observation_projector.gd")
const House = preload("res://simulation/house_layout.gd")

const SEED := "9007199254740993"
const PHONE_CELL := Vector3i(-2, 0, 1)
const ATTENDED := "I'm fine."
const MISSED := "Missed local words."
const REMOTE := "Unmonitored remote words."
const PRIVATE := "Private belief, not words."

var _failures := 0


func _initialize() -> void:
	var loaded := Loader.load_file(Checkpoint.SCENARIO_PATH)
	var scratch := OS.get_temp_dir().path_join("producer-18-%d-%d" % [
		OS.get_process_id(), Time.get_ticks_usec(),
	])
	if _check(loaded.error.is_empty(), "load #30 authored scenario: " + loaded.error) \
			and _check(DirAccess.make_dir_absolute(scratch) == OK, "create temporary directory"):
		_run(scratch, loaded.scenario)
		_check(DirAccess.remove_absolute(scratch) == OK, "remove temporary directory")
	if _failures == 0:
		print("PASS: native Variant and JSON checkpoint round trips, v1 migration, v2 continuation, and detached attended-only report")
	quit(0 if _failures == 0 else 1)


func _run(scratch: String, scenario: Dictionary) -> void:
	const TICK := Checkpoint.TICK_USEC
	var current := {
		"schema_version": 2,
		"fixture": Checkpoint.FIXTURE,
		"scenario_sha256": FileAccess.get_sha256(Checkpoint.SCENARIO_PATH),
		"seed": SEED,
		"elapsed_usec": 2 * TICK + TICK / 2,
		"ring_before_checkpoint": true,
		"ring_pending": true,
	}
	var uninterrupted := _start(scenario, SEED.to_int())
	var initial_rng_state: int = uninterrupted.clock._rng.state
	_play_to_checkpoint(uninterrupted, current)
	_check(not uninterrupted.runtime._actors[&"test_a"].memory.is_empty(),
			"first ring changes actual private memory")
	_check(uninterrupted.clock._rng.state != initial_rng_state,
			"fixture consumes a scheduler RNG draw before the checkpoint")
	_test_report(scratch, uninterrupted)

	# V1 stopped at a whole tick. V2 can also keep the fractional remainder.
	var legacy := current.duplicate()
	legacy.schema_version = 1
	legacy.erase("elapsed_usec")
	legacy.completed_ticks = 2
	var migrated := current.duplicate()
	migrated.elapsed_usec = 2 * TICK
	var whole_tick := _start(scenario, SEED.to_int())
	_play_to_checkpoint(whole_tick, migrated)

	for binary: bool in [true, false]:
		var label := "native Variant" if binary else "JSON"
		var path := scratch.path_join("checkpoint.bin" if binary else "checkpoint.json")
		_test_load(path, binary, label + " v2", current, current, scenario, uninterrupted)
		_test_load(path, binary, label + " v1", legacy, migrated, scenario, whole_tick)
		var future := current.duplicate()
		future.schema_version = 99
		_test_rejection(path, binary, future, "Unsupported checkpoint schema version")
		var wrong_fixture := current.duplicate()
		wrong_fixture.scenario_sha256 = "different"
		_test_rejection(path, binary, wrong_fixture, "different fixture or scenario revision")
		var broken := current.duplicate()
		broken.elapsed_usec = 200.5
		_test_rejection(path, binary, broken, "Invalid v2 elapsed time")
		if FileAccess.file_exists(path):
			_check(DirAccess.remove_absolute(path) == OK, "remove " + label + " checkpoint")
	# The paused reference runs never execute their commands. Drop trigger
	# closures so they cannot retain the runtime that owns the clock.
	uninterrupted.clock._live_triggers.clear()
	whole_tick.clock._live_triggers.clear()


func _start(scenario: Dictionary, seed_value: int) -> Dictionary:
	var clock := Scheduler.new(seed_value, Checkpoint.TICK_USEC, 2, 4)
	var projector := Projector.new(scenario.surveillance.camera_rooms, House.ROOMS.keys())
	var preparations := {
		"telephone": {"cell": PHONE_CELL, "disconnected": true, "ringer_prepared": true},
	}
	var runtime := Runtime.new(scenario.cast, clock, {}, {}, {},
			scenario.parameters.required_exit_id, preparations, projector)
	return {"clock": clock, "runtime": runtime, "projector": projector}


func _play_to_checkpoint(run: Dictionary, data: Dictionary) -> void:
	# A fixture draw forces the resume check to distinguish RNG state from seed.
	run.clock.draw_int(0, 100)
	if data.ring_before_checkpoint:
		run.runtime.queue_telephone_ring()
	run.clock.advance(data.elapsed_usec)
	run.runtime.take_audible_events() # The old live sound was already delivered.
	run.clock.set_paused(true)
	if data.ring_pending:
		run.runtime.queue_telephone_ring()


func _test_load(path: String, binary: bool, label: String, wire: Dictionary, expected: Dictionary,
		scenario: Dictionary, reference: Dictionary) -> void:
	if not _check(Checkpoint.write(path, wire, binary), label + " writes"):
		return
	var loaded := Checkpoint.read(path, binary)
	if not _check(loaded.error.is_empty(), label + " loads: " + loaded.error):
		return
	var data: Dictionary = loaded.checkpoint
	_check(data == expected, label + " normalizes to the expected v2 contents")
	var restored := _start(scenario, data.seed.to_int())
	_play_to_checkpoint(restored, data)
	_check(_private_state(restored) == _private_state(reference), label + " restores private state")
	_check(restored.runtime.camera_snapshot() == reference.runtime.camera_snapshot(),
			label + " reprojects the same camera evidence")
	_check(restored.runtime.take_audible_events().is_empty(), label + " does not replay delivered sound")
	restored.clock.advance(10 * Checkpoint.TICK_USEC)
	_check(restored.clock.current_tick() == 2, label + " restores paused state")

	# Use independent fixture runs so each codec is compared with the same
	# uninterrupted timeline, including the order of the pending ring and actor step.
	var next := _start(scenario, SEED.to_int())
	_play_to_checkpoint(next, expected)
	for run: Dictionary in [restored, next]:
		run.clock.set_paused(false)
		run.clock.advance(Checkpoint.TICK_USEC / 2)
	var expected_tick := 3 if expected.elapsed_usec % Checkpoint.TICK_USEC != 0 else 2
	_check(restored.clock.current_tick() == expected_tick, label + " preserves fractional time")
	for run: Dictionary in [restored, next]:
		run.clock.advance(Checkpoint.TICK_USEC / 2)
	var sounds: Array = restored.runtime.take_audible_events()
	_check(sounds == next.runtime.take_audible_events() and sounds == [{
		"kind": &"telephone_ring", "source": Projector.HOUSE_AUDIO, "tick": 3,
		"location": {"room_id": &"parlor", "cell": PHONE_CELL}, "freshness": &"current",
	}], label + " resolves the queued ring exactly once at tick 3")
	_check(restored.runtime.take_audible_events().is_empty(), label + " drains sound only once")
	for run: Dictionary in [restored, next]:
		run.clock.advance(4 * Checkpoint.TICK_USEC)
	_check(_private_state(restored) == _private_state(next), label + " continues the same trajectory")
	_check(restored.runtime.camera_snapshot() == next.runtime.camera_snapshot(),
			label + " continues projecting the same camera evidence")
	_check(restored.clock.draw_int(0, 100) == next.clock.draw_int(0, 100), label + " continues the RNG stream")


func _private_state(run: Dictionary) -> Array:
	return [run.clock.current_tick(), run.clock._rng.state, run.runtime._actors, run.runtime._last_ring]


func _test_rejection(path: String, binary: bool, data: Dictionary, reason: String) -> void:
	if _check(Checkpoint.write(path, data, binary), "write rejection case"):
		_check(reason in Checkpoint.read(path, binary).error, "reject checkpoint: " + reason)


func _test_report(scratch: String, run: Dictionary) -> void:
	var projector: Projector = run.projector
	var tick: int = run.clock.current_tick()
	projector.focus_audio_stream(&"room")
	projector._capture_speech({
		"kind": &"room_speech", "stream_id": &"room", "tick": tick, "cell": PHONE_CELL,
		"text": ATTENDED, "nested": {"belief": PRIVATE},
	}, tick)
	var phone := {
		"kind": &"phone_speech", "stream_id": &"phone", "tick": tick, "cell": PHONE_CELL,
		"side": &"local", "text": MISSED,
	}
	projector._capture_speech(phone, tick)
	projector.focus_audio_stream(&"phone")
	phone.side = &"remote"
	phone.text = REMOTE
	projector._capture_speech(phone, tick)
	projector.focus_audio_stream(&"")

	# Only source-authorized history crosses this boundary. A report reader
	# needs neither the private checkpoint nor a live simulation to read it.
	var history := projector.attended_speech_history()
	for row: Dictionary in history:
		var cell: Vector3i = row.location.cell
		row.location.cell = [cell.x, cell.y, cell.z]
	var path := scratch.path_join("attended-report.json")
	var report := {"attended_text": history}
	var file := FileAccess.open(path, FileAccess.WRITE)
	if _check(file != null and file.store_string(JSON.stringify(report, "\t") + "\n"),
			"write standalone attended report"):
		file.close()
		var text := FileAccess.get_file_as_string(path)
		var expected := {"attended_text": [{
			"stream_id": "room", "source": "house_audio", "tick": 2.0,
			"location": {"room_id": "parlor", "cell": [-2.0, 0.0, 1.0]}, "text": ATTENDED,
		}]}
		_check(JSON.parse_string(text) == expected,
				"reading the report returns exactly the authorized line and provenance")
		_check(ATTENDED in text and not MISSED in text and not REMOTE in text and not PRIVATE in text,
				"report bytes omit missed words, remote words and private beliefs")
		_check(projector.attended_speech_history().size() == 1
				and projector.attended_speech_history()[0].location.cell == PHONE_CELL,
				"report construction leaves the live history detached")
		if "--show-report" in OS.get_cmdline_user_args():
			print(text.strip_edges())
	if FileAccess.file_exists(path):
		_check(DirAccess.remove_absolute(path) == OK, "remove standalone report")


func _check(passed: bool, description: String) -> bool:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
	return passed
