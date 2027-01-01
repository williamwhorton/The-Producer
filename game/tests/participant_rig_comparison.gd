extends SceneTree
## Original #272 comparison in the shipping Rowan House scene. Launch with
## --capture, --profile, --verify, or interactively (R switches the rendering).

const Main = preload("res://main.gd")
const World = preload("res://world/dollhouse.gd")
const Figure = preload("res://world/participant_figure.gd")
const Rig = preload("res://tests/participant_rig.gd")
const Clock = preload("res://simulation/event_scheduler.gd")
const VIEW := preload("res://ui/game_window.gd").PREFERRED_MINIMUM
const STEP := Main.TICK_USEC / 1_000_000.0
const A := &"test_a"
const B := &"test_b"

var _main: Main
var _world: World
var _rigs: Dictionary[Node3D, Rig] = {}
var _use_rig := true
var _failed := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if "--verify" in args:
		_verify()
		_finish("authorized pose, grip, pause/speed, floor and lost observation")
		return
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility":
		push_error("Launch this comparison with a graphical Compatibility viewport.")
		quit(1)
		return
	root.size = VIEW
	await process_frame
	if "--capture" in args:
		await _capture()
		_finish("native-size matched baseline/rig captures in game/.godot")
	elif "--profile" in args:
		await _profile()
		_finish("warmed repeated two- and four-participant comparisons")
	else:
		var ring := "--ring" in args
		var four := "--four" in args
		_start(21 if ring or four else 47, ring, four)
		if not ring and not four:
			_seek(_quiet_parlor)
		_main.get_node("HouseHUD").set_paused(true)
		_sync(true)
		root.window_input.connect(_toggle_model)
		process_frame.connect(_live_frame)
		print("R: baseline / rig. Use the house HUD for pause, speed, floors and rotation.")


func _start(seed_value: int, ring := false, four := false) -> void:
	if is_instance_valid(_main):
		_main.free()
	_rigs.clear()
	_main = preload("res://main.tscn").instantiate()
	if four:
		_main.scenario_path = Main.FOUR_PARTICIPANT_FIXTURE
	root.add_child(_main)
	current_scene = _main
	_main.set_process(false)
	_main._scenario_seed = seed_value
	_world = _main.get_node("Dollhouse")
	_world.set_effect_audio_muted(true)
	if ring:
		_main._preparations.set_prepared(&"phone", &"parlor", true)
	_main._start_skirmish(true)
	# A paused ring can still have a pending scheduler callback at window close.
	_main.tree_exiting.connect(_main._clock.close_live_triggers)
	if ring:
		_main._select_target(&"parlor", &"room", Vector3.ZERO)
		_main._confirm_action(&"ring")
		_main._dismiss_context()
	_main.get_node("HouseHUD").set_paused(false)
	_main._process(STEP * 0.5)


func _figure(id: StringName) -> Figure:
	return _world._contestant_markers[id].get_node("PickBody/Figure")


func _sync(use_rig: bool) -> void:
	# A removed observation detaches the marker before queue_free. Discard
	# any associated rig reference immediately; no replay or pose history.
	for marker: Node3D in _rigs.keys():
		if not is_instance_valid(marker) or not marker.is_inside_tree():
			_rigs.erase(marker)
	for id: StringName in _world._contestant_markers:
		var marker: Node3D = _world._contestant_markers[id]
		var source := _figure(id)
		marker.get_node("Identity").hide()
		source.visible = not use_rig
		var rig := _rigs.get(marker) as Rig
		if not use_rig or not marker.is_visible_in_tree():
			if rig != null:
				rig.hide()
			continue
		if rig == null:
			rig = Rig.new(id, source)
			source.get_parent().add_child(rig)
			_rigs[marker] = rig
		rig.sample_pose(source, _main._clock.tick_progress())
		rig.show()


func _live_frame() -> void:
	if not is_instance_valid(_main) or not _main.is_inside_tree():
		process_frame.disconnect(_live_frame)
		root.window_input.disconnect(_toggle_model)
		return
	_main._process(root.get_process_delta_time())
	_sync(_use_rig)


