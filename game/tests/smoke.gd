extends SceneTree

const Main = preload("res://main.gd")
const PreviewFixture = preload("res://tests/fixtures/preview_preparations.gd")
const House = preload("res://simulation/house_layout.gd")
const Projector = preload("res://observation/observation_projector.gd")
const STEP := Main.TICK_USEC / 1_000_000.0
const DINING := &"dining"
const KITCHEN := &"kitchen"
const DINING_FLOOR := Vector3(-1.5, 0, -5)
const KITCHEN_FLOOR := Vector3(1.5, 0, -5)
const EXPANSION_SEED := 22

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main_scene := "res://main.tscn"
	if change_scene_to_file(main_scene) != OK:
		push_error("Cannot load configured main scene: %s" % main_scene)
		quit(1)
		return
	await scene_changed
	current_scene.set_process(false)
	PreviewFixture.start(current_scene, EXPANSION_SEED)

	var camera: Camera3D = root.get_camera_3d()
	var room: Label = current_scene.get_node("HouseHUD/Footer/Room")
	var world := current_scene.get_node("Dollhouse")
	_check(camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "orthographic camera is active")
	_check(room.text == "Mic off", "HUD starts without a focused room")
	var overlay := world.get_node_or_null("Floor0/NavigationPreview")
	var route_requested := "--show-navigation" in OS.get_cmdline_user_args()
	_check((overlay != null) == route_requested, "static route is opt-in")
	if overlay != null:
		_check(overlay.get_child_count() == 15, "eight route cells and seven connecting segments")
	await _screenshot("overview")

	await _click(camera.unproject_position(Vector3(-0.55, 0, 1.4)))
	_check(room.text == "Mic · Parlor", "parlor floor is selectable")
	await _click(camera.unproject_position(Vector3(0.50, 0, 0)))
	_check(room.text == "Mic · Study", "study floor is selectable through the route overlay")
	await _click(camera.unproject_position(Vector3(2.50, 0.93, -1)))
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
	_check(not _hits_wall(space, Vector3(3.5, 0.1, 3.3), Vector3(3.5, 0.1, 3.8)),
			"front exit is an opening")
	_check(_hits_wall(space, Vector3(2.5, 0.1, 3.3), Vector3(2.5, 0.1, 3.8)),
			"front wall still blocks the adjacent crossing")
	_check(not _hits_wall(space, Vector3(3.7, 0.1, 2), Vector3(4.3, 0.1, 2))
			and not _hits_wall(space, Vector3(3.7, 0.1, 3), Vector3(4.3, 0.1, 3)),
			"the foyer has an open two-cell connection to the stair")
	_check(not _hits_wall(space, Vector3(-0.3, 0.1, -4), Vector3(0.3, 0.1, -4))
			and _hits_wall(space, Vector3(-0.3, 0.1, -5), Vector3(0.3, 0.1, -5)),
			"the Kitchen–Dining doorway is open next to a cutaway wall")

	var original_position := camera.position
	var original_size := camera.size
	var study_point := Vector3(0.50, 0, 0)
	var study_screen := camera.unproject_position(study_point)
	var drag := InputEventMouseMotion.new()
	drag.position = Vector2(520, 320)
	drag.button_mask = MOUSE_BUTTON_MASK_RIGHT
	drag.relative = Vector2(50, 30)
	root.push_input(drag, true)
	_check(camera.unproject_position(study_point).distance_to(study_screen + drag.relative) < 0.01,
			"right-drag translates the house by the pointer delta")
	study_screen = camera.unproject_position(study_point)
	_mouse_button(MOUSE_BUTTON_WHEEL_UP, study_screen)
	_check(camera.size < original_size, "scrolling up zooms in")
	_check(camera.unproject_position(study_point).distance_to(study_screen) < 0.15,
			"scrolling toward a target keeps it under the pointer (%s → %s)" % [
				study_screen, camera.unproject_position(study_point)])
	_mouse_button(MOUSE_BUTTON_WHEEL_DOWN, study_screen)
	_check(is_equal_approx(camera.size, original_size), "scrolling down zooms back out")
	for notch in 20:
		_mouse_button(MOUSE_BUTTON_WHEEL_UP, study_screen)
	await _click(camera.unproject_position(study_point))
	_check(camera.size < original_size / 2.0 and room.text == "Mic · Study",
			"the moved camera can pick the same Study floor from full inspection zoom")
	var overview: Button = current_scene.get_node("HouseHUD/Overview")
	var overview_point := overview.get_global_rect().get_center()
	_mouse_button(MOUSE_BUTTON_LEFT, overview_point)
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = overview_point
	root.push_input(release, true)
	_check(camera.position.distance_to(original_position) < 0.001
			and is_equal_approx(camera.size, original_size) and room.text == "Mic · Study",
			"Overview restores the floor framing without changing mic focus")
	await _check_expanded_preview(camera, room)
	await _check_furniture(camera, room)

	if _failures == 0:
		print("PASS: configured main scene, room picking, pan/zoom, doorway, exit, and route overlay")
	quit(0 if _failures == 0 else 1)


