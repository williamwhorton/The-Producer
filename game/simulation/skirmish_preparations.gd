extends RefCounted
## The prototype house's eligible sites. Each site accepts one preparation.

const House = preload("res://simulation/house_layout.gd")

const SITES := {
	&"floorboards": {&"parlor": Vector3i(-2, 0, 0), &"study": Vector3i(1, 0, 0)},
	&"thermostat": {&"parlor": Vector3i(-4, 0, 1), &"study": Vector3i(3, 0, 0)},
	&"phone": {&"parlor": Vector3i(-2, 0, 1)},
	&"bulb": {&"parlor": Vector3i(-3, 0, 1), &"study": Vector3i(3, 0, 1)},
}

const NAMES := {
	&"floorboards": "Creaky floorboards",
	&"thermostat": "Remote thermostat",
	&"phone": "Disconnected phone ringer",
	&"bulb": "Popping bulb",
}

var _installed: Dictionary[StringName, Array] = {}


func is_prepared(effect: StringName, room: StringName) -> bool:
	return room in _installed.get(effect, [])


func set_prepared(effect: StringName, room: StringName, enabled: bool) -> bool:
	var cell: Variant = SITES.get(effect, {}).get(room)
	if cell == null or not House.is_walkable(cell) or House.room_at(cell) != room:
		return false
	var rooms: Array = _installed.get_or_add(effect, [])
	if enabled and room not in rooms:
		rooms.append(room)
	elif not enabled:
		rooms.erase(room)
	return true


func runtime_setup() -> Dictionary:
	var setup := {"thermostat_rooms": [], "creaky_cells": [], "bulb_cells": []}
	for room: StringName in _installed.get(&"thermostat", []):
		setup.thermostat_rooms.append(room)
	for room: StringName in _installed.get(&"floorboards", []):
		setup.creaky_cells.append(SITES.floorboards[room])
	for room: StringName in _installed.get(&"bulb", []):
		setup.bulb_cells.append(SITES.bulb[room])
	for room: StringName in _installed.get(&"phone", []):
		setup.telephone = {"cell": SITES.phone[room], "disconnected": true, "ringer_prepared": true}
	return setup
