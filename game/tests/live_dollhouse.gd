extends SceneTree

const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const World = preload("res://world/dollhouse.gd")
const Loader = preload("res://simulation/scenario_loader.gd")

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if change_scene_to_file("res://main.tscn") != OK:
		push_error("Cannot load the configured main scene")
		quit(1)
		return
	await scene_changed

	var main: Main = current_scene
	main.set_process(false)
	main._scenario_seed = 21
	main._start_skirmish()
	var world: World = main.get_node("Dollhouse")
	var markers: Node3D = world.get_node("Contestants")
	var pause_button: Button = main.get_node("HouseHUD/TimeControls/Pause")
	var speed_button: OptionButton = main.get_node("HouseHUD/TimeControls/Speed")
	var scenario: Dictionary = Loader.load_file(Loader.DEFAULT_PATH).scenario
	var step := Main.TICK_USEC / 1_000_000.0

	_check(main._runtime.camera_snapshot().contestants.size() == scenario.cast.size()
			and scenario.cast.size() >= 2, "the authored cast is initially visible")
	_check_frame(world, main._runtime.camera_snapshot(), scenario.dossiers)
	var initial_a: Vector3 = world._contestant_markers[&"test_a"].position
	_check(speed_button.get_item_text(0) == "Slow" and speed_button.get_item_text(1) == "Normal"
			and speed_button.get_item_text(2) == "Fast" and speed_button.get_item_text(3) == "Very Fast"
			and speed_button.selected == 1, "the HUD offers all four speeds and defaults to Normal")

	# Send a real HUD click, then drive the same process callback with exact
	# elapsed values so engine frame timing cannot affect the checks.
	await process_frame
	_click(pause_button)
	main._process(step * 8)
	_check(main._clock.current_tick() == 0 and pause_button.text == "Resume",
			"the HUD pauses the scheduler, even with a large elapsed time")
	_check_frame(world, main._runtime.camera_snapshot(), scenario.dossiers)
	_click(pause_button)
	main._process(step)
	_check(main._clock.current_tick() == 1 and pause_button.text == "Pause",
			"the HUD resumes at normal speed without catching up paused time")
	_check(world._contestant_markers[&"test_a"].position == initial_a,
			"choosing a private activity is not visible as moving")
	_check_frame(world, main._runtime.camera_snapshot(), scenario.dossiers)

	speed_button.get_popup().index_pressed.emit(2)
	main._process(step)
	_check(main._clock.current_tick() == 3 and world._contestant_markers[&"test_a"].position != initial_a,
			"Fast advances two ticks and the normal scene refreshes the marker")
	_check_frame(world, main._runtime.camera_snapshot(), scenario.dossiers)
	speed_button.get_popup().index_pressed.emit(3)
	main._process(step)
	_check(main._clock.current_tick() == 7, "Very Fast advances four ticks")
	_check_frame(world, main._runtime.camera_snapshot(), scenario.dossiers)

	# Privileged fixture: cause an existing autonomous departure through
	# perception, without adding a player command or modifying the shipped cast.
	var camera_before := main._runtime.camera_snapshot()
	var cue_cell: Vector3i = scenario.cast[&"test_a"].start_cell
	main._runtime._actors[&"test_a"].stay_motivation = 1
	main._runtime.perceive_event(cue_cell, Runtime.Cue.STAGING_EVIDENCE, [&"test_a"])
	main._runtime.perceive_event(cue_cell, Runtime.Cue.CHRONIC_PRESSURE, [&"test_a"])
	main._runtime.perceive_event(cue_cell, Runtime.Cue.STARTLE, [&"test_a"])
	_check(main._runtime.camera_snapshot() == camera_before,
			"private cue, appraisal and pressure produce no immediate visual disclosure")
	_check_frame(world, camera_before, scenario.dossiers)
	speed_button.get_popup().index_pressed.emit(1)
	for i in range(24):
		main._process(step)
		_check_frame(world, main._runtime.camera_snapshot(), scenario.dossiers)
		if not world._contestant_markers.has(&"test_a"):
			break
	_check(markers.get_child_count() == 1 and world._contestant_markers.has(&"test_b")
			and main._runtime._departed.has(&"test_a"),
			"the scene removes the marker immediately when camera coverage ends on departure")

	await _check_shared_cell(step)
	if _failures == 0:
		print("PASS: live dollhouse poses, time controls, observation isolation and same-cell selection")
	quit(0 if _failures == 0 else 1)