func _check_expanded_preview(camera: Camera3D, mic: Label) -> void:
	var main: Main = current_scene
	var world := main.get_node("Dollhouse")
	var devices: Label = main.get_node("HouseHUD/Interventions/Devices")
	var caption: Label = main.get_node("HouseHUD/Caption")
	await _click(camera.unproject_position(DINING_FLOOR))
	_check(mic.text == "Mic · Dining Room" and devices.text.is_empty()
			and world._floors[DINING].material_override != null,
			"Dining floor is selectable and highlighted with no prepared devices")
	await _screenshot("dining")
	await _click(Vector2(10, 10))
	await _click(camera.unproject_position(KITCHEN_FLOOR))
	_check(mic.text == "Mic · Kitchen" and devices.text.is_empty()
			and world._floors[KITCHEN].material_override != null
			and world._floors[DINING].material_override == null,
			"Kitchen selection moves the highlight and does not offer Parlor actions")
	await _screenshot("kitchen")
	await _click(Vector2(10, 10))
	var alt := InputEventKey.new()
	alt.physical_keycode = KEY_ALT
	alt.pressed = true
	root.push_input(alt)
	await physics_frame
	await physics_frame
	_check(world._floors[DINING].material_overlay != null
			and world._floors[KITCHEN].material_overlay != null, "Alt highlights both added rooms")
	alt.pressed = false
	root.push_input(alt)
	await physics_frame
	await physics_frame
	_check(world._floors[DINING].material_overlay == null
			and world._floors[KITCHEN].material_overlay == null, "releasing Alt clears both overlays")

	var previous := {}
	var picked_up := {}
	var reading_tick := -1
	var reader: StringName
	for tick in range(121):
		var snapshot := main._runtime.camera_snapshot()
		_check(snapshot.contestants.size() == 2, "camera coverage follows both actors across rooms")
		for actor: Dictionary in snapshot.contestants:
			var id: StringName = actor.contestant_id
			var cell: Vector3i = actor.location.cell
			if previous.has(id) and previous[id] != cell:
				_check(House.can_step(previous[id], cell), "ordinary movement uses a legal step")
			previous[id] = cell
			if actor.get("gesture") == &"picks_up_book" and actor.location.room_id == &"study":
				picked_up[id] = tick
			if actor.location.room_id == DINING and actor.activity == &"reading":
				_check(picked_up.has(id) and picked_up[id] < tick,
						"the contestant reads in Dining only after picking up a book")
				reading_tick = tick
				reader = id
				print("Preview seed %d: %s picks up a book at tick %d and reads in Dining at tick %d"
						% [EXPANSION_SEED, id, picked_up.get(id, -1), tick])
		if reading_tick >= 0:
			await _screenshot("reading")
			break
		main._process(STEP)
	_check(reading_tick >= 0 and mic.text == "Mic · Kitchen",
			"the expansion seed reads in Dining without retuning the microphone")
	if reading_tick >= 0:
		var initial_cell: Vector3i = previous[reader]
		for tick in range(1, 11):
			main._process(STEP)
			_check(main._runtime.camera_snapshot().contestants.any(func(actor: Dictionary) -> bool:
				return (actor.contestant_id == reader and actor.location.cell == initial_cell
					and actor.activity == &"reading")),
				"reading is still visible in Dining after %d Normal ticks" % tick)
		var pause: Button = main.get_node("HouseHUD/TimeControls/Pause")
		pause.button_pressed = true
		main._process(STEP * 60)
		_check(main._clock.current_tick() == reading_tick + 10 and pause.text == "Resume",
				"the reader remains available to observe while the player pauses to plan")
		await _screenshot("reading-paused", 183)
		pause.button_pressed = false

	# Controlled QA cue from Dining: same source, different microphone reach.
	var source := {"kind": &"knock", "cell": Vector3i(-2, 0, -5), "tick": main._clock.current_tick()}
	var projector := main._runtime._observations
	await _click(camera.unproject_position(DINING_FLOOR))
	projector._capture_sound(source, source.tick, Projector.Loudness.ORDINARY)
	var sounds := main._runtime.take_audible_events()
	_check(mic.text == "Mic · Dining Room" and sounds.size() == 1
			and sounds[0].get("location") == {"room_id": DINING},
			"the local Dining microphone captures and locates an ordinary cue")
	await _click(Vector2(10, 10))
	await _click(camera.unproject_position(KITCHEN_FLOOR))
	projector._capture_sound(source, source.tick, Projector.Loudness.ORDINARY)
	_check(main._runtime.take_audible_events().is_empty(), "ordinary sound stays in Dining")
	projector._capture_sound(source, source.tick, Projector.Loudness.LOUD)
	sounds = main._runtime.take_audible_events()
	_check(sounds.size() == 1 and not sounds[0].has("location"),
			"the adjacent Kitchen captures a loud cue without its location")
	await _click(Vector2(10, 10))
	await _click(camera.unproject_position(Vector3(0.50, 0, 0)))
	_check(mic.text == "Mic · Study", "Study still offers deliberate selection")
	projector._capture_sound(source, source.tick, Projector.Loudness.LOUD)
	_check(main._runtime.take_audible_events().is_empty(), "the nonadjacent Study misses the loud cue")
	projector._capture_sound(source, source.tick, Projector.Loudness.VERY_LOUD)
	sounds = main._runtime.take_audible_events()
	_check(sounds.size() == 1 and not sounds[0].has("location"), "the house-wide cue reaches Study without attribution")
	await _click(Vector2(10, 10))
	await _click(camera.unproject_position(Vector3(-0.55, 0, 1.4)))
	main._confirm_action(&"ring")
	main._confirm_action(&"pop_bulb")
	await _click(Vector2(10, 10))
	await _click(camera.unproject_position(KITCHEN_FLOOR))
	main._process(STEP)
	_check(mic.text == "Mic · Kitchen" and caption.text.is_empty()
			and world.get_node("BulbFlash").visible
			and not world.get_node("PopAudio").playing
			and main._runtime.bulb_status(&"parlor") == main.ContestantRuntime.Bulb.SPENT,
			"Parlor effects execute and are visible without leaking sound to the nonadjacent Kitchen")


