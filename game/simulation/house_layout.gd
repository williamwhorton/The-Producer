extends RefCounted
## Rowan House. Cells are (column, floor, row), not world positions.

const ID := "preview_house"
const GROUND := 0
const UPPER := 1
const ROOMS := {
	&"parlor": {"floor": GROUND, "bounds": Rect2i(-4, -2, 4, 5)},
	&"study": {"floor": GROUND, "bounds": Rect2i(0, -2, 4, 5)},
	&"entry_hall": {"floor": GROUND, "bounds": Rect2i(-2, 3, 8, 1)},
	&"stair_hall": {"floor": GROUND, "bounds": Rect2i(4, -3, 2, 6)},
	&"rear_hall": {"floor": GROUND, "bounds": Rect2i(0, -3, 4, 1)},
	&"kitchen": {"floor": GROUND, "bounds": Rect2i(-4, -6, 4, 4)},
	&"dining": {"floor": GROUND, "bounds": Rect2i(0, -6, 4, 3)},
	&"powder_room": {"floor": GROUND, "bounds": Rect2i(4, -6, 2, 3)},
	&"primary_bedroom": {"floor": UPPER, "bounds": Rect2i(-4, -2, 4, 5)},
	&"bedroom": {"floor": UPPER, "bounds": Rect2i(0, -2, 5, 5)},
	&"en_suite": {"floor": UPPER, "bounds": Rect2i(-4, -4, 2, 2)},
	&"landing": {"floor": UPPER, "bounds": Rect2i(-2, -4, 8, 2)},
	&"reading_room": {"floor": UPPER, "bounds": Rect2i(-4, -6, 4, 2)},
	&"bathroom": {"floor": UPPER, "bounds": Rect2i(0, -6, 6, 2)},
}
const TIMBER_FLOOR_ROOMS := [&"parlor", &"study"]
const DOORS := [
	[Vector3i(-1, GROUND, 0), Vector3i(0, GROUND, 0)],
	[Vector3i(-2, GROUND, 2), Vector3i(-2, GROUND, 3)],
	[Vector3i(4, GROUND, 3), Vector3i(4, GROUND, 2)],
	[Vector3i(3, GROUND, 1), Vector3i(4, GROUND, 1)],
	[Vector3i(4, GROUND, -3), Vector3i(3, GROUND, -3)],
	[Vector3i(4, GROUND, -3), Vector3i(4, GROUND, -4)],
	[Vector3i(0, GROUND, -3), Vector3i(-1, GROUND, -3)],
	[Vector3i(1, GROUND, -3), Vector3i(1, GROUND, -4)],
	[Vector3i(-1, GROUND, -4), Vector3i(0, GROUND, -4)],
	[Vector3i(-2, UPPER, -3), Vector3i(-2, UPPER, -2)],
	[Vector3i(2, UPPER, -3), Vector3i(2, UPPER, -2)],
	[Vector3i(-3, UPPER, -2), Vector3i(-3, UPPER, -3)],
	[Vector3i(-2, UPPER, -4), Vector3i(-2, UPPER, -5)],
	[Vector3i(2, UPPER, -4), Vector3i(2, UPPER, -5)],
]
# Each flight runs from its lower landing to its upper landing. The horizontal
# run is two cells; no other projected overlap permits a floor change.
const STAIRS := [
	[Vector3i(5, GROUND, -1), Vector3i(5, UPPER, -3)],
]
# An exit runs from an interior threshold to the adjacent exterior. Routing stops inside.
const EXITS := {
	&"front": [Vector3i(3, GROUND, 3), Vector3i(3, GROUND, 4)],
}
const OBSTACLES := {
	&"sofa": {"room": &"parlor", "bounds": Rect2i(-4, -2, 3, 1)},
	&"table": {"room": &"parlor", "bounds": Rect2i(-4, -1, 3, 1)},
	&"bookshelf": {"room": &"study", "bounds": Rect2i(1, -2, 3, 1)},
	&"desk": {"room": &"study", "bounds": Rect2i(1, -1, 3, 1)},
	&"kitchen_counter": {"room": &"kitchen", "bounds": Rect2i(-4, -6, 4, 1)},
	&"dining_table": {"room": &"dining", "bounds": Rect2i(2, -6, 2, 2)},
	&"powder_toilet": {"room": &"powder_room", "bounds": Rect2i(5, -6, 1, 1)},
	&"powder_sink": {"room": &"powder_room", "bounds": Rect2i(4, -6, 1, 1)},
	&"primary_bed": {"room": &"primary_bedroom", "bounds": Rect2i(-4, 0, 2, 2)},
	&"primary_wardrobe": {"room": &"primary_bedroom", "bounds": Rect2i(-1, -2, 1, 1)},
	&"bed": {"room": &"bedroom", "bounds": Rect2i(4, 0, 1, 2)},
	&"wardrobe": {"room": &"bedroom", "bounds": Rect2i(0, -2, 1, 1)},
	&"bathtub": {"room": &"bathroom", "bounds": Rect2i(5, -6, 1, 2)},
	&"toilet": {"room": &"bathroom", "bounds": Rect2i(4, -6, 1, 1)},
	&"sink": {"room": &"bathroom", "bounds": Rect2i(3, -6, 1, 1)},
	&"en_suite_shower": {"room": &"en_suite", "bounds": Rect2i(-4, -4, 1, 1)},
	&"en_suite_vanity": {"room": &"en_suite", "bounds": Rect2i(-3, -4, 1, 1)},
	&"reading_chair": {"room": &"reading_room", "bounds": Rect2i(-3, -6, 1, 1)},
	&"reading_bookcase": {"room": &"reading_room", "bounds": Rect2i(-4, -6, 1, 1)},
}
const BOOKSHELF_ACCESS := Vector3i(0, GROUND, -2)
const READING_CHAIR_ACCESS := Vector3i(-3, UPPER, -5)
const BEDSIDE_SPOTS := [Vector3i(-2, UPPER, 0), Vector3i(3, UPPER, 0)]
const PORTABLE_SURFACES := [&"table", &"desk"]
const _DIRECTIONS := [Vector3i.RIGHT, Vector3i.BACK, Vector3i.LEFT, Vector3i.FORWARD]


