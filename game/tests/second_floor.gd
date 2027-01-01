extends SceneTree

const Main = preload("res://main.gd")
const PreviewFixture = preload("res://tests/fixtures/preview_preparations.gd")
const House = preload("res://simulation/house_layout.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Projector = preload("res://observation/observation_projector.gd")
const STEP := Main.TICK_USEC / 1_000_000.0
const LOWER := Vector3i(5, 0, 3)
const UPPER := Vector3i(5, 1, -2)
const READING_ROOM := &"reading_room"
const STAIR_HALL := &"stair_hall"
const LANDING := &"landing"
const STUDY := &"study"
const STAIR_SEED := 22
const READING_FLOOR := Vector3(1.5, 3.3, 0)

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene_path := "res://main.tscn"
	if change_scene_to_file(scene_path) != OK:
		push_error("Cannot load configured main scene: " + scene_path)
		quit(1)
		return
	await scene_changed
	var main: Main = current_scene
	main.set_process(false)
	PreviewFixture.start(main, STAIR_SEED)
	_test_acoustics()
	_test_witnesses()
	var snapshots := await _test_live_scene(main)
	var scenario: Dictionary = Loader.load_file(Loader.DEFAULT_PATH).scenario
	_check(snapshots == _sample_run(scenario, Scheduler.Speed.NORMAL, 1, snapshots.size())
			and snapshots == _sample_run(scenario, Scheduler.Speed.VERY_FAST, 4, snapshots.size()),
			"same-seed autonomous movement and observations replay at either speed")
	if _failures == 0:
		print("PASS: two-floor traversal, camera selection, offscreen microphone, acoustics and witnesses")
	quit(0 if _failures == 0 else 1)


func _sample_run(scenario: Dictionary, speed: Scheduler.Speed, rate: int, ticks: int) -> Array:
	var clock := Scheduler.new(STAIR_SEED, Main.TICK_USEC, Main.FAST_RATE, Main.VERY_FAST_RATE)
	var projector := Projector.new(scenario.surveillance.camera_rooms, House.ROOMS.keys())
	var runtime := Runtime.new(scenario.cast, clock, {&"test_b": Runtime.Motive.UNDERSTAND_CUE},
			{&"test_a": [&"test_b"]}, {}, scenario.parameters.required_exit_id,
			PreviewFixture.PREPARATIONS, projector, scenario.parameters.additional_reading_spots)
	clock.set_speed(speed)
	var frames := []
	for tick in ticks:
		frames.append(runtime.camera_snapshot())
		clock.advance(Main.TICK_USEC / rate)
	return frames


func _test_live_scene(main: Main) -> Array:
	var world := main.get_node("Dollhouse")
	var hud := main.get_node("HouseHUD")
	var camera := root.get_camera_3d()
	var mic: Label = hud.get_node("Footer/Room")
	var context: VBoxContainer = hud.get_node("Interventions")
	var details: Label = hud.get_node("Interventions/Devices")
	var floor_menu: OptionButton = hud.get_node("Floor")
	await _screenshot("ground")
	await _click(camera.unproject_position(Vector3(1.50, 0, 0)))
	_check(mic.text == "Mic · Study", "the ground view can pick Study below the upper room")
	_choose_floor(floor_menu, House.UPPER)
	_check(mic.text == "Mic · Study" and context.visible
			and not world.get_node("Floor0").visible and world.get_node("Floor1").visible,
			"floor navigation hides ground and retains context without retuning")
	await _screenshot("upper-offscreen-mic")
	await _click(camera.unproject_position(READING_FLOOR))
	_check(mic.text == "Mic · Reading Room" and context.visible and details.text.is_empty()
			and world._floors[READING_ROOM].material_override != null
			and world._floors[STUDY].material_override == null,
			"upper room floor can be selected over the hidden ground floor")
	await _click(Vector2(10, 10))
	await _click(camera.unproject_position(Vector3(3.5, 3.76, 3)))
	_check(mic.text == "Mic · Reading Room" and main._selected_target == &"reading_chair",
			"upstairs chair is selectable")
	await _screenshot("upper-chair")
	var key := InputEventKey.new()
	key.physical_keycode = KEY_ALT
	key.pressed = true
	root.push_input(key)
	await physics_frame
	await physics_frame
	_check(world._floors[READING_ROOM].material_overlay != null
			and world._floors[STUDY].material_overlay == null,
			"Alt only highlights displayed-floor targets")
	key.pressed = false
	root.push_input(key)
	_choose_floor(floor_menu, House.GROUND)
	_check(mic.text == "Mic · Reading Room" and context.visible,
			"returning downstairs keeps the microphone upstairs")
	await _click(camera.unproject_position(Vector3(1.50, 0, 0)))
	_choose_floor(floor_menu, House.UPPER)

	var frames := []
	var previous := {}
	var last_retrieval := {}
	var ascended := {}
	var first_reading := -1
	var first_descent := -1
	for tick in range(241):
		var snapshot := main._runtime.camera_snapshot()
		frames.append(snapshot)
		_check(snapshot.contestants.size() == 2 and mic.text == "Mic · Study"
				and world._displayed_floor == House.UPPER,
				"both camera feeds stay covered without changing selected floor or microphone")
		for actor: Dictionary in snapshot.contestants:
			var id: StringName = actor.contestant_id
			var observed_cell: Vector3i = actor.location.cell
			var cell: Vector3i = main._runtime._actors[id].cell
			var prior: Vector3i = previous.get(id, cell)
			var marker: Node3D = world._contestant_markers[id]
			var seat: StringName = actor.get("seat", &"")
			var visible_position_is_legal := observed_cell == cell if seat == &"" else (
					observed_cell == House.furniture_center_cell(seat) and cell == House.seat_approach(seat))
			_check(visible_position_is_legal and actor.location.room_id == House.room_at(observed_cell)
					and House.is_walkable(cell)
					and (prior == cell or House.can_step(prior, cell))
					and marker.get_node("PickBody").get_meta(&"room_id") == actor.location.room_id
					and actor.keys().all(func(key_name: String) -> bool:
						return key_name in ["contestant_id", "source", "tick", "location", "activity", "facing", "seat", "gesture"]),
					"camera position reflects legal, authorized occupancy")
			if actor.get("gesture") == &"picks_up_book":
				last_retrieval[id] = tick
				var body: StaticBody3D = marker.get_node("PickBody")
				main._process(STEP * maxf(0.0, 0.5 - main._clock.tick_progress()))
				_check(actor.get("facing") == Vector2i.RIGHT
						and is_zero_approx(angle_difference(body.rotation.y, PI / 2.0))
						and body.get_node("Figure").pose == &"picks_up_book",
						"the camera figure reaches toward the bookshelf on pickup")
			if prior.y < cell.y:
				_check(prior == LOWER and cell == UPPER, "ascent uses the stair flight")
				ascended[id] = tick
			elif prior.y > cell.y:
				_check(prior == UPPER and cell == LOWER, "descent uses the same flight in reverse")
				if first_reading >= 0 and first_descent == -1:
					first_descent = tick
					print("Seed %d: %s descends at tick %d" % [STAIR_SEED, id, tick])
			if prior.y != cell.y:
				var body: StaticBody3D = marker.get_node("PickBody")
				_check(world._participant_motion[marker].stairs
						and marker.get_node("PickBody").collision_layer == 0,
						"the stair animation cannot be picked as a room occupant")
				if prior.y > cell.y:
					main._process(STEP * (0.25 - main._clock.tick_progress()))
					_check(marker.visible, "descent is visible on the upper cutaway's exposed stairs")
					await _screenshot("stairs-down")
				var start: Vector3 = world._cell_center(prior)
				var landing: Vector3 = world._cell_center(cell)
				# The straight flight has the same flat approach at either end.
				var midpoint := start.lerp(landing, 0.5)
				main._process(STEP * (0.5 - main._clock.tick_progress()))
				_check(body.global_position.is_equal_approx(midpoint)
						and marker.position.is_equal_approx(landing) and not marker.visible,
						"motion stays on the flight and below the upper cutaway, with unchanged occupancy")
				main._set_paused(true)
				main._process(STEP)
				_check(body.global_position.is_equal_approx(midpoint),
						"pause freezes mid-flight")
				main._set_paused(false)
				if prior.y < cell.y:
					main._process(STEP * 0.25)
					_check(marker.visible, "ascent enters the upper cutaway on the exposed stairs")
					await _screenshot("stairs-up")
			else:
				_check(marker.visible == (cell.y == House.UPPER), "other-floor markers are hidden")
			if first_reading == -1 and actor.location.room_id == READING_ROOM and actor.activity == &"reading":
				_check(last_retrieval.get(id, tick) < ascended.get(id, -1)
						and ascended.get(id, tick) < tick, "reading followed pickup, ascent and arrival")
				first_reading = tick
				print("Seed %d: %s picks up at tick %d, ascends at %d and reads upstairs at %d"
						% [STAIR_SEED, id, last_retrieval[id], ascended[id], tick])
				main._process(STEP * maxf(0.0, 0.5 - main._clock.tick_progress()))
				await _screenshot("upstairs-reading")
			previous[id] = cell
		if first_descent >= 0:
			break
		main._process(STEP * (1.0 - main._clock.tick_progress()))
	_check(first_reading >= 0 and first_descent > first_reading,
			"ordinary activities produce upstairs reading and a later descent")
	await _test_offscreen_order(main, camera, floor_menu, mic)
	return frames


func _test_offscreen_order(main: Main, camera: Camera3D, menu: OptionButton, mic: Label) -> void:
	var world := main.get_node("Dollhouse")
	main._set_paused(true)
	_choose_floor(menu, House.GROUND)
	await _click(camera.unproject_position(Vector3(-0.55, 0, 1.4)))
	_choose_floor(menu, House.UPPER)
	_check(mic.text == "Mic · Parlor", "switching floors preserves the mic")
	await _click(camera.unproject_position(READING_FLOOR))
	var before := camera.transform
	var controls := preload("res://tests/fixtures/gameplay_controls.gd")
	var bulb := controls.intervention(main.get_node("HouseHUD"), &"parlor", &"bulb")
	await _click(bulb.get_global_rect().get_center())
	_check(main._pending_orders.size() == 1 and mic.text == "Mic · Reading Room"
			and camera.transform == before and world._displayed_floor == House.UPPER,
			"activating the downstairs bulb leaves the upstairs view, context and mic intact")
	main._set_paused(false)
	main._process(STEP)
	_check(mic.text == "Mic · Reading Room" and main._pending_orders.is_empty()
			and main._runtime.bulb_status(&"parlor") == Runtime.Bulb.SPENT
			and not world.get_node("BulbFlash").visible
			and not world.get_node("PopAudio").playing
			and main.get_node("HouseHUD/Caption").text.is_empty(),
			"the prepared effect executes downstairs without leaking to the upstairs view or mic")
	main._process(STEP)
	_choose_floor(menu, House.GROUND)
	_check(mic.text == "Mic · Reading Room" and &"parlor" in world._dimmed_rooms
			and not world.get_node("BulbFlash").visible,
			"persistent dimming remains downstairs without replaying the flash")


func _test_acoustics() -> void:
	var projector := Projector.new([], House.ROOMS.keys())
	var source := {"kind": &"knock", "cell": UPPER, "tick": 1}
	projector.focus_room(LANDING)
	projector._capture_sound(source, 1)
	var sounds := projector._take_audible_events(1)
	_check(sounds.size() == 1 and sounds[0].get("location") == {"room_id": LANDING},
			"an ordinary sound is localizable on its own floor")
	projector.focus_room(STAIR_HALL)
	projector._capture_sound(source, 1)
	_check(projector._take_audible_events(1).is_empty(), "ordinary sound does not cross the stairs")
	projector._capture_sound(source, 1, Projector.Loudness.LOUD)
	sounds = projector._take_audible_events(1)
	_check(sounds.size() == 1 and not sounds[0].has("location"),
			"loud sound crosses the stairs without its location")
	projector.focus_room(STUDY)
	projector._capture_sound(source, 1, Projector.Loudness.LOUD)
	_check(projector._take_audible_events(1).is_empty(), "Study misses the loud cue two connections away")
	projector._capture_sound(source, 1, Projector.Loudness.VERY_LOUD)
	sounds = projector._take_audible_events(1)
	_check(sounds.size() == 1 and not sounds[0].has("location"),
			"very loud sound reaches a nonadjacent floor without source attribution")

	var speech := {"kind": &"room_speech", "cell": UPPER, "tick": 2, "text": "missed words",
		"recognized_voice": &"test_a"}
	projector._capture_speech([speech], 2)
	projector.focus_room(LANDING)
	speech.merge({"tick": 3, "loudness": Projector.Loudness.WHISPER}, true)
	projector._capture_speech([speech], 3)
	sounds = projector._take_audible_events(3)
	_check(sounds.size() == 1 and sounds[0].kind == &"indistinct_speech"
			and not sounds[0].has("text") and projector.attended_speech_history().is_empty(),
			"neither missed speech nor an upstairs whisper enters the transcript")
	projector.focus_room(STAIR_HALL)
	speech.merge({"tick": 4, "loudness": Projector.Loudness.LOUD, "text": "attended words"}, true)
	projector._capture_speech([speech], 4)
	_check(projector.attended_speech_history() == [{"lines": [
		{"source": Projector.HOUSE_AUDIO, "tick": 4, "text": "attended words"},
	]}], "only attended intelligible words cross floors; no hidden room, speaker or sounds in history")


func _test_witnesses() -> void:
	var clock := Scheduler.new(21, Main.TICK_USEC, 2, 4)
	var projector := Projector.new(House.ROOMS.keys(), House.ROOMS.keys())
	var cast: Dictionary[StringName, Dictionary] = {
		&"downstairs": {"start_cell": UPPER - Vector3i.UP},
		&"upstairs": {"start_cell": UPPER},
		&"parlor": {"start_cell": House.PHONE_APPROACH},
	}
	# Controlled bulb beside the stairs; the live Parlor preparations stay put.
	var runtime := Runtime.new(cast, clock, {}, {}, {}, &"front",
			{"telephone": PreviewFixture.PREPARATIONS.telephone, "bulb_cells": [LOWER]}, projector)
	runtime.focus_room(LANDING)
	runtime.queue_telephone_ring()
	runtime.queue_bulb_pop(STAIR_HALL)
	clock.advance(Main.TICK_USEC)
	_check(runtime._actors[&"downstairs"].memory == [
		{"tick": 1, "cell": LOWER, "cue": Runtime.Cue.BULB_POP},
	] and runtime._actors[&"upstairs"].memory.is_empty()
			and runtime._actors[&"parlor"].memory == [
		{"tick": 1, "cell": PreviewFixture.PREPARATIONS.telephone.cell, "cue": Runtime.Cue.TELEPHONE_RING},
	], "prepared effects reach their actual room witnesses, not stacked or stair-adjacent actors")
	var sounds := runtime.take_audible_events()
	_check(sounds.size() == 1 and sounds[0].kind == &"sharp_pop" and not sounds[0].has("location"),
			"the upstairs producer mic can still capture the adjacent pop without a source marker")


func _choose_floor(menu: OptionButton, floor: int) -> void:
	menu.select(floor)
	menu.item_selected.emit(floor)


func _click(position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = position
	for pressed in [true, false]:
		event.pressed = pressed
		root.push_input(event, true)
	await physics_frame
	await physics_frame


func _screenshot(label: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await process_frame
	# These are stepped QA frames with no live _process loop. Request a draw
	# explicitly so an idle window still produces the requested capture.
	RenderingServer.force_draw(false)
	var path := "res://.godot/issue-144-%s.png" % label
	_check(DirAccess.make_dir_recursive_absolute("res://.godot") == OK
			and root.get_texture().get_image().save_png(path) == OK, "save " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
