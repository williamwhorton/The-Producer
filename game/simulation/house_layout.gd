extends RefCounted
## Rowan House. Cells are (column, floor, row), not world positions.

const ID := "preview_house"
const GROUND := 0
const UPPER := 1
# One square represents about 0.85 m on each side. See rowan-house-plan.md.
const ROOMS := {
	&"parlor": {"floor": GROUND, "bounds": Rect2i(-5, -2, 5, 6)},
	&"study": {"floor": GROUND, "bounds": Rect2i(0, -3, 4, 5)},
	&"entry_hall": {"floor": GROUND, "bounds": Rect2i(0, 2, 4, 2)},
	&"stair_hall": {"floor": GROUND, "bounds": Rect2i(4, -2, 2, 6)},
	&"rear_hall": {"floor": GROUND, "bounds": Rect2i(4, -5, 2, 3)},
	&"kitchen": {"floor": GROUND, "bounds": Rect2i(0, -7, 4, 4)},
	&"dining": {"floor": GROUND, "bounds": Rect2i(-5, -7, 5, 5)},
	&"powder_room": {"floor": GROUND, "bounds": Rect2i(4, -7, 2, 2)},
	&"primary_bedroom": {"floor": UPPER, "bounds": Rect2i(-5, -7, 5, 5)},
	&"bedroom": {"floor": UPPER, "bounds": Rect2i(-5, -2, 5, 6)},
	&"en_suite": {"floor": UPPER, "bounds": Rect2i(0, -7, 3, 2)},
	&"landing": {"floor": UPPER, "bounds": Rect2i(0, -5, 6, 4)},
	&"reading_room": {"floor": UPPER, "bounds": Rect2i(0, -1, 5, 5)},
	&"bathroom": {"floor": UPPER, "bounds": Rect2i(3, -7, 3, 2)},
}
const TIMBER_FLOOR_ROOMS := [&"parlor", &"study"]
const DOORS := [
	[Vector3i(-1, GROUND, 0), Vector3i(0, GROUND, 0)],
	[Vector3i(-1, GROUND, 2), Vector3i(0, GROUND, 2)],
	[Vector3i(2, GROUND, 1), Vector3i(2, GROUND, 2)],
	[Vector3i(3, GROUND, 2), Vector3i(4, GROUND, 2)],
	[Vector3i(3, GROUND, 3), Vector3i(4, GROUND, 3)],
	[Vector3i(4, GROUND, -2), Vector3i(4, GROUND, -3)],
	[Vector3i(4, GROUND, -4), Vector3i(3, GROUND, -4)],
	[Vector3i(4, GROUND, -5), Vector3i(4, GROUND, -6)],
	[Vector3i(-1, GROUND, -2), Vector3i(-1, GROUND, -3)],
	[Vector3i(-1, GROUND, -4), Vector3i(0, GROUND, -4)],
	[Vector3i(-1, UPPER, -3), Vector3i(0, UPPER, -3)],
	[Vector3i(-1, UPPER, -2), Vector3i(0, UPPER, -2)],
	[Vector3i(-1, UPPER, -6), Vector3i(0, UPPER, -6)],
	[Vector3i(1, UPPER, -2), Vector3i(1, UPPER, -1)],
	[Vector3i(4, UPPER, -5), Vector3i(4, UPPER, -6)],
]
# A flight is one route edge, with a reserved footprint between the landings.
const STAIR_SPAN := 5
const STAIRS := [
	[Vector3i(5, GROUND, 3), Vector3i(5, UPPER, -2)],
]
const STAIR_START := 0.1
const STAIR_END := 0.9
const STAIR_TREADS := 14
const CREAK_TREAD := 7
# The midpoint tread lies over this reserved stairwell cell, never a route node.
const STAIR_CREAK_CELL := Vector3i(5, GROUND, 0)
const STAIR_CREAK_PROGRESS := STAIR_START \
		+ (STAIR_END - STAIR_START) * (CREAK_TREAD + 0.5) / STAIR_TREADS
