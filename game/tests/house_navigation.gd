extends SceneTree

const Layout = preload("res://simulation/house_layout.gd")
const PARLOR_DOOR := Vector3i(-1, 0, 0)
const STUDY_DOOR := Vector3i(0, 0, 0)
const START := Vector3i(-3, 0, 2)
const THRESHOLD := Vector3i(3, 0, 3)
const EXTERIOR := Vector3i(3, 0, 4)
const LOWER := Vector3i(5, 0, 3)
const UPPER := Vector3i(5, 1, -2)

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
			var room_id := &"parlor" if column < 0 else (&"study" if row < 2 else &"entry_hall")
			_check(Layout.room_at(cell) == room_id, "expected room at %s" % cell)
			var walkable: bool = rows[row + 2][column + 4] == "."
			_check(Layout.is_walkable(cell) == walkable, "expected occupancy at %s" % cell)
		var west := Vector3i(-1, 0, row)
		var east := Vector3i(0, 0, row)
		_check(Layout.can_step(west, east) == (row in [0, 2]), "east partition at row %d" % row)
		_check(Layout.can_step(east, west) == (row in [0, 2]), "west partition at row %d" % row)
	_check(not Layout.can_step(START, START + Vector3i(1, 0, -1)), "no diagonal shortcuts")
	_check(not Layout.can_step(START, START + Vector3i(2, 0, 0)), "no skipped cells")
	_check(not Layout.can_step(THRESHOLD, EXTERIOR), "exit is not outdoor traversal")
	_check(not Layout.can_step(START, START + Vector3i.UP), "no approved floor connection")
	var back: Array = Layout.BACK_DOOR
	_check(Layout.room_at(back[0]) == &"kitchen" and Layout.is_walkable(back[0])
			and Layout.room_at(back[1]) == &"" and not Layout.can_step(back[0], back[1])
			and back not in Layout.wall_edges() and not Layout.EXITS.has(&"back"),
			"the kitchen rear door is an architectural opening without outdoor traversal")


func _test_routes() -> void:
	var route := Layout.route_to_exit(START, &"front")
	_check(route.size() == 8, "shortest exit route uses the entry hall")
	_check(not route.is_empty() and route.front() == START and route.back() == THRESHOLD,
			"route stops inside the exit")
	_check(_rooms_on_route(route) == [&"parlor", &"entry_hall"],
			"the front exit is off common circulation")
	for index in range(1, route.size()):
		_check(Layout.can_step(route[index - 1], route[index]), "exit route uses valid steps")

	var reversed := Layout.find_route(THRESHOLD, START)
	_check(reversed.size() == route.size() and reversed.front() == THRESHOLD and reversed.back() == START
			and _rooms_on_route(reversed) == [&"entry_hall", &"parlor"],
			"the doorway can be crossed in reverse on an equally short path")
	var detour_exit := Layout.route_to_exit(START, &"front", [Vector3i(-1, 0, 2)])
	_check(PARLOR_DOOR in detour_exit and STUDY_DOOR in detour_exit,
			"the Study doorway is a usable detour when the direct path is blocked")
	_check(Layout.route_to_exit(START, &"front",
			[Vector3i(-1, 0, 2), PARLOR_DOOR, Vector3i(-1, 0, -2)]).is_empty(),
			"blocking the Parlor openings isolates the room")
	_check(Layout.route_to_exit(START, &"front", [THRESHOLD]).is_empty(), "blocked exit threshold")
	_check(Layout.route_to_exit(START, &"missing").is_empty(), "unknown exit")
	_check(Layout.find_route(START, EXTERIOR).is_empty(), "out-of-bounds goal")
	_check(Layout.find_route(START, Vector3i(5, 1, -1)).is_empty(), "stairwell void is not a goal")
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
	var bathroom := Vector3i(4, 1, -6)
	var en_suite := Vector3i(0, 1, -6)
	var kitchen := Vector3i(0, 0, -4)
	var dining := Vector3i(-1, 0, -4)
	var hall := Vector3i(4, 0, -5)
	var powder := Vector3i(4, 0, -6)
	var bedroom_rooms := [&"primary_bedroom", &"bedroom"]
	for index in bedroom_rooms.size():
		var bedroom: Vector3i = Layout.BEDSIDE_SPOTS[index]
		var room_id: StringName = bedroom_rooms[index]
		_check(_rooms_on_route(Layout.find_route(bedroom, bathroom))
				== [room_id, &"landing", &"bathroom"], "each bedroom has independent access to the bath")
		_check(_rooms_on_route(Layout.find_route(bedroom, UPPER))
				== [room_id, &"landing"], "each bedroom can reach the common stair")
		_check(_rooms_on_route(Layout.route_to_exit(bedroom, &"front"))
				== [room_id, &"landing", &"stair_hall", &"entry_hall"],
				"each bedroom reaches the exit without crossing another private room")
	_check(_rooms_on_route(Layout.find_route(Layout.BEDSIDE_SPOTS[0], en_suite))
			== [&"primary_bedroom", &"en_suite"], "en-suite access is private")
	_check(Layout.find_route(Layout.BEDSIDE_SPOTS[1], en_suite, [Vector3i(-1, 1, -3)]).is_empty(),
			"en-suite cannot be reached from the landing without the primary bedroom")
	_check(Layout.find_route(kitchen, dining) == [kitchen, dining],
			"kitchen and dining have a direct serving door")
	_check(_rooms_on_route(Layout.find_route(THRESHOLD, kitchen))
			== [&"entry_hall", &"stair_hall", &"rear_hall", &"kitchen"],
			"kitchen is reachable from circulation without passing the dining furniture")
	_check(Layout.find_route(hall, powder) == [hall, powder],
			"powder room opens directly onto shared circulation")
	_check(not Layout.can_step(Vector3i(3, 0, 1), Vector3i(4, 0, 1)),
			"the Study is screened from the stair")
	_check(Layout.rooms_are_adjacent(&"landing", &"bathroom")
			and Layout.rooms_are_adjacent(&"primary_bedroom", &"en_suite")
			and not Layout.rooms_are_adjacent(&"bedroom", &"bathroom")
			and not Layout.rooms_are_adjacent(&"parlor", &"kitchen"),
			"audio adjacency uses actual doors, not wall contact or transitive reach")
	for room_id: StringName in Layout.ROOMS:
		var room: Dictionary = Layout.ROOMS[room_id]
		var bounds: Rect2i = room.bounds
		for row in range(bounds.position.y, bounds.end.y):
			for column in range(bounds.position.x, bounds.end.x):
				var cell := Vector3i(column, room.floor, row)
				_check(Layout.room_at(cell) == room_id, "room bounds do not overlap at %s" % cell)
				if Layout.is_walkable(cell):
					_check(not Layout.route_to_exit(cell, &"front").is_empty(),
							"every walkable cell can reach the front exit: %s" % cell)