static func room_at(cell: Vector3i) -> StringName:
	for room: StringName in ROOMS:
		var room_data: Dictionary = ROOMS[room]
		if room_data.floor == cell.y and room_data.bounds.has_point(Vector2i(cell.x, cell.z)):
			return room
	return &""


static func is_walkable(cell: Vector3i) -> bool:
	var room := room_at(cell)
	if room == &"" or _has_furniture(cell, room):
		return false
	for flight: Array in STAIRS:
		var run_cell: Vector3i = flight[0] + (flight[1] - flight[0] - Vector3i.UP) / 2
		if cell == run_cell:
			return false
	return true


static func _has_furniture(cell: Vector3i, room: StringName) -> bool:
	for obstacle: Dictionary in OBSTACLES.values():
		if obstacle.room == room and obstacle.bounds.has_point(Vector2i(cell.x, cell.z)):
			return true
	return false


static func furniture_center_cell(id: StringName) -> Vector3i:
	var obstacle: Dictionary = OBSTACLES[id]
	var bounds: Rect2i = obstacle.bounds
	var center := bounds.get_center()
	return Vector3i(center.x, ROOMS[obstacle.room].floor, center.y)


static func supports_portable(cell: Vector3i, on_furniture: bool) -> bool:
	if on_furniture:
		for id: StringName in PORTABLE_SURFACES:
			if cell == furniture_center_cell(id):
				return true
		return false
	if not is_walkable(cell):
		return false
	for flight: Array in STAIRS:
		var lower: Vector3i = flight[0]
		var upper: Vector3i = flight[1]
		if cell in [lower, upper]:
			return false
	return true


static func can_step(from: Vector3i, to: Vector3i) -> bool:
	if not is_walkable(from) or not is_walkable(to):
		return false
	if from.y != to.y:
		return [from, to] in STAIRS or [to, from] in STAIRS
	return to - from in _DIRECTIONS and (room_at(from) == room_at(to) or _is_door(from, to))