func _toggle_model(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_R:
		_use_rig = not _use_rig
		print("Rendering: ", "rig" if _use_rig else "baseline")


func _seek(condition: Callable) -> bool:
	for tick in range(161):
		if condition.call():
			return true
		_main._process(STEP)
	_check(false, "seeded replay contains the requested observed sample")
	return false


func _quiet_parlor() -> bool:
	return _figure(A).pose in [&"seated_rest", &"standing_rest"] and _figure(B).pose == &"reading" \
		and _main._camera_frame.contestants.all(
			func(entry: Dictionary) -> bool: return entry.location.room_id == &"parlor")


func _close_on(target: Vector3) -> void:
	for step in 16:
		_world._zoom(MOUSE_BUTTON_WHEEL_UP)
	_world._pan(Vector2(VIEW) * 0.5 - _world.screen_anchor(target))


func _orient(id: StringName, requested: String) -> void:
	var direction := _figure(id).global_basis.z.slide(Vector3.UP).normalized()
	var camera := root.get_camera_3d()
	var best := -INF
	var turns := 0
	for step in 4:
		var view := camera.global_basis.z.rotated(Vector3.UP, step * PI / 2.0)
		var dot := view.slide(Vector3.UP).normalized().dot(direction)
		var score := dot if requested == "front" else (-dot if requested == "back" else -absf(dot))
		if score > best:
			turns = step
			best = score
	for step in turns:
		_world.rotate_view(1)
	_world.reset_overview()
	_world.update_participant_motion(_main._clock.tick_progress())


func _capture() -> void:
	_start(47)
	if _seek(_quiet_parlor):
		await _pair("quiet-default")
		_close_on(_figure(A).global_position.lerp(_figure(B).global_position, 0.5) + Vector3.UP)
		await _pair("quiet-close")
		_world.show_daylight(0.0)
		_world.show_room_lighting([{"room_id": &"parlor"}])
		_world.update_participant_motion(_main._clock.tick_progress())
		await _pair("quiet-close-dim")
	_start(21, true)
	await _pair("ring-before")
	_close_on(_figure(A).global_position + Vector3.UP)
	await _pair("ring-before-close")
	_world.reset_overview()
	_main._process(STEP)
	_check(_figure(A).pose == &"turns_toward_sound" and _figure(B).pose != &"turns_toward_sound",
		"only the authorized Parlor turn drives the coarse outward response")
	await _pair("ring-after")
	for angle in ["front", "profile", "back"]:
		_orient(A, angle)
		_close_on(_figure(A).global_position + Vector3.UP)
		await _pair("ring-close-" + angle)
		if angle == "front":
			_world.show_daylight(0.0)
			_world.show_room_lighting([{"room_id": &"parlor"}])
			_world.update_participant_motion(_main._clock.tick_progress())
			await _pair("ring-close-front-dim")
			_main._show_camera_snapshot(_main._camera_frame)
	_start(21, false, true)
	_main._show_floor(1)
	await _pair("upper-default")
	_orient(&"leena_rao", "front")
	_close_on(_figure(&"leena_rao").global_position.lerp(_figure(&"owen_price").global_position, 0.5)
		+ Vector3.UP)
	await _pair("upper-close")
	if _seek(func() -> bool: return _find_sample(&"seat") != &""):
		var id := _find_sample(&"seat")
		_focus_sample(id, "profile")
		await _pair("chair-close")
	if _seek(func() -> bool: return _find_sample(&"walk") != &""):
		var id := _find_sample(&"walk")
		_focus_sample(id, "profile")
		await _pair("walk-close")
		_main._process(STEP * 0.35)
		await _pair("walk-late-close")
	if _seek(func() -> bool: return _find_sample(&"overlap") != &""):
		var id := _find_sample(&"overlap")
		_focus_sample(id, "front")
		await _pair("overlap-close")


func _find_sample(kind: StringName) -> StringName:
	var cells := {}
	for entry: Dictionary in _main._camera_frame.contestants:
		var id: StringName = entry.contestant_id
		var cell: Vector3i = entry.location.cell
		if (kind == &"seat" and entry.has("seat")) \
				or (kind == &"walk" and _world._participant_motion[_world._contestant_markers[id]].travelling) \
				or (kind == &"overlap" and cells.has(cell)):
			return id
		cells[cell] = true
	return &""


func _focus_sample(id: StringName, angle: String) -> void:
	_main._show_floor(_world._contestant_markers[id].get_meta(&"cell").y)
	_orient(id, angle)
	_close_on(_figure(id).global_position + Vector3.UP * 0.8)


func _pair(label: String) -> void:
	print("%s: tick %d, floor %d, orthographic span %.3f" % [
		label, _main._clock.current_tick(), _world._displayed_floor, root.get_camera_3d().size])
	for use_rig in [false, true]:
		_sync(use_rig)
		await RenderingServer.frame_post_draw
		var image := root.get_texture().get_image()
		var basename := "issue-272-%s-%s.png" % [label, "rig" if use_rig else "baseline"]
		_check(image.get_size() == VIEW, "capture must be %s, got %s" % [VIEW, image.get_size()])
		_check(image.save_png("res://.godot/" + basename) == OK, "write " + basename)


func _profile() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	OS.low_processor_usage_mode = false
	print("Viewport %s, Compatibility, vsync mode %s, uncapped" % [root.size, DisplayServer.window_get_vsync_mode()])
	for cast_size in [2, 4]:
		_start(21, false, cast_size == 4)
		if not _seek(func() -> bool: return _visible_count() == cast_size):
			return
		print("Seed 21, %d visible, tick %d, floor %d" % [
			cast_size, _main._clock.current_tick(), _world._displayed_floor])
		_sync(true)
		_print_geometry()
		for repeat in 3:
			for use_rig in ([false, true] if repeat % 2 == 0 else [true, false]):
				await _profile_sample(use_rig, repeat + 1)


func _visible_count() -> int:
	var count := 0
	for marker: Node3D in _world._contestant_markers.values():
		count += int(marker.is_visible_in_tree())
	return count


func _print_geometry() -> void:
	var baseline_surfaces := 0
	var rig_surfaces := 0
	var rig_vertices := 0
	for id: StringName in _world._contestant_markers:
		var marker: Node3D = _world._contestant_markers[id]
		if not marker.is_visible_in_tree():
			continue
		var source := _figure(id)
		for part: MeshInstance3D in source._meshes:
			if source.is_ancestor_of(part) and (not source._book.is_ancestor_of(part) or source._book.visible) \
					and part.visible:
				baseline_surfaces += part.mesh.get_surface_count()
		var mesh: ArrayMesh = _rigs[marker]._model.mesh
		rig_surfaces += mesh.get_surface_count()
		rig_vertices += mesh.surface_get_array_len(0)
	print("Visible participant material surfaces: baseline %d, rig %d; %d bone-weighted vertices" % [
		baseline_surfaces, rig_surfaces, rig_vertices])


func _profile_sample(use_rig: bool, repeat: int) -> void:
	var frames: Array[float] = []
	var adapter: Array[float] = []
	var previous := Time.get_ticks_usec()
	for frame in 300:
		_world.update_participant_motion(_main._clock.tick_progress())
		var start := Time.get_ticks_usec()
		_sync(use_rig)
		var elapsed := Time.get_ticks_usec() - start
		await RenderingServer.frame_post_draw
		var now := Time.get_ticks_usec()
		if frame >= 60:
			frames.append((now - previous) / 1000.0)
			adapter.append(elapsed / 1000.0)
		previous = now
	frames.sort()
	adapter.sort()
	print("%s %d: median/p95 %.3f/%.3f ms; adapter CPU %.3f/%.3f ms; draw calls %d; texture bytes %d" % [
		"rig" if use_rig else "baseline", repeat, frames[119], frames[227], adapter[119], adapter[227],
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED)])


