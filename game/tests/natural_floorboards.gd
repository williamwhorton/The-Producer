extends SceneTree
## Authored placement, controlled footsteps, and rendered evidence in the actual skirmish.

const Main = preload("res://main.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const Projector = preload("res://observation/observation_projector.gd")
const STUDY := &"study"
const PARLOR := &"parlor"
const SEED := 21
const STEP := Main.TICK_USEC / 1_000_000.0
const SPAWN := Vector3i(0, 0, -2)
const QUIET := Vector3i(0, 0, -1)
const OVERLAP := Vector3i(0, 0, 0)
const PREPARED := Vector3i(1, 0, 0)

var _failures := 0
var _screenshots := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_screenshots = "--screenshots" in OS.get_cmdline_user_args()
	var headless := DisplayServer.get_name() == "headless"
	if (_screenshots and headless) or "--scenario-seed=21" not in OS.get_cmdline_user_args():
		push_error("Use -- --scenario-seed=21 [--screenshots on a graphical run]")
		quit(1)
		return
	var result := Loader.load_file(Loader.DEFAULT_PATH)
	if not result.error.is_empty():
		push_error(result.error)
		quit(1)
		return
	_check_placement(result.scenario.natural_floorboards)
	if headless:
		_check_footsteps()
	if change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene")) != OK:
		quit(1)
		return
	await scene_changed
	await _check_skirmish()
	if _failures == 0:
		print("PASS: authored natural boards, seeded restart, ordinary footsteps and private creak capture")
	quit(0 if _failures == 0 else 1)


func _check_placement(config: Dictionary) -> void:
	var selected := Loader.select_natural_floorboards(config, SEED)
	_check(selected == Loader.select_natural_floorboards(config, SEED), "same seed repeats")
	var different := false
	var multiple := false
	for seed_value in range(-8, 32):
		var cells := Loader.select_natural_floorboards(config, seed_value)
		different = different or not cells.all(func(cell: Vector3i) -> bool: return cell in selected) \
				or cells.size() != selected.size()
		multiple = multiple or cells.size() > 1
		_check(cells.size() in [1, 2, 3], "Rowan fixture uses its authored count range")
		for cell: Vector3i in cells:
			_check(cells.count(cell) == 1 and cell in config.candidates
					and Main.House.room_at(cell) == STUDY and Main.House.is_walkable(cell),
					"placements are distinct walkable Study candidates")
	_check(different and multiple, "different seed placements include multiple boards in one room")
	print("Seed 21 placement: ", selected, "; seed 22: ",
			Loader.select_natural_floorboards(config, 22))

	var legacy := Loader.load_file("res://tests/fixtures/modified_scenario.json")
	_check(legacy.error.is_empty() and Loader.select_natural_floorboards(
			legacy.scenario.natural_floorboards, SEED).is_empty(), "older fixtures have no natural boards")
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Loader.DEFAULT_PATH))
	for invalid: Array in [[0, 0, -2], [1, 0, -2], [-1, 0, -4], [2, 0, 3], [0.5, 0, 0]]:
		# Duplicate, obstacle, non-timber floor, outside, and malformed coordinate.
		source.natural_floorboards.candidates[1] = invalid
		_check(Loader.parse(JSON.stringify(source)).error.begins_with("natural_floorboards.candidates"),
				"loader rejects ineligible candidate %s" % str(invalid))
	source.natural_floorboards.candidates[1] = [0, 0, -1]
	for invalid: Array in [[1, 5], [2, 1], [0.5, 2], [-1, 2]]:
		source.natural_floorboards.count_range = invalid
		_check(Loader.parse(JSON.stringify(source)).error.begins_with("natural_floorboards.count_range"),
				"loader rejects invalid count range %s" % str(invalid))


func _check_footsteps() -> void:
	var featured := _walk(true, STUDY)
	var missed := _walk(true, PARLOR)
	var control := _walk(false, STUDY)
	var creaks: Array[Dictionary] = []
	for entry: Dictionary in featured.trace:
		if entry.kind == &"floorboard_creak":
			creaks.append(entry)
	_check(creaks == [
		{"tick": 3, "kind": &"floorboard_creak",
			"details": {"cell": OVERLAP, "natural": true, "prepared": true}},
		{"tick": 4, "kind": &"floorboard_creak",
			"details": {"cell": PREPARED, "natural": false, "prepared": true}},
		{"tick": 5, "kind": &"floorboard_creak",
			"details": {"cell": OVERLAP, "natural": true, "prepared": true}},
		{"tick": 7, "kind": &"floorboard_creak",
			"details": {"cell": SPAWN, "natural": true, "prepared": false}},
	], "only actual qualifying steps creak; one overlap event keeps both causes in the trace")
	_check(featured.sounds == [_sound(3), _sound(4), _sound(5), _sound(7)]
			and missed.sounds.is_empty() and control.sounds.is_empty(),
			"all causes yield the same room-only cue; the adjacent mic misses it")
	_check(featured.camera == missed.camera and featured.camera == control.camera,
			"the camera projects the same actual movements with or without hidden boards")


