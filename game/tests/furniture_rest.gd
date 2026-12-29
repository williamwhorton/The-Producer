extends SceneTree
## Controlled starts exercise ordinary decisions through the live scene.

const House = preload("res://simulation/house_layout.gd")
const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const A := &"test_a"
const B := &"test_b"
const PARLOR_CHAIR := &"parlor_chair"
const READING_CHAIR := &"reading_chair"
const STUDY_REST := Vector3i(3, 0, 1)

var _main: Main
var _world: Node3D
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_main = load("res://main.tscn").instantiate()
	root.add_child(_main)
	current_scene = _main
	_main.set_process(false)
	_main._scenario_seed = 21
	await _restart()
	_world = _main.get_node("Dollhouse")
	var runtime := _main._runtime
	var approach := House.seat_approach(PARLOR_CHAIR)
	var start := approach + Vector3i.BACK
	_start_rest_choices(start, start)
	_tick()
	_check(runtime._actors[A].route == [approach] and runtime._actors[B].route == [approach],
			"both independently plan a walk to the chair's usable side")
	_tick()
	_check(_entry(A).activity == &"moving" and _entry(A).location.cell == approach
			and not _entry(A).has("seat"), "arrival is a legal footstep, not a seated pose")
	_tick()
	_check_seat(A, PARLOR_CHAIR)
	_check_standing(B, approach)
	await _check_cushion(PARLOR_CHAIR)
	await _capture("parlor-contested", approach)

	# Give the seated participant individually perceived disturbance evidence.
	runtime.perceive_event(House.PHONE_CELL, Runtime.Cue.TELEPHONE_RING, [A])
	_tick()
	_check(not _entry(A).has("seat") and runtime._actors[A].activity == &"avoid"
			and runtime._actors[A].cell == approach, "reaction releases the chair at the walkable approach")
	_check_standing(B, approach)
	_tick()
	_main._process(_main._scenario.timing.normal_tick_usec / 2_000_000.0)
	await _capture("parlor-interrupted", approach)
	# The next ordinary decision can use the released seat.
	runtime._actors[B].ordinary.remaining = 1
	_tick()
	runtime._actors[B].last_occupation = &"read"
	_tick()
	_tick()
	_check_seat(B, PARLOR_CHAIR)
	# Departure must also end occupancy before the first step.
	runtime._actors[B].staging_suspicion = 8
	_tick()
	_check(not _entry(B).has("seat") and runtime._actors[B].activity == &"leave"
			and runtime._actors[B].route == House.route_to_exit(approach, &"front").slice(1),
			"voluntary departure releases the seat and takes the ordinary exit route")

	await _restart()
	var upper := House.seat_approach(READING_CHAIR)
	_start_rest_choices(upper + Vector3i.FORWARD, STUDY_REST)
	_main._show_floor(House.UPPER)
	_tick()
	_tick()
	_check_standing(B, STUDY_REST)
	_tick()
	_check_seat(A, READING_CHAIR)
	await _check_cushion(READING_CHAIR)
	_check(not _world._contestant_markers[B].visible, "downstairs figure is hidden upstairs")
	await _capture("reading-chair", upper)
	_main._show_floor(House.GROUND)
	_check(not _world._contestant_markers[A].visible, "upstairs figure is hidden downstairs")
	await _capture("study-standing", STUDY_REST)

	# The only cross-floor route is the shared stair. A blocked landing makes
	# the chair unreachable without affecting a legal same-floor break.
	var landing: Vector3i = House.STAIRS[0][0]
	_check(House.find_route(STUDY_REST, upper, [landing]).is_empty()
			and House.find_route(STUDY_REST, STUDY_REST, [landing]) == [STUDY_REST],
			"route solver rejects an unreachable seat approach and permits a standing break")
	for seat: StringName in House.REST_SEATS:
		var cell := House.furniture_center_cell(seat)
		_check(not House.is_walkable(cell) and House.find_route(STUDY_REST, cell).is_empty()
				and House.is_walkable(House.seat_approach(seat)),
				"chairs have a solid footprint and a distinct walkable use side")
	await _check_furnished_clearance()

	await _restart()
	_check(_main._clock.current_tick() == 0 and not _entry(A).has("seat") and not _entry(B).has("seat"),
			"restart starts with standing participants and no carried seat occupancy")
	await _capture("restart", approach)
	_main.free()
	if _failures == 0:
		print("PASS: ordinary chair access, exclusive seat use, standing fallback, interruption, departure, furniture clearance on both floors and restart")
	quit(int(_failures > 0))


func _start_rest_choices(first: Vector3i, second: Vector3i) -> void:
	for id: StringName in [A, B]:
		var actor: Dictionary = _main._runtime._actors[id]
		actor.cell = first if id == A else second
		# A previously completed reading occupation makes a break preferable.
		actor.last_occupation = &"read"