func _rooms_on_route(route: Array[Vector3i]) -> Array[StringName]:
	var rooms: Array[StringName] = []
	for index in route.size():
		var room_id := Layout.room_at(route[index])
		if rooms.is_empty() or rooms.back() != room_id:
			rooms.append(room_id)
		if index > 0:
			_check(Layout.can_step(route[index - 1], route[index]), "route uses legal steps")
	return rooms


func _test_stairs() -> void:
	_check(Layout.validate_stairs().is_empty(), "authored stair flight is valid")
	for invalid in [
		[[LOWER]], [[LOWER, LOWER]], [[LOWER, UPPER + Vector3i.UP]], [[LOWER, UPPER], [LOWER, UPPER]],
		[[Vector3i(1, 0, 0), Vector3i(3, 1, 0)]],
	]:
		_check(not Layout.validate_stairs(invalid).is_empty(), "reject invalid stair data: %s" % [invalid])
	_check(Layout.find_route(LOWER, UPPER) == [LOWER, UPPER]
			and Layout.find_route(UPPER, LOWER) == [UPPER, LOWER], "bidirectional stair route")
	_check(Layout.find_route(Layout.seat_approach(&"reading_chair"), THRESHOLD, [LOWER]).is_empty(),
			"blocking the only lower landing cuts off the upper floor")
	_check(Layout.room_at(Vector3i(1, 0, -2)) == &"study"
			and Layout.room_at(Vector3i(1, 1, -2)) == &"landing"
			and not Layout.is_walkable(Vector3i(1, 0, -2))
			and Layout.is_walkable(Vector3i(1, 1, -2)),
			"stacked rooms and furniture have independent occupancy")
	_check(not Layout.can_step(UPPER, UPPER - Vector3i.UP)
			and not Layout.can_step(LOWER, UPPER + Vector3i.LEFT)
			and not Layout.is_walkable(Vector3i(5, 0, -1))
			and Layout.room_at(Vector3i(5, 1, -1)) == &""
			and Layout.rooms_are_adjacent(&"stair_hall", &"landing")
			and not Layout.rooms_are_adjacent(&"study", &"bedroom"),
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
	for row in range(-6, -2):
		_check(Layout.is_walkable(Vector3i(-1, 0, row)), "dining serving lane at row %d" % row)
	_check(Layout.find_route(Vector3i(3, 0, -4), Layout.BACK_DOOR[0],
			[Vector3i(1, 0, -5)]).size() == 4,
			"the kitchen keeps a clear rear approach while the fridge is in use")
	for column in range(3):
		_check(Layout.is_walkable(Vector3i(column, 0, -6))
				and Layout.is_walkable(Vector3i(column + 1, 0, -4)),
				"the counter approach and separate serving lane remain clear")
		_check(Layout.is_walkable(Vector3i(column, 1, -6)),
				"the Master Bathroom has a separate approach to each fixture")
	_check(Layout.can_step(Vector3i(4, 1, -6), Vector3i(3, 1, -6))
			and not Layout.is_walkable(Vector3i(5, 1, -6)),
			"the Shared Bathroom keeps its sink and toilet approach beside the tub")
	for row in [-6, -5, -1, 0]:
		_check(Layout.is_walkable(Vector3i(-5, 1, row)) and Layout.is_walkable(Vector3i(-2, 1, row)),
				"each bed has open side approaches beyond its nightstand at row %d" % row)
	_check(Layout.can_step(Vector3i(0, 1, 2), Vector3i(1, 1, 2)),
			"the office desk leaves an open chair approach")
	_check(_rooms_on_route(Layout.find_route(Layout.BOOKSHELF_ACCESS, Layout.seat_approach(&"reading_chair")))
			== [&"study", &"entry_hall", &"stair_hall", &"landing", &"reading_room"],
			"the Study book pickup reaches the Reading Room via common circulation")


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