func _check_frame(world: World, frame: Dictionary, dossiers: Dictionary) -> void:
	_check(world.get_node("Contestants").get_child_count() == frame.contestants.size(),
			"only currently projected contestants have scene markers")
	for entry: Dictionary in frame.contestants:
		var marker: Node3D = world._contestant_markers.get(entry.contestant_id)
		var cell: Vector3i = entry.location.cell
		_check(marker != null and marker.position == Vector3(cell.x + 0.5, 0, cell.z),
				"marker follows the projected cell")
		if marker != null:
			var label: Label3D = marker.get_node("Identity")
			_check(label.text == dossiers[entry.contestant_id].name,
					"marker text is exactly the authored name for %s" % entry.contestant_id)
			var expected_pose: StringName = entry.activity
			if entry.has("seat"):
				expected_pose = &"seated_rest"
			elif entry.activity == &"resting":
				expected_pose = &"standing_rest"
			_check(marker.get_node("PickBody/Figure").pose == entry.get("gesture", expected_pose)
					and not marker.has_node("Gesture"),
					"physical pose reflects only the projected gesture, activity and posture")
			var facing: Vector2i = entry.get("facing", Vector2i.DOWN)
			_check(is_zero_approx(angle_difference(world._participant_motion[marker].yaw,
					atan2(facing.x, facing.y))), "turn target reflects the projected physical heading")


func _check_shared_cell(step: float) -> void:
	change_scene_to_file("res://main.tscn")
	await scene_changed
	var main: Main = current_scene
	main.set_process(false)
	main._scenario_seed = 21
	main._start_skirmish()
	var world: World = main.get_node("Dollhouse")
	var mara: Node3D = world._contestant_markers[&"test_a"]
	var daniel: Node3D = world._contestant_markers[&"test_b"]
	_check(mara.get_node("PickBody/Figure").pose == &"stationary"
			and main._selected_room == &"", "fresh scene starts neutral with no stale focus or pose")
	for i in 80:
		main._process(step)
		if mara.position == daniel.position:
			break
	_check(mara.position == daniel.position, "the unmodified seed has a genuine shared cell")
	main._process(step * 0.95)
	var pause: Button = main.get_node("HouseHUD/TimeControls/Pause")
	pause.button_pressed = true
	var shared_room: StringName = mara.get_node("PickBody").get_meta(&"room_id")
	print("Quiet seed 21: shared %s cell at tick %d" % [shared_room, main._clock.current_tick()])
	await _screenshot("overlap")
	for id: StringName in [&"test_a", &"test_b"]:
		var body: StaticBody3D = world._contestant_markers[id].get_node("PickBody")
		var shape: CollisionShape3D = body.get_node("Shape")
		var point := world.screen_anchor(shape.global_position)
		_click_at(point)
		await physics_frame
		await physics_frame
		_check(main._selected_contestant == id and main._selected_room == shared_room,
				"each same-cell silhouette selects its own dossier and the actual room")
		main._dismiss_context()
		if id == &"test_a":
			world._zoom(MOUSE_BUTTON_WHEEL_UP)
	await _screenshot("overlap-zoomed")
	main._show_floor(1)
	_check(not mara.visible and not daniel.visible and main._selected_room == shared_room
			and mara.get_node("PickBody").collision_layer == 0
			and daniel.get_node("PickBody").collision_layer == 0,
			"off-floor figures disappear and cannot intercept clicks, while the mic stays fixed")
	await _screenshot("upper")
	main._show_floor(0)
	_check(mara.visible and daniel.visible and main._selected_room == shared_room,
			"returning restores the same observed pair without retuning the mic")


func _click(button: Button) -> void:
	_click_at(button.get_global_rect().get_center())


func _click_at(point: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.global_position = point
	root.push_input(motion, true)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.pressed = true
	root.push_input(event, true)
	event = event.duplicate()
	event.pressed = false
	root.push_input(event, true)


func _screenshot(suffix: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-182-%s.png" % suffix
	_check(root.get_texture().get_image().save_png(path) == OK, "saved " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
