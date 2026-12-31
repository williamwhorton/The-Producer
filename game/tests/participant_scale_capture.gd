extends SceneTree
## #254: capture the same authorized pose at two player-reachable zoom levels.
## Standalone desktop fixture, excluded from player exports with the other tests.

const Main = preload("res://main.gd")
const World = preload("res://world/dollhouse.gd")
const Figure = preload("res://world/participant_figure.gd")
const MARA := &"test_a"
const DANIEL := &"test_b"
const VIEWPORT_SIZE := Vector2i(1040, 640)
const STEP := Main.TICK_USEC / 1_000_000.0

var _output_dir := "res://.godot"
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("This evidence fixture needs a graphical Compatibility viewport.")
		quit(1)
		return
	root.size = VIEWPORT_SIZE
	if "--write-report" in OS.get_cmdline_user_args():
		_output_dir = ProjectSettings.globalize_path("res://").path_join("../docs/issue-254")
		if DirAccess.make_dir_recursive_absolute(_output_dir) != OK:
			push_error("Cannot create screenshot directory: " + _output_dir)
			quit(1)
			return

	var main := _start(47, false)
	var world := main.get_node("Dollhouse") as World
	var found := false
	for tick in range(1, 121):
		main._process(STEP if tick > 1 else STEP * 1.5)
		if _pose(world, MARA) in [&"seated_rest", &"standing_rest"] and \
				_pose(world, DANIEL) == &"reading" and _both_in_parlor(main):
			print("Quiet fixture: tick %d; Mara %s, Daniel reading" % [tick, _pose(world, MARA)])
			await _capture_pair(world, "quiet", [MARA, DANIEL])
			found = true
			break
	_check(found, "seed 47 includes rest and reading together in the Parlor")
	main.free()

	main = _start(21, true)
	world = main.get_node("Dollhouse") as World
	main._process(STEP * 1.5)
	_check(_pose(world, MARA) == &"turns_toward_sound", "Mara visibly turns at the ring")
	_check(_pose(world, DANIEL) != &"turns_toward_sound", "Daniel does not match her turn")
	await _capture_pair(world, "ring", [MARA, DANIEL])
	main.free()
	if _failures == 0:
		print("PASS: quiet and ring observations captured at both gameplay scales")
	quit(int(_failures > 0))


func _start(seed_value: int, ring: bool) -> Main:
	var main: Main = preload("res://main.tscn").instantiate()
	root.add_child(main)
	main.set_process(false)
	main._scenario_seed = seed_value
	main.get_node("Dollhouse").set_effect_audio_muted(true)
	if ring:
		main._preparations.set_prepared(&"phone", &"parlor", true)
	main._start_skirmish(true)
	if ring:
		main._select_target(&"parlor", &"room", Vector3.ZERO)
		main._confirm_action(&"ring")
		main._dismiss_context()
	main.get_node("HouseHUD/TimeControls/Pause").button_pressed = false
	return main


func _both_in_parlor(main: Main) -> bool:
	var observed: Array[Dictionary] = main._runtime.camera_snapshot().contestants
	return observed.size() == 2 and observed.all(
		func(entry: Dictionary) -> bool: return entry.location.room_id == &"parlor")


func _pose(world: World, id: StringName) -> StringName:
	var figure := _figure(world, id)
	return figure.pose if figure != null else &""


func _figure(world: World, id: StringName) -> Figure:
	var marker: Node3D = world._contestant_markers.get(id)
	return marker.get_node("PickBody/Figure") as Figure if marker != null else null


func _capture_pair(world: World, name: String, participants: Array[StringName]) -> void:
	var target := Vector3.ZERO
	for id in participants:
		var figure := _figure(world, id)
		if figure == null or not figure.is_visible_in_tree():
			_check(false, "%s is visible in %s" % [id, name])
			return
		world._contestant_markers[id].get_node("Identity").hide()
		target += figure._head.global_position
	target /= participants.size()

	await _capture(world, name + "-default", participants)
	# Use the shipped scroll limit and pan; camera angle stays at its default.
	for scroll in range(12):
		world._zoom(MOUSE_BUTTON_WHEEL_UP)
	world._pan(Vector2(VIEWPORT_SIZE) * 0.5 - world.screen_anchor(target))
	await _capture(world, name + "-close", participants)


func _capture(world: World, name: String, participants: Array[StringName]) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	_check(image.get_size() == VIEWPORT_SIZE, "native capture is 1040 × 640")
	_check(image.save_png(_output_dir.path_join(name + ".png")) == OK, "write " + name)
	var camera := root.get_camera_3d()
	for id in participants:
		var head := _figure(world, id)._head
		# Measure the projection of the skin block's front plane, not visible
		# face pixels. Facing, occlusion and lighting can reduce what reads.
		var corner := Vector3(-0.0865, -0.091, 0.08)
		var bounds := Rect2(camera.unproject_position(head.to_global(corner)), Vector2.ZERO)
		for x: float in [-0.0865, 0.0865]:
			for y: float in [-0.091, 0.091]:
				bounds = bounds.expand(camera.unproject_position(head.to_global(Vector3(x, y, 0.08))))
		print("%s size %.2f %s face-plane bounds %.1f × %.1f px" %
			[name, camera.size, id, bounds.size.x, bounds.size.y])


func _check(ok: bool, message: String) -> void:
	if not ok:
		_failures += 1
		push_error("FAIL: " + message)