func _check_furniture(camera: Camera3D, mic: Label) -> void:
	var world := current_scene.get_node("Dollhouse")
	var floor_menu: OptionButton = current_scene.get_node("HouseHUD/Floor")
	var context: Control = current_scene.get_node("HouseHUD/Interventions")
	var alt := InputEventKey.new()
	alt.physical_keycode = KEY_ALT
	alt.pressed = true
	root.push_input(alt)
	await physics_frame
	await physics_frame
	await _check_decorative_pick(camera, "powder_sink", Vector3(4.5, 0.96, -6.97), mic)
	await _check_decorative_pick(camera, "refrigerator", Vector3(0.83, 1.75, -5), mic)
	await _screenshot("ground-alt", 167)
	floor_menu.select(House.UPPER)
	floor_menu.item_selected.emit(House.UPPER)
	await physics_frame
	await physics_frame
	_check_furniture_front(world, &"wardrobe", House.BEDROOM_WARDROBE_FRONT,
			Vector3(0.08, 0.57, 0), 0.72)
	_check_furniture_front(world, &"reading_bookcase", House.READING_BOOKCASE_FRONT,
			Vector3(0, 0.50, 0), 0.855)
	for fixture: Array in [
		["bed", Vector3(-3, 3.92, -0.55)],
		["wardrobe", Vector3(-0.5, 4.42, 3.12)],
		["bathtub", Vector3(5.5, 3.59, -6.5)],
		["toilet", Vector3(4.5, 3.75, -6.87)],
		["sink", Vector3(3.5, 4.26, -6.97)],
		["reading_bookcase", Vector3(4.5, 4.23, 3.28)],
	]:
		await _check_decorative_pick(camera, fixture[0], fixture[1], mic)
	_check(mic.text == "Mic · Kitchen" and not context.visible
			and world._floors[&"reading_room"].material_overlay != null
			and world._floors[KITCHEN].material_overlay == null,
			"upstairs Alt excludes ground targets and does not retune the mic")
	await _screenshot("upper-alt", 167)
	alt.pressed = false
	root.push_input(alt)