static func validate_stairs(stairs: Array = STAIRS) -> String:
	var landings: Array[Vector3i] = []
	for flight: Variant in stairs:
		if not flight is Array or flight.size() != 2 \
				or not flight[0] is Vector3i or not flight[1] is Vector3i:
			return "stairs: expected two landing cells per flight"
		var lower: Vector3i = flight[0]
		var upper: Vector3i = flight[1]
		var run := upper - lower - Vector3i.UP
		if upper.y != lower.y + 1 or run not in [
			Vector3i.RIGHT * 2, Vector3i.LEFT * 2, Vector3i.BACK * 2, Vector3i.FORWARD * 2,
		] or not is_walkable(lower) or not is_walkable(upper):
			return "stairs: invalid flight %s" % str(flight)
		var direction := run / 2
		if room_at(lower + direction) != room_at(lower) \
				or _has_furniture(lower + direction, room_at(lower)) \
				or room_at(upper - direction) != &"":
			return "stairs: blocked flight or upper opening %s" % str(flight)
		if lower in landings or upper in landings:
			return "stairs: repeated landing %s" % str(flight)
		landings.append_array([lower, upper])
	return ""


static func rooms_are_adjacent(first: StringName, second: StringName) -> bool:
	if first == second or first == &"" or second == &"":
		return false
	for connection: Array in DOORS + STAIRS:
		var rooms := [room_at(connection[0]), room_at(connection[1])]
		if first in rooms and second in rooms:
			return true
	return false


static func find_route(
	start: Vector3i, goal: Vector3i, blocked_cells: Array[Vector3i] = []
) -> Array[Vector3i]:
	if not is_walkable(start) or not is_walkable(goal):
		return []
	if start in blocked_cells or goal in blocked_cells:
		return []

	# A route step is one cardinal move, door crossing or stair flight.
	var frontier: Array[Vector3i] = [start]
	var came_from: Dictionary[Vector3i, Vector3i] = {start: start}
	var index := 0
	while index < frontier.size():
		var current := frontier[index]
		if current == goal:
			var route: Array[Vector3i] = [goal]
			while current != start:
				current = came_from[current]
				route.append(current)
			route.reverse()
			return route
		for next: Vector3i in _neighbors(current):
			if not came_from.has(next) and next not in blocked_cells and can_step(current, next):
				came_from[next] = current
				frontier.append(next)
		index += 1
	return []


static func _neighbors(cell: Vector3i) -> Array[Vector3i]:
	var neighbors: Array[Vector3i] = []
	for direction: Vector3i in _DIRECTIONS:
		neighbors.append(cell + direction)
	for flight: Array in STAIRS:
		var landing := flight.find(cell)
		if landing != -1:
			neighbors.append(flight[1 - landing])
	return neighbors


static func route_to_exit(
	start: Vector3i, exit_id: StringName, blocked_cells: Array[Vector3i] = []
) -> Array[Vector3i]:
	if not EXITS.has(exit_id):
		return []
	return find_route(start, EXITS[exit_id][0], blocked_cells)


static func wall_edges() -> Array[Array]:
	var edges: Array[Array] = []
	var openings := DOORS + EXITS.values()
	for flight: Array in STAIRS:
		var upper: Vector3i = flight[1]
		var lower: Vector3i = flight[0]
		var direction := (upper - lower - Vector3i.UP) / 2
		openings.append([upper, upper - direction])
	for room: StringName in ROOMS:
		var bounds: Rect2i = ROOMS[room].bounds
		for row in range(bounds.position.y, bounds.end.y):
			for column in range(bounds.position.x, bounds.end.x):
				var cell := Vector3i(column, ROOMS[room].floor, row)
				for direction: Vector3i in _DIRECTIONS:
					var neighbor := cell + direction
					var other_room := room_at(neighbor)
					if other_room == room:
						continue
					# Each interior partition is shared by two rooms; emit it once.
					if other_room != &"" and (direction.x < 0 or direction.z < 0):
						continue
					if [cell, neighbor] not in openings and [neighbor, cell] not in openings:
						edges.append([cell, neighbor])
	return edges


static func _is_door(from: Vector3i, to: Vector3i) -> bool:
	return [from, to] in DOORS or [to, from] in DOORS