func _walk(featured: bool, focus: StringName) -> Dictionary:
	var trace: Array[Dictionary] = []
	var clock := Main.Scheduler.new(SEED, Main.TICK_USEC, 2, 4, trace.append)
	var cast: Dictionary[StringName, Dictionary] = {&"walker": {"start_cell": SPAWN}}
	var projector := Projector.new([STUDY], [STUDY, PARLOR])
	projector.focus_room(focus)
	var natural: Array[Vector3i] = []
	if featured:
		natural.assign([SPAWN, OVERLAP])
	var runtime := Runtime.new(cast, clock, {}, {}, {}, &"front",
			{"creaky_cells": [OVERLAP, PREPARED] if featured else []}, projector, [],
			Runtime.DEFAULT_ANCHOR_THRESHOLD, natural)
	var actor: Dictionary = runtime._actors[&"walker"]
	actor.activity = &"rest"
	actor.ordinary = {"phase": Runtime.OrdinaryPhase.SUSTAIN, "target": SPAWN,
		"remaining": 8, "holds_book": false}
	var result := {"trace": trace, "sounds": runtime.take_audible_events(), "camera": []}
	for tick in range(1, 9):
		if tick == 2:
			actor.route.assign([QUIET, OVERLAP, PREPARED, OVERLAP, QUIET, SPAWN])
		clock.advance(Main.TICK_USEC)
		result.sounds.append_array(runtime.take_audible_events())
		result.camera.append(runtime.camera_snapshot())
	runtime.focus_room(STUDY)
	_check(runtime.take_audible_events().is_empty() and runtime.attended_speech_history().is_empty(),
			"retuning cannot recover missed sounds; there is no creak history")
	_check(_unhaunted(runtime), "ordinary creaks do not contribute energy, an imprint or an entity")
	runtime.abandon()
	clock.advance(Main.TICK_USEC)
	return result


func _check_skirmish() -> void:
	await _save_frame("briefing")
	var main := _start_scene()
	var selected := main._runtime._natural_creaky_cells.keys()
	_check(not selected.is_empty() and main._runtime._prepared_creaky_cells.is_empty(),
			"main scene installs natural boards independently of preparations")
	_focus(main, STUDY)
	var first_tick := await _first_live_creak(main)
	_check(first_tick == 4 and _unhaunted(main._runtime), "ordinary seed 21 play creaks at tick 4 without a ghost")
	if first_tick > 0:
		var world := main.get_node("Dollhouse")
		var audio: AudioStreamPlayer = world.get_node("CreakAudio")
		_check(audio.playing and not world.get_node("RingCue").visible
				and not world.get_node("PopCue").visible and not world.get_node("BulbFlash").visible
				and world._apparitions.is_empty() and main._pending_orders.is_empty(),
				"captured cue uses ordinary audio and has no world marker or order")
		await _save_frame("study-creak")
	main._abandon_skirmish()
	main._clock.set_paused(false)
	main._clock.advance(Main.TICK_USEC)
	main.get_node("HouseHUD/Results/Card/Content/NewSkirmish").pressed.emit()
	await scene_changed
	main = _start_scene()
	_check(main._scenario_seed == SEED and main._runtime._natural_creaky_cells.keys() == selected
			and main._runtime.attended_speech_history().is_empty(),
			"seed-pinned restart reselects the same boards without carrying over observations")
	_focus(main, PARLOR)
	for tick in first_tick:
		main._process(STEP)
		_check(main.get_node("HouseHUD/Caption").text.is_empty(), "Parlor cannot capture the Study creak")
	_focus(main, STUDY)
	main._process(0.0)
	_check(main.get_node("HouseHUD/Caption").text.is_empty(), "retuning does not replay the missed cue")
	await _save_frame("missed")
	main._abandon_skirmish()
	main._clock.set_paused(false)
	main._clock.advance(Main.TICK_USEC)
	print("First natural Study creak in ordinary seed 21 play: tick ", first_tick)


func _start_scene() -> Main:
	var main: Main = current_scene
	main.set_process(false)
	main.get_node("HouseHUD/Briefing/Center/Card/Content/Continue").pressed.emit()
	main.get_node("HouseHUD/PreparationControls/Start").pressed.emit()
	return main


func _first_live_creak(main: Main) -> int:
	for tick in range(1, 81):
		main._process(STEP)
		if main.get_node("HouseHUD/Caption").text == "Creak":
			return tick
		if _screenshots:
			await process_frame
	return -1


func _focus(main: Main, room: StringName) -> void:
	main._select_target(room, &"room", Vector3.ZERO)
	main._dismiss_context()


func _save_frame(name: String) -> void:
	if _screenshots:
		await process_frame
		RenderingServer.force_draw(false)
		var path := "res://.godot/issue-212-%s.png" % name
		_check(root.get_texture().get_image().save_png(path) == OK, "save " + path)


func _sound(tick: int) -> Dictionary:
	return {"kind": &"floorboard_creak", "source": Projector.HOUSE_AUDIO, "tick": tick,
		"location": {"room_id": STUDY}, "freshness": &"current"}


func _unhaunted(runtime: Runtime) -> bool:
	return runtime._emergence._entity.is_empty() and runtime._emergence._imprint_cells.is_empty() \
			and runtime._emergence._room_energy.values().all(func(energy: int) -> bool: return energy == 0)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