func _check_furniture_front(world, id: StringName, front: Vector3i,
		standing_offset: Vector3, reach: float) -> void:
	var cell := House.furniture_center_cell(id)
	var approach := cell + front
	var origin: Vector3 = world._cell_center(approach) + standing_offset
	var ray := PhysicsRayQueryParameters3D.create(origin, origin - Vector3(front) * (reach + 0.02),
			1 << House.UPPER)
	var hit: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(ray)
	_check(House.room_at(approach) == House.room_at(cell)
			and House.can_step(approach - Vector3i.BACK, approach)
			and not hit.is_empty()
			and absf(origin.distance_to(hit.position) - reach) < 0.02
			and Vector2i(floori(hit.collider.position.x), roundi(hit.collider.position.z))
					== Vector2i(cell.x, cell.z),
			"%s has a reachable north use side with its rendered front within reach" % id)


func _check_decorative_pick(camera: Camera3D, label: String, center: Vector3, mic: Label) -> void:
	var world := current_scene.get_node("Dollhouse")
	var point := camera.unproject_position(center)
	var hit: Dictionary = world._pick(point)
	if hit.is_empty():
		_check(false, "no pick surface for " + label)
		return
	var obstacle: Dictionary = House.OBSTACLES[StringName(label)]
	var position: Vector3 = hit.collider.position
	_check(obstacle.bounds.has_point(Vector2i(floori(position.x), roundi(position.z)))
			and not hit.collider.has_meta(&"room_id")
			and not hit.collider.has_meta(&"target") and hit.collider.get_child(1).material_overlay == null,
			"%s has a solid pick surface and no target or Alt overlay" % label)
	var focus := mic.text
	await _click(point)
	_check(mic.text == focus and not current_scene.get_node("HouseHUD/Interventions").visible,
			"%s click leaves room focus unchanged and shows no context" % label)


func _screenshot(label: String, issue := 143) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-%d-%s.png" % [issue, label]
	_check(DirAccess.make_dir_recursive_absolute("res://.godot") == OK
			and root.get_texture().get_image().save_png(path) == OK, "saved screenshot " + path)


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
