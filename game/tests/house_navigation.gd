extends SceneTree

const Layout = preload("res://simulation/house_layout.gd")
const PARLOR_DOOR := Vector3i(-1, 0, 0)
const STUDY_DOOR := Vector3i(0, 0, 0)
const START := Vector3i(-3, 0, 2)
const THRESHOLD := Vector3i(2, 0, 2)
const EXTERIOR := Vector3i(2, 0, 3)

var _failures := 0


func _initialize() -> void:
	_test_plan()
	_test_routes()
	_test_expansion()
	_test_stairs()
	_test_furniture()
	if _failures == 0:
		print("PASS: house cells, doorway constraints, shortest routes, and exit threshold")
	quit(0 if _failures == 0 else 1)


func _test_plan() -> void:
	var rows := ["###..###", "###..###", "........", "........", "........"]
	for row in range(-2, 3):
		for column in range(-4, 4):
			var cell := Vector3i(column, 0, row)
			var room_id := &"parlor" if column < 0 else &"study"
			_check(Layout.room_at(cell) == room_id, "expected room at %s" % cell)
			var walkable: bool = rows[row + 2][column + 4] == "."
			_check(Layout.is_walkable(cell) == walkable, "expected occupancy at %s" % cell)
		var west := Vector3i(-1, 0, row)
		var east := Vector3i(0, 0, row)
		_check(Layout.can_step(west, east) == (row == 0), "east partition at row %d" % row)
		_check(Layout.can_step(east, west) == (row == 0), "west partition at row %d" % row)
	_check(not Layout.can_step(START, START + Vector3i(1, 0, -1)), "no diagonal shortcuts")
	_check(not Layout.can_step(START, START + Vector3i(2, 0, 0)), "no skipped cells")
	_check(not Layout.can_step(THRESHOLD, EXTERIOR), "exit is not outdoor traversal")
	_check(not Layout.can_step(START, START + Vector3i.UP), "no approved floor connection")


func _test_routes() -> void:
	var route := Layout.route_to_exit(START, &"front")
	_check(route.size() == 10, "shortest exit route uses nine steps with the partition in place")
	_check(not route.is_empty() and route.front() == START and route.back() == THRESHOLD,
			"route stops inside the exit")
	var door_index := route.find(PARLOR_DOOR)
	_check(door_index >= 0 and route.find(STUDY_DOOR) == door_index + 1, "route crosses the doorway")
	for index in range(1, route.size()):
		_check(Layout.can_step(route[index - 1], route[index]), "exit route uses valid steps")

	var reversed := Layout.find_route(THRESHOLD, START)
	_check(reversed.size() == 10, "reverse route is reachable")
	var reverse_door_index := reversed.find(STUDY_DOOR)
	_check(reverse_door_index >= 0 and reversed.find(PARLOR_DOOR) == reverse_door_index + 1,
			"doorway can be crossed in reverse")
	_check(Layout.route_to_exit(START, &"front", [PARLOR_DOOR]).is_empty(),
			"open endpoints can be unreachable when the sole doorway landing is obstructed")
	_check(Layout.route_to_exit(START, &"front", [THRESHOLD]).is_empty(), "blocked exit threshold")
	_check(Layout.route_to_exit(START, &"missing").is_empty(), "unknown exit")
	_check(Layout.find_route(START, EXTERIOR).is_empty(), "out-of-bounds goal")
	_check(Layout.find_route(START, START + Vector3i.UP).is_empty(), "unsupported floor goal")
	_check(Layout.find_route(START, Vector3i(2, 0, -1)).is_empty(), "furniture-blocked goal")
	_check(Layout.find_route(Vector3i(-3, 0, -2), START).is_empty(), "furniture-blocked start")
	_check(Layout.find_route(START, START) == [START], "valid zero-step route")

	var detour_start := Vector3i(-4, 0, 0)
	var detour_goal := Vector3i(-2, 0, 0)
	var obstruction := Vector3i(-3, 0, 0)
	var detour := Layout.find_route(detour_start, detour_goal, [obstruction])
	_check(detour.size() == 5 and detour.front() == detour_start and detour.back() == detour_goal,
			"search finds a four-step detour instead of failing at the first obstruction")
	_check(obstruction not in detour, "detour avoids the obstructed cell")
	for index in range(1, detour.size()):
		_check(Layout.can_step(detour[index - 1], detour[index]), "detour uses valid steps")