const PREPARABLE_BOARDS := [
	Vector3i(-2, GROUND, 0), Vector3i(1, GROUND, 0), # Parlor and Study
	Vector3i(1, GROUND, 2), Vector3i(4, GROUND, 1), # Foyer and lower stair hall
	Vector3i(-2, GROUND, -3), # Dining
	Vector3i(-2, UPPER, -4), Vector3i(-2, UPPER, 1), # Bedrooms
	Vector3i(4, UPPER, -2), Vector3i(2, UPPER, 1), # Landing and Reading Room
	STAIR_CREAK_CELL,
]
const THERMOSTAT_WALLS := {
	Vector3i(-5, GROUND, 2): -1.0,
	Vector3i(3, GROUND, 0): 1.0,
	Vector3i(0, UPPER, -4): -1.0,
}
const CEILING_BULBS := [
	Vector3i(-3, GROUND, 1), Vector3i(3, GROUND, 1), # Parlor and Study
	Vector3i(-3, GROUND, -5), Vector3i(2, GROUND, -5), # Dining and Kitchen
	Vector3i(4, GROUND, 2), Vector3i(3, UPPER, -3), # Stair bay and upper landing
]
# Offsets from the furniture cells to the existing lamp shades.
const LAMP_BULBS := {
	Vector3i(-5, UPPER, -7): Vector3(0, 1.13, -0.04),
	Vector3i(-5, UPPER, -2): Vector3(0, 1.13, -0.04),
	Vector3i(1, UPPER, 3): Vector3(-0.21, 1.35, 0.20),
}
# An exit runs from an interior threshold to the adjacent exterior. Routing stops inside.
const EXITS := {
	&"front": [Vector3i(3, GROUND, 3), Vector3i(3, GROUND, 4)],
}
# Architectural threshold only; the scenario's departure still uses the front.
const BACK_DOOR := [Vector3i(3, GROUND, -7), Vector3i(3, GROUND, -8)]
const OBSTACLES := {
	&"sofa": {"room": &"parlor", "bounds": Rect2i(-4, -2, 3, 1)},
	&"table": {"room": &"parlor", "bounds": Rect2i(-4, -1, 3, 1)},
	&"bookshelf": {"room": &"study", "bounds": Rect2i(1, -2, 3, 1)},
	&"desk": {"room": &"study", "bounds": Rect2i(1, -1, 3, 1)},
	&"parlor_chair": {"room": &"parlor", "bounds": Rect2i(-5, 1, 1, 1),
		"seat_front": Vector3i.RIGHT, "seat_height": 0.52},
	&"foyer_bench": {"room": &"entry_hall", "bounds": Rect2i(0, 3, 2, 1)},
	&"kitchen_counter": {"room": &"kitchen", "bounds": Rect2i(0, -7, 3, 1)},
	&"refrigerator": {"room": &"kitchen", "bounds": Rect2i(0, -5, 1, 1)},
	&"dining_table": {"room": &"dining", "bounds": Rect2i(-4, -6, 2, 2)},
	&"sideboard": {"room": &"dining", "bounds": Rect2i(-5, -4, 1, 2)},
	&"powder_toilet": {"room": &"powder_room", "bounds": Rect2i(5, -7, 1, 1)},
	&"powder_sink": {"room": &"powder_room", "bounds": Rect2i(4, -7, 1, 1)},
	&"primary_bed": {"room": &"primary_bedroom", "bounds": Rect2i(-4, -7, 2, 3)},
	&"primary_wardrobe": {"room": &"primary_bedroom", "bounds": Rect2i(-1, -7, 1, 1)},
	&"bed": {"room": &"bedroom", "bounds": Rect2i(-4, -2, 2, 3)},
	&"wardrobe": {"room": &"bedroom", "bounds": Rect2i(-1, 3, 1, 1)},
	&"master_nightstand": {"room": &"primary_bedroom", "bounds": Rect2i(-5, -7, 1, 1)},
	&"bedroom_nightstand": {"room": &"bedroom", "bounds": Rect2i(-5, -2, 1, 1)},
	&"bathtub": {"room": &"bathroom", "bounds": Rect2i(5, -7, 1, 2)},
	&"toilet": {"room": &"bathroom", "bounds": Rect2i(4, -7, 1, 1)},
	&"sink": {"room": &"bathroom", "bounds": Rect2i(3, -7, 1, 1)},
	&"en_suite_shower": {"room": &"en_suite", "bounds": Rect2i(2, -7, 1, 1)},
	&"en_suite_vanity": {"room": &"en_suite", "bounds": Rect2i(1, -7, 1, 1)},
	&"en_suite_toilet": {"room": &"en_suite", "bounds": Rect2i(0, -7, 1, 1)},
	&"reading_chair": {"room": &"reading_room", "bounds": Rect2i(3, 3, 1, 1),
		"seat_front": Vector3i.FORWARD, "seat_height": 0.46},
	&"reading_bookcase": {"room": &"reading_room", "bounds": Rect2i(4, 3, 1, 1)},
	&"reading_desk": {"room": &"reading_room", "bounds": Rect2i(0, 3, 2, 1)},
}
const BOOKSHELF_CELL := Vector3i(1, GROUND, -2)
const BOOKSHELF_ACCESS := BOOKSHELF_CELL + Vector3i.LEFT
const PHONE_CELL := Vector3i(-3, GROUND, -1)
const PHONE_OFFSET := Vector3(0.40, 0, 0.19) # East end of the tabletop leaves its staging spot clear.
const PHONE_APPROACH := PHONE_CELL + Vector3i.BACK
const BEDROOM_WARDROBE_FRONT := Vector3i.FORWARD
const READING_BOOKCASE_FRONT := Vector3i.FORWARD
const REST_SEATS := [&"parlor_chair", &"reading_chair"]
const BEDSIDE_SPOTS := [Vector3i(-2, UPPER, -5), Vector3i(-2, UPPER, 0)]
const PORTABLE_SURFACES := [
	&"table", &"desk", &"dining_table", &"sideboard", &"kitchen_counter", &"reading_desk",
]
const _DIRECTIONS := [Vector3i.RIGHT, Vector3i.BACK, Vector3i.LEFT, Vector3i.FORWARD]


