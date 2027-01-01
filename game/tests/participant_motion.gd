extends SceneTree

const Main = preload("res://main.gd")
const House = preload("res://simulation/house_layout.gd")
const Projector = preload("res://observation/observation_projector.gd")
const Figure = preload("res://world/participant_figure.gd")
const World = preload("res://world/dollhouse.gd")
const Scene = preload("res://main.tscn")
const MARA := &"test_a"
const STEP := Main.TICK_USEC / 1_000_000.0

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _check_live_motion()
	await _check_shared_edge()
	await _check_swap_and_stationary()
	_check_boundaries()
	_check_checkpoint()
	var baseline := _replay(Main.Scheduler.Speed.NORMAL, 1.0, false)
	_check(baseline.walk[MARA][2] == &"moving" and not baseline.history.is_empty()
			and baseline.orders == 0 and baseline.snapshot.tick == 12 and baseline.phase == 0.5,
			"replay actually executes the queued ring and attends the Study exchange")
	for rate: float in [0.5, 1.0, 2.0, 4.0]:
		var speed: int = {0.5: Main.Scheduler.Speed.SLOW, 1.0: Main.Scheduler.Speed.NORMAL,
				2.0: Main.Scheduler.Speed.FAST, 4.0: Main.Scheduler.Speed.VERY_FAST}[rate]
		_check(_replay(speed, rate, true) == baseline,
				"catch-up at rate %s matches the mid-walk picture and later camera and history" % rate)
	if _failures == 0:
		print("PASS: continuous motion; exact pause and catch-up; legal camera endpoints; shared-edge, swap and stationary picking")
	quit(int(_failures > 0))


func _start(with_ring := false) -> Main:
	var main: Main = Scene.instantiate()
	root.add_child(main)
	main.set_process(false)
	main._scenario_seed = 21
	if with_ring:
		main._preparations.set_prepared(&"phone", &"parlor", true)
	main._start_skirmish(true)
	if with_ring:
		main._select_target(&"parlor", &"room", Vector3.ZERO)
		main._confirm_action(&"ring")
		main._select_target(&"study", &"room", Vector3.ZERO)
		main._dismiss_context()
	main.get_node("HouseHUD/TimeControls/Pause").button_pressed = false
	return main


func _check_live_motion() -> void:
	var main := _start(true)
	var world: World = main.get_node("Dollhouse")
	var marker: Node3D = world._contestant_markers[MARA]
	var body: StaticBody3D = marker.get_node("PickBody")
	var figure: Figure = body.get_node("Figure")
	var initial_yaw := body.rotation.y
	main._process(STEP)
	_check(figure.pose == &"turns_toward_sound" and body.rotation.y == initial_yaw,
			"the ring starts a visible turn from the prior heading, rather than snapping")
	main._process(STEP * 0.2)
	var turn := body.rotation.y
	_check(not is_zero_approx(angle_difference(initial_yaw, turn))
			and not is_zero_approx(angle_difference(turn, world._participant_motion[marker].yaw))
			and figure._head.rotation.x < 0.0 and figure._head.rotation.x > -0.24,
			"an intermediate frame blends both heading and the observed physical reaction")
	await _capture("ring-turn")
	main._process(STEP * 0.3)
	await _capture("ring-turned")
	var found := false
	for i in 12:
		main._process(STEP)
		var motion: Dictionary = world._participant_motion[marker]
		if not motion.travelling or motion.doorway:
			continue
		found = true
		var start := world._cell_center(motion.from_cell)
		var finish := marker.position
		_check(body.global_position.is_equal_approx(start.lerp(finish, 0.5)),
				"the visible walker reaches the center of the authorized edge mid-tick")
		_check(marker.get_node("Occupancy").global_position.is_equal_approx(finish + Vector3.UP * 0.25),
				"the placement obstruction stays at the current observed center")
		var foot := figure._boots[0].position
		_check(not is_zero_approx(foot.z - 0.039), "walking at half phase has a rendered stride")
		main.get_node("HouseHUD/TimeControls/Pause").button_pressed = true
		var frozen := _picture(world)
		var observed := main._runtime.camera_snapshot()
		var speeds: OptionButton = main.get_node("HouseHUD/TimeControls/Speed")
		speeds.select(3)
		speeds.item_selected.emit(3)
		main._process(STEP * 20)
		_check(_picture(world) == frozen and main._runtime.camera_snapshot() == observed
				and main._clock.tick_progress() == 0.5 and main._selected_room == &"study",
				"pause freezes exact fractional motion and does not retune the microphone")
		await _capture("walk-paused")
		var shape: CollisionShape3D = body.get_node("Shape")
		await physics_frame
		await physics_frame
		var hit := world._pick(world.screen_anchor(shape.global_position))
		_check(hit.get("collider") == body, "the same-room silhouette is pickable mid-step")
		main.get_node("HouseHUD/TimeControls/Pause").button_pressed = false
		main._process(STEP * 0.25 / 4.0)
		_check(body.global_position.is_equal_approx(start.lerp(finish, 0.75))
				and figure._boots[0].position != foot and main._clock.tick_progress() == 0.75,
				"Very Fast resumes from exactly the frozen phase, including the gait")
		await _capture("walk-resumed")
		break
	_check(found, "the normal seed-21 run includes a same-room walking segment")
	main.free()


