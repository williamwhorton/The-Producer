extends RefCounted
## Each authored physical site accepts one preparation of its matching type.

const House = preload("res://simulation/house_layout.gd")

static var SITES := {
	&"floorboards": House.PREPARABLE_BOARDS,
	&"thermostat": House.THERMOSTAT_WALLS.keys(),
	&"phone": [House.PHONE_CELL],
	&"bulb": House.CEILING_BULBS + House.LAMP_BULBS.keys(),
}

const NAMES := {
	&"floorboards": "Creaky floorboards",
	&"thermostat": "Remote thermostat",
	&"phone": "Disconnected phone ringer",
	&"bulb": "Popping bulb",
}

var _installed: Dictionary[StringName, Array] = {}


static func site_in_room(effect: StringName, room: StringName) -> Variant:
	for cell: Vector3i in SITES.get(effect, []):
		if House.room_at(cell) == room:
			return cell
	return null


# Room-based loadouts are retained for the authored QA fixtures.
func is_prepared(effect: StringName, room: StringName) -> bool:
	return site_in_room(effect, room) in _installed.get(effect, [])


func set_prepared(effect: StringName, room: StringName, enabled: bool) -> bool:
	var cell: Variant = site_in_room(effect, room)
	return cell != null and set_prepared_at(effect, cell, enabled)


func is_prepared_at(effect: StringName, cell: Vector3i) -> bool:
	return cell in _installed.get(effect, [])


func set_prepared_at(effect: StringName, cell: Vector3i, enabled: bool) -> bool:
	if cell not in SITES.get(effect, []):
		return false
	var sites: Array = _installed.get_or_add(effect, [])
	if enabled and cell not in sites:
		sites.append(cell)
	elif not enabled:
		sites.erase(cell)
	return true


func runtime_setup() -> Dictionary:
	var setup := {"thermostat_rooms": [], "creaky_cells": [], "bulb_cells": []}
	for cell: Vector3i in SITES.thermostat:
		if is_prepared_at(&"thermostat", cell):
			setup.thermostat_rooms.append(House.room_at(cell))
	for cell: Vector3i in SITES.floorboards:
		if is_prepared_at(&"floorboards", cell):
			setup.creaky_cells.append(cell)
	for cell: Vector3i in SITES.bulb:
		if is_prepared_at(&"bulb", cell):
			setup.bulb_cells.append(cell)
	if is_prepared_at(&"phone", House.PHONE_CELL):
		setup.telephone = {"cell": House.PHONE_CELL, "disconnected": true, "ringer_prepared": true}
	return setup