static func room_at(cell: Vector3i) -> StringName:
	for room: StringName in ROOMS:
		var room_data: Dictionary = ROOMS[room]
		if room_data.floor == cell.y and room_data.bounds.has_point(Vector2i(cell.x, cell.z)):
			return room
	return &""


static func is_light_fixture(cell: Vector3i) -> bool:
	return cell in CEILING_BULBS or LAMP_BULBS.has(cell)


static func is_walkable(cell: Vector3i) -> bool:
	var room := room_at(cell)
	if room == &"" or _has_furniture(cell, room):
		return false
	for flight: Array in STAIRS:
		var lower: Vector3i = flight[0]
		var upper: Vector3i = flight[1]
		var direction := (upper - lower - Vector3i.UP) / STAIR_SPAN
		var distance := (cell.x - lower.x) * direction.x + (cell.z - lower.z) * direction.z
		if distance > 0 and distance < STAIR_SPAN and cell == lower + direction * distance:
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


static func seat_approach(id: StringName) -> Vector3i:
	var front: Vector3i = OBSTACLES[id].seat_front
	return furniture_center_cell(id) + front


static func supports_portable(cell: Vector3i, on_furniture: bool) -> bool:
	if on_furniture:
		for id: StringName in PORTABLE_SURFACES:
			var surface: Dictionary = OBSTACLES[id]
			if room_at(cell) == surface.room and surface.bounds.has_point(Vector2i(cell.x, cell.z)):
				return true
		return false
	if not is_walkable(cell):
		return false
	for doorway: Array in DOORS + EXITS.values() + [BACK_DOOR]:
		if cell in doorway:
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
			Vector3i.RIGHT * STAIR_SPAN, Vector3i.LEFT * STAIR_SPAN,
			Vector3i.BACK * STAIR_SPAN, Vector3i.FORWARD * STAIR_SPAN,
		] or not is_walkable(lower) or not is_walkable(upper):
			return "stairs: invalid flight %s" % str(flight)
		var direction := run / STAIR_SPAN
		for distance in range(1, STAIR_SPAN):
			var tread := lower + direction * distance
			if room_at(tread) != room_at(lower) or _has_furniture(tread, room_at(lower)) \
					or room_at(tread + Vector3i.UP) != &"":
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
	var openings := DOORS + EXITS.values() + [BACK_DOOR]
	for flight: Array in STAIRS:
		var upper: Vector3i = flight[1]
		var lower: Vector3i = flight[0]
		var direction := (upper - lower - Vector3i.UP) / STAIR_SPAN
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