func _check_shared_edge() -> void:
	var main := _start()
	main.get_node("HouseHUD/TimeControls/Pause").button_pressed = true
	var world: World = main.get_node("Dollhouse")
	var parlor := Projector.new([&"parlor"], [])
	var names: Dictionary[StringName, String] = {&"leena_rao": "Leena Rao", &"owen_price": "Owen Price"}
	var from := Vector3i(-4, 0, 0)
	var into := Vector3i(-3, 0, 0)
	var actors: Dictionary[StringName, Dictionary] = {}
	for id: StringName in names:
		actors[id] = {"cell": from, "last_move_tick": 1, "facing": Vector2i.RIGHT}
	var previous: Array[Dictionary] = parlor._project_cameras(1, actors).contestants
	for id: StringName in names:
		actors[id].cell = into
		actors[id].last_move_tick = 2
	var observed: Array[Dictionary] = parlor._project_cameras(2, actors).contestants
	world.show_contestants(observed, previous, names)
	world.update_participant_motion(0.5)
	await physics_frame
	await physics_frame
	for id: StringName in names:
		var marker: Node3D = world._contestant_markers[id]
		var body: StaticBody3D = marker.get_node("PickBody")
		var shape: CollisionShape3D = body.get_node("Shape")
		var hit := world._pick(world.screen_anchor(shape.global_position))
		_check(hit.get("collider") == body, "mid-step body click selects %s on a shared edge" % names[id])
		var occupancy: StaticBody3D = marker.get_node("Occupancy")
		_check(occupancy.global_position.is_equal_approx(world._cell_center(into) + Vector3.UP * 0.25),
				"shared-edge presentation keeps %s's occupancy at the observed endpoint" % names[id])
	await _capture("shared-edge")
	main.free()