func _test_expansion() -> void:
	var bathroom := Vector3i(-2, 0, -4)
	var bedroom_door := Vector3i(0, 0, -3)
	var shelf_landing := Vector3i(0, 0, -2)
	_check(Layout.can_step(bedroom_door, shelf_landing)
			and Layout.can_step(shelf_landing, bedroom_door), "Study–Bedroom doorway works in both directions")
	_check(not Layout.can_step(Vector3i(-1, 0, -2), Vector3i(-1, 0, -3)),
			"the bathroom shares a wall with Parlor, not a doorway")
	_check(Layout.rooms_are_adjacent(&"bedroom", &"bathroom")
			and Layout.rooms_are_adjacent(&"study", &"bedroom")
			and not Layout.rooms_are_adjacent(&"study", &"bathroom")
			and not Layout.rooms_are_adjacent(&"parlor", &"bathroom"),
			"audio adjacency uses actual doors, not wall contact or transitive reach")
	var route := Layout.route_to_exit(bathroom, &"front")
	var rooms: Array[StringName] = []
	for index in route.size():
		var room_id := Layout.room_at(route[index])
		if rooms.is_empty() or rooms.back() != room_id:
			rooms.append(room_id)
		if index > 0:
			_check(Layout.can_step(route[index - 1], route[index]), "expanded exit route uses legal steps")
	_check(rooms == [&"bathroom", &"bedroom", &"study"] and route.back() == THRESHOLD,
			"the bathroom reaches the original legal exit through both doors")
	_check(Layout.route_to_exit(bathroom, &"front", [bedroom_door]).is_empty(),
			"blocking the only Study–Bedroom passage cuts off the rear rooms")
	for room_id: StringName in Layout.ROOMS:
		var room: Dictionary = Layout.ROOMS[room_id]
		var bounds: Rect2i = room.bounds
		for row in range(bounds.position.y, bounds.end.y):
			for column in range(bounds.position.x, bounds.end.x):
				var cell := Vector3i(column, room.floor, row)
				_check(Layout.room_at(cell) == room_id, "room bounds do not overlap at %s" % cell)
				if Layout.is_walkable(cell):
					_check(not Layout.route_to_exit(cell, &"front").is_empty(),
							"every walkable cell can reach the original exit: %s" % cell)


func _test_stairs() -> void:
	var lower := Vector3i(3, 0, -5)
	var upper := Vector3i(1, 1, -5)
	_check(Layout.validate_stairs().is_empty(), "authored stair flight is valid")
	for invalid in [
		[[lower]], [[lower, lower]], [[lower, upper + Vector3i.UP]],
		[[Vector3i(3, 0, -2), Vector3i(1, 1, -2)]], [[lower, upper], [lower, upper]],
		[[Vector3i(1, 0, -4), Vector3i(-1, 1, -4)]],
	]:
		_check(not Layout.validate_stairs(invalid).is_empty(), "reject invalid stair data: %s" % [invalid])
	_check(Layout.find_route(lower, upper) == [lower, upper]
			and Layout.find_route(upper, lower) == [upper, lower], "bidirectional stair route")
	_check(Layout.route_to_exit(upper, &"front").back() == THRESHOLD
			and Layout.find_route(Vector3i(0, 1, -1), THRESHOLD, [lower]).is_empty(),
			"upstairs reaches the original exit unless the stair landing is blocked")
	_check(Layout.room_at(Vector3i(1, 0, -2)) == &"study"
			and Layout.room_at(Vector3i(1, 1, -2)) == &"reading_room"
			and not Layout.is_walkable(Vector3i(1, 0, -2))
			and Layout.is_walkable(Vector3i(1, 1, -2))
			and Layout.is_walkable(Vector3i(0, 0, -2))
			and not Layout.is_walkable(Vector3i(0, 1, -2)),
			"stacked rooms and furniture have independent occupancy")
	_check(not Layout.can_step(upper, upper - Vector3i.UP)
			and not Layout.can_step(lower, upper + Vector3i.LEFT)
			and Layout.rooms_are_adjacent(&"bedroom", &"reading_room")
			and not Layout.rooms_are_adjacent(&"study", &"reading_room"),
			"vertical adjacency and movement require an authored stair")


func _test_furniture() -> void:
	var occupied := {}
	for id: StringName in Layout.OBSTACLES:
		var furniture: Dictionary = Layout.OBSTACLES[id]
		var floor: int = Layout.ROOMS[furniture.room].floor
		var bounds: Rect2i = furniture.bounds
		_check(bounds.has_area() and Layout.ROOMS[furniture.room].bounds.encloses(bounds),
				"furniture footprint lies inside its room: %s" % id)
		for row in range(bounds.position.y, bounds.end.y):
			for column in range(bounds.position.x, bounds.end.x):
				var cell := Vector3i(column, floor, row)
				_check(not occupied.has(cell) and not Layout.is_walkable(cell)
						and Layout.find_route(START, cell).is_empty(),
						"furniture footprint is blocked without overlap: %s at %s" % [id, cell])
				occupied[cell] = id
	for door: Array in Layout.DOORS:
		_check(Layout.can_step(door[0], door[1]) and Layout.can_step(door[1], door[0]),
				"furniture leaves the doorway clear: %s" % [door])
	for spot: Vector3i in [Vector3i(2, 0, -4), Vector3i(0, 1, -1)]:
		_check(not Layout.find_route(Vector3i(0, 0, -2), spot).is_empty(),
				"the Study book pickup still reaches the reading spot: %s" % spot)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
