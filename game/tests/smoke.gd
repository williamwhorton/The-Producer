extends SceneTree

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main_scene: String = ProjectSettings.get_setting("application/run/main_scene")
	if change_scene_to_file(main_scene) != OK:
		push_error("Cannot load configured main scene: %s" % main_scene)
		quit(1)
		return
	await scene_changed

	var camera: Camera3D = root.get_camera_3d()
	var room: Label = current_scene.get_node("HouseHUD/Footer/Room")
	var world := current_scene.get_node("Dollhouse")
	_check(camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "orthographic camera is active")
	_check(room.text == "Mic off", "HUD starts without a focused room")
	var overlay := world.get_node_or_null("NavigationPreview")
	var route_requested := "--show-navigation" in OS.get_cmdline_user_args()
	_check((overlay != null) == route_requested, "static route is opt-in")
	if overlay != null:
		_check(overlay.get_child_count() == 19, "ten route cells and nine connecting segments")

	await _click(camera.unproject_position(Vector3(-0.55, 0, 1.4)))
	_check(room.text == "Mic · Parlor", "parlor floor is selectable")
	await _click(camera.unproject_position(Vector3(0.50, 0, 0)))
	_check(room.text == "Mic · Study", "study floor is selectable through the route overlay")
	await _click(camera.unproject_position(Vector3(2.50, 0.72, -1)))
	_check(room.text == "Mic · Study" and not current_scene.get_node("HouseHUD/Interventions").visible,
			"desk blocks a floor pick and dismisses the menu while focus stays put")
	await _click(camera.unproject_position(Vector3(-0.55, 0, 1.4)))
	_check(room.text == "Mic · Parlor", "parlor can be reselected")
	await _click(Vector2(10, 10))
	_check(room.text == "Mic · Parlor" and not current_scene.get_node("HouseHUD/Interventions").visible,
			"background dismisses the menu without retuning the microphone")

	var space := camera.get_world_3d().direct_space_state
	_check(not _hits_wall(space, Vector3(-0.4, 0.1, 0), Vector3(0.4, 0.1, 0)),
			"interior doorway is an opening")
	_check(_hits_wall(space, Vector3(-0.4, 0.1, 1), Vector3(0.4, 0.1, 1)),
			"the partition still blocks the adjacent crossing")
	_check(not _hits_wall(space, Vector3(2.5, 0.1, 2.3), Vector3(2.5, 0.1, 2.8)),
			"front exit is an opening")
	_check(_hits_wall(space, Vector3(1.5, 0.1, 2.3), Vector3(1.5, 0.1, 2.8)),
			"front wall still blocks the adjacent crossing")

	var original_position := camera.position
	var original_size := camera.size
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(520, 320)
	drag.button_mask = MOUSE_BUTTON_MASK_RIGHT
	drag.relative = Vector2(50, 30)
	root.push_input(drag, true)
	_check(camera.position != original_position, "right-drag pans the orthographic camera")
	_mouse_button(MOUSE_BUTTON_WHEEL_UP, Vector2(520, 320))
	_check(camera.size < original_size, "scrolling up zooms in")
	_mouse_button(MOUSE_BUTTON_WHEEL_DOWN, Vector2(520, 320))
	_check(is_equal_approx(camera.size, original_size), "scrolling down zooms back out")
	await _click(camera.unproject_position(Vector3(0.50, 0, 0)))
	_check(room.text == "Mic · Study", "floor selection still works after moving the camera")

	if _failures == 0:
		print("PASS: configured main scene, room picking, pan/zoom, doorway, exit, and route overlay")
	quit(0 if _failures == 0 else 1)


func _click(position: Vector2) -> void:
	_mouse_button(MOUSE_BUTTON_LEFT, position)
	# physics_frame is emitted before Node._physics_process().
	await physics_frame
	await physics_frame


func _mouse_button(button: MouseButton, position: Vector2) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.position = position
	root.push_input(event, true)


func _hits_wall(space: PhysicsDirectSpaceState3D, from: Vector3, to: Vector3) -> bool:
	return not space.intersect_ray(PhysicsRayQueryParameters3D.create(from, to)).is_empty()


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