func _check_swap_and_stationary() -> void:
	var main := _start()
	main.get_node("HouseHUD/TimeControls/Pause").button_pressed = true
	var world: World = main.get_node("Dollhouse")
	var parlor := Projector.new([&"parlor"], [])
	var names: Dictionary[StringName, String] = {&"leena_rao": "Leena Rao", &"owen_price": "Owen Price"}
	var first := Vector3i(-4, 0, 0)
	for edge: Vector3i in [Vector3i.RIGHT, Vector3i.BACK]:
		var second := first + edge
		_check(House.can_step(first, second), "swap fixture uses an actual walkable Parlor edge")
		var facing := Vector2i(edge.x, edge.z)
		var actors: Dictionary[StringName, Dictionary] = {
			&"leena_rao": {"cell": first, "facing": facing},
			&"owen_price": {"cell": second, "facing": -facing},
		}
		var previous: Array[Dictionary] = parlor._project_cameras(1, actors).contestants
		actors[&"leena_rao"].cell = second
		actors[&"owen_price"].cell = first
		for actor: Dictionary in actors.values():
			actor.last_move_tick = 2
		var observed: Array[Dictionary] = parlor._project_cameras(2, actors).contestants
		world.show_contestants(observed, previous, names)
		for phase: float in [0.0, 0.5, 1.0]:
			world.update_participant_motion(phase)
			for i in names.size():
				var marker: Node3D = world._contestant_markers[names.keys()[i]]
				var start := world._cell_center(previous[i].location.cell)
				var finish := world._cell_center(observed[i].location.cell)
				var body: StaticBody3D = marker.get_node("PickBody")
				var offset := body.global_position - start.lerp(finish, phase)
				_check(is_zero_approx(offset.dot(Vector3(edge))) and is_zero_approx(offset.y)
						and (offset.length() < 0.5 if phase == 0.5 else offset.is_zero_approx()),
						"swap stays on its floor and within the authorized edge's two cells")
		world.update_participant_motion(0.5)
		await _capture("swap-midpoint" if edge == Vector3i.RIGHT else "swap-midpoint-row")
		await _check_readable_pair(main, observed, "halfway through a swap")

	var stationary: Dictionary[StringName, Dictionary] = {
		&"leena_rao": {"cell": first},
		&"owen_price": {"cell": first},
	}
	var previous: Array[Dictionary] = parlor._project_cameras(3, stationary).contestants
	var observed: Array[Dictionary] = parlor._project_cameras(4, stationary).contestants
	world.show_contestants(observed, previous, names)
	world.update_participant_motion(0.5)
	await _capture("shared-stationary")
	await _check_readable_pair(main, observed, "while sharing a stationary cell")
	var picture := _picture(world)
	observed.reverse()
	previous.reverse()
	world.show_contestants(observed, previous, names)
	world.update_participant_motion(0.5)
	_check(_picture(world) == picture, "stationary separation is independent of observation order")
	main.free()


func _check_readable_pair(main: Main, observed: Array[Dictionary], situation: String) -> void:
	var world: World = main.get_node("Dollhouse")
	var focus := main._selected_room
	await physics_frame
	await physics_frame
	var label_points: Array[Vector2] = []
	for entry: Dictionary in observed:
		var marker: Node3D = world._contestant_markers[entry.contestant_id]
		var body: StaticBody3D = marker.get_node("PickBody")
		var shape: CollisionShape3D = body.get_node("Shape")
		var click := InputEventMouseButton.new()
		click.button_index = MOUSE_BUTTON_LEFT
		click.pressed = true
		click.position = world.screen_anchor(shape.global_position)
		root.push_input(click, true)
		await physics_frame
		await physics_frame
		_check(main._selected_contestant == entry.contestant_id and main._selected_room == focus,
				"%s independently selects its dossier without retuning %s" % [entry.contestant_id, situation])
		main._dismiss_context()
		var label: Label3D = marker.get_node("Identity")
		label_points.append(world.screen_anchor(label.global_position))
		var occupancy: StaticBody3D = marker.get_node("Occupancy")
		_check(occupancy.global_position.is_equal_approx(
				world._cell_center(entry.location.cell) + Vector3.UP * 0.25)
				and occupancy.collision_layer == World.PARTICIPANT_OCCUPANCY_LAYER,
				"placement obstruction stays at the observed cell " + situation)
	var camera := world.get_node("Camera3D") as Camera3D
	var units_per_pixel := camera.size / root.get_visible_rect().size.y
	_check(absf(label_points[0].y - label_points[1].y) * units_per_pixel >= 0.26,
			"identity labels occupy separate rows " + situation)