func _verify() -> void:
	_start(21, true)
	_sync(true)
	var mouth := _rigs[_world._contestant_markers[A]]._poses[3].basis.get_scale().y
	_main._process(STEP)
	_sync(true)
	var marker: Node3D = _world._contestant_markers[A]
	var rig := _rigs[marker]
	_check(_figure(A).pose == &"turns_toward_sound" and _figure(B).pose != &"turns_toward_sound"
		and rig._poses[3].basis.get_scale().y > mouth, "the actual turn drives the sampled facial change")
	var pose := rig._poses.duplicate()
	var observed: Dictionary = _main._runtime.camera_snapshot()
	_main.get_node("HouseHUD").set_paused(true)
	_main._process(STEP * 5.0)
	_sync(false)
	_sync(true)
	_check(rig._poses == pose and _main._runtime.camera_snapshot() == observed,
		"pause holds the pose; toggling rendering does not mutate observation")
	_main._show_floor(1)
	_sync(true)
	_check(not rig.is_visible_in_tree(), "the downstairs ring turn stays hidden upstairs")
	_main._show_floor(0)
	_main.get_node("HouseHUD").set_paused(false)
	_main._set_speed(Clock.Speed.FAST)
	_main._process(STEP * 0.5)
	_check(_main._clock.current_tick() == 2, "playback advances on the existing faster clock")
	# Controlled loss at the observation/presenter seam, with a prior sample.
	_world.show_contestants([] as Array[Dictionary], observed.contestants, _main._participant_names)
	_sync(true)
	_check(_rigs.is_empty() and not rig.is_inside_tree(), "loss detaches the visual without a lingering pose")
	_start(47)
	if _seek(_quiet_parlor):
		_sync(true)
		var reader := _rigs[_world._contestant_markers[B]]
		var source := _figure(B)
		_check(source._book.visible and reader._poses[5] == source._book.transform
			and reader._poses[8].origin == source._hands[0].position
			and reader._poses[14].origin == source._hands[1].position,
			"book and both hands use the observed grip targets")


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failed = true
		push_error("FAIL: " + message)


func _finish(message: String) -> void:
	if is_instance_valid(_main):
		_main.free()
	if not _failed:
		print("PASS: " + message)
	quit(int(_failed))
