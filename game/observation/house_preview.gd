extends RefCounted

const HouseLayout = preload("res://simulation/house_layout.gd")

# Static room names from the production's known floor plan, not simulation data.
const ROOM_NAMES := {
	&"parlor": "Parlor",
	&"study": "Study",
	&"entry_hall": "Entry Hall",
	&"stair_hall": "Stair Hall",
	&"rear_hall": "Rear Hall",
	&"kitchen": "Kitchen",
	&"dining": "Dining Room",
	&"powder_room": "Powder Room",
	&"primary_bedroom": "Primary Bedroom",
	&"bedroom": "Bedroom",
	&"en_suite": "En-suite Bathroom",
	&"landing": "Landing",
	&"bathroom": "Shared Bathroom",
	&"reading_room": "Reading Room",
}


static func room_name(room_id: StringName) -> String:
	return ROOM_NAMES.get(room_id, "")


static func floor_plan(show_navigation: bool, start: Vector3i, exit_id: StringName) -> Dictionary:
	# Known architecture and a static example, never cast data or an actor's plan.
	var example: Array[Vector3i] = []
	if show_navigation:
		example = HouseLayout.route_to_exit(start, exit_id)
	return {
		"rooms": HouseLayout.ROOMS.duplicate(true),
		"walls": HouseLayout.wall_edges(),
		"exits": HouseLayout.EXITS.values().duplicate(true),
		"stairs": HouseLayout.STAIRS.duplicate(true),
		"obstacles": HouseLayout.OBSTACLES.duplicate(true),
		"example_route": example,
	}