func _check_boundaries() -> void:
	var main := _start()
	var world: World = main.get_node("Dollhouse")
	var parlor := Projector.new([&"parlor"], [])
	var all := Projector.new(House.ROOMS.keys(), [])
	var from := Vector3i(-1, 0, 0)
	var into := Vector3i(0, 0, 0)
	var first := _capture_cell(all, from, 1)
	var next := _capture_cell(all, into, 2)
	world.show_contestants(next, first, main._participant_names)
	var marker: Node3D = world._contestant_markers[MARA]
	var body: StaticBody3D = marker.get_node("PickBody")
	world.update_participant_motion(0.25)
	_check(body.collision_layer == 0 and marker.get_node("Occupancy").collision_layer != 0,
			"the old half of a doorway step cannot select the destination room")
	world.update_participant_motion(0.75)
	_check(body.collision_layer == World.PARTICIPANT_PICK_LAYER and body.get_meta(&"room_id") == &"study",
			"on the destination side the visible body can pick the actual room")
	var absent := _capture_cell(parlor, into, 2)
	world.show_contestants(absent, first, main._participant_names)
	_check(absent.is_empty() and not world._contestant_markers.has(MARA)
			and marker.get_parent() == null, "loss of coverage removes rendering and picking immediately")
	world.show_contestants(_capture_cell(parlor, from, 3), absent, main._participant_names)
	world.update_participant_motion(0.1)
	marker = world._contestant_markers[MARA]
	body = marker.get_node("PickBody")
	_check(body.global_position == world._cell_center(from), "reacquisition starts at the visible endpoint")
	for gap: Array in [
		[_capture_cell(all, from, 1), _capture_cell(all, into, 3)], # Skipped observation.
		[_capture_cell(all, Vector3i(-1, 0, 1), 1), _capture_cell(all, Vector3i(0, 0, 1), 2)], # Wall.
		[_capture_cell(all, House.PHONE_CELL, 1), _capture_cell(all, House.PHONE_APPROACH, 2)], # Solid prop.
	]:
		world.show_contestants(gap[1], gap[0], main._participant_names)
		world.update_participant_motion(0.3)
		_check(body.global_position == marker.global_position,
				"no travel or gait is invented across missing observations, walls or furniture")
	_check(first[0].keys().all(func(key: String) -> bool:
		return key in ["contestant_id", "source", "tick", "location", "activity", "facing"]),
			"animation endpoints expose no route, appraisal, or hidden intention")
	main.free()


func _capture_cell(projector: Projector, cell: Vector3i, tick: int) -> Array[Dictionary]:
	var actors: Dictionary[StringName, Dictionary] = {
		MARA: {"cell": cell, "last_move_tick": tick, "route": [House.PHONE_CELL], "fear": 9},
	}
	return projector._project_cameras(tick, actors).contestants


func _check_checkpoint() -> void:
	var main := _start(true)
	var timing: Dictionary = main._scenario.timing
	main._next_checkpoint_second = timing.start_second + roundi(2.5 * timing.calendar_seconds_per_tick)
	main._process(STEP * 10)
	var world: World = main.get_node("Dollhouse")
	var marker: Node3D = world._contestant_markers[MARA]
	var body: StaticBody3D = marker.get_node("PickBody")
	var midpoint := world._cell_center(world._participant_motion[marker].from_cell).lerp(marker.position, 0.5)
	var frozen := _picture(world)
	main._process(STEP * 1000)
	_check(main.get_node("HouseHUD/RoundCheckpoint").visible
			and main._clock.current_tick() == 2 and main._clock.tick_progress() == 0.5
			and not body.global_position.is_equal_approx(marker.position)
			and body.global_position.is_equal_approx(midpoint) and _picture(world) == frozen,
			"the checkpoint freezes at the exact mid-step waypoint despite a multi-tick frame")
	main.free()


func _replay(speed: int, rate: float, batch: bool) -> Dictionary:
	var main := _start(true)
	main._set_speed(speed)
	var world: World = main.get_node("Dollhouse")
	if batch:
		main._process(STEP * 2.5 / rate)
	else:
		for i in 10:
			main._process(STEP * 0.25 / rate)
	var walk := _picture(world)
	if batch:
		main._process(STEP * 10 / rate)
	else:
		for i in 40:
			main._process(STEP * 0.25 / rate)
	var result := {
		"walk": walk,
		"snapshot": main._runtime.camera_snapshot(),
		"history": main._runtime.attended_speech_history(),
		"orders": main._pending_orders.size(),
		"picture": _picture(world),
		"phase": main._clock.tick_progress(),
	}
	main.free()
	return result


func _picture(world: World) -> Dictionary:
	var picture := {}
	for id: StringName in world._contestant_markers:
		var marker: Node3D = world._contestant_markers[id]
		var body: StaticBody3D = marker.get_node("PickBody")
		var figure: Figure = body.get_node("Figure")
		picture[id] = [marker.position, body.transform, figure.pose, figure._head.transform,
			figure._boots[0].position, figure._hands[0].position, body.collision_layer]
	return picture


func _capture(suffix: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-235-%s.png" % suffix
	_check(root.get_texture().get_image().save_png(path) == OK, "saved " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