func _tick() -> void:
	_main._process(_main._scenario.timing.normal_tick_usec / 1_000_000.0)


func _restart() -> void:
	if _main._runtime != null:
		_main._abandon_skirmish()
		_main._new_skirmish()
		await scene_changed
		_main = current_scene
		_main.set_process(false)
		_main._scenario_seed = 21
	_main._start_skirmish()
	_world = _main.get_node("Dollhouse")


func _entry(id: StringName) -> Dictionary:
	for observation: Dictionary in _main._runtime.camera_snapshot().contestants:
		if observation.contestant_id == id:
			return observation
	return {}


func _check_seat(id: StringName, seat: StringName) -> void:
	var entry := _entry(id)
	var marker: Node3D = _world._contestant_markers[id]
	var body: StaticBody3D = marker.get_node("PickBody")
	var figure: Node3D = body.get_node("Figure")
	var cell := House.furniture_center_cell(seat)
	var front: Vector3i = House.OBSTACLES[seat].seat_front
	_check(entry.get("seat") == seat and entry.location.cell == cell
			and entry.get("facing") == Vector2i(front.x, front.z)
			and _main._runtime._actors[id].cell == House.seat_approach(seat)
			and figure.pose == &"seated_rest" and body.position == Vector3.ZERO
			and marker.position == _world._cell_center(cell),
			"%s sits in the authored chair, faces its use side and keeps a legal exit pose" % id)


func _check_standing(id: StringName, cell: Vector3i) -> void:
	var entry := _entry(id)
	var figure: Node3D = _world._contestant_markers[id].get_node("PickBody/Figure")
	_check(entry.activity == &"resting" and entry.location.cell == cell and not entry.has("seat")
			and figure.pose == &"standing_rest" and not figure._thighs[0].visible,
			"%s rests on foot in clear space" % id)


func _check_furnished_clearance() -> void:
	for floor: int in [House.GROUND, House.UPPER]:
		_main._show_floor(floor)
		await physics_frame
		await physics_frame
		var space := _world.get_world_3d().direct_space_state as PhysicsDirectSpaceState3D
		var core := BoxShape3D.new()
		core.size = Vector3(0.44, 2.10, 0.44)
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = core
		query.collision_mask = 1 << floor
		for room: Dictionary in House.ROOMS.values():
			if room.floor != floor:
				continue
			for row in range(room.bounds.position.y, room.bounds.end.y):
				for column in range(room.bounds.position.x, room.bounds.end.x):
					var cell := Vector3i(column, floor, row)
					if not House.is_walkable(cell):
						continue
					var center: Vector3 = _world._cell_center(cell) + Vector3.UP * 1.10
					_check_space(space, query, center, str(cell))
					for direction: Vector3i in [Vector3i.RIGHT, Vector3i.BACK]:
						if House.can_step(cell, cell + direction):
							query.motion = Vector3(direction)
							var fraction := space.cast_motion(query)
							_check(fraction[0] == 1.0, "clear body sweep from %s toward %s" %
									[cell, direction])
							query.motion = Vector3.ZERO


func _check_cushion(seat: StringName) -> void:
	await physics_frame
	await physics_frame
	var cell := House.furniture_center_cell(seat)
	var center: Vector3 = _world._cell_center(cell)
	var ray := PhysicsRayQueryParameters3D.create(center + Vector3.UP, center, 1 << cell.y)
	var hit := _world.get_world_3d().direct_space_state.intersect_ray(ray) as Dictionary
	_check(not hit.is_empty() and is_equal_approx(hit.position.y - center.y, House.OBSTACLES[seat].seat_height),
			"%s has real cushion geometry at the seated pose anchor" % seat)


func _check_space(space: PhysicsDirectSpaceState3D, query: PhysicsShapeQueryParameters3D,
		center: Vector3, description: String) -> void:
	query.transform.origin = center
	var hits := space.intersect_shape(query, 1)
	_check(hits.is_empty(), "walkable body clearance at %s (hit %s)" %
			[description, "" if hits.is_empty() else hits[0].collider.position])


func _capture(label: String, cell: Vector3i) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	var camera := root.get_camera_3d()
	var previous := camera.transform
	var previous_size := camera.size
	var target: Vector3 = _world._cell_center(cell) + Vector3.UP * 0.56
	var side := -4 if label == "study-standing" else 4
	camera.position = target + Vector3(side, 4, -4)
	camera.look_at(target)
	camera.size = 5.0
	await process_frame
	RenderingServer.force_draw(false)
	var path := "res://.godot/issue-234-%s.png" % label
	_check(root.get_texture().get_image().save_png(path) == OK, "capture " + path)
	camera.transform = previous
	camera.size = previous_size


func _check(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + message)
