extends RefCounted
## Each authored physical site accepts one preparation of its matching type.

const House = preload("res://simulation/house_layout.gd")
const Ledger = preload("res://simulation/intervention_ledger.gd")
const Catalogue = preload("res://simulation/intervention_catalogue.gd")

static var SITES := Catalogue.FIXTURE_SITES

const NAMES := {
	&"floorboards": "Creaky floorboards",
	&"thermostat": "Remote thermostat",
	&"phone": "Disconnected phone ringer",
	&"bulb": "Popping bulb",
	&"doll": "Porcelain doll",
}

var ledger: Ledger
var _installed: Dictionary[StringName, Dictionary] = {}
var _started := false


func _init(resources := {}) -> void:
	if not resources.is_empty():
		ledger = Ledger.new(resources.points, resources.kit_capacity)


func start() -> void:
	_started = true
	if ledger != null:
		ledger.start()


static func site_in_room(effect: StringName, room: StringName) -> Variant:
	for cell: Vector3i in SITES.get(effect, []):
		if House.room_at(cell) == room:
			return cell
	return null


# Room-based loadouts are retained for the authored QA fixtures.
func is_prepared(effect: StringName, room: StringName) -> bool:
	for cell: Vector3i in _installed.get(effect, {}):
		if House.room_at(cell) == room:
			return true
	return false


func set_prepared(effect: StringName, room: StringName, enabled: bool) -> bool:
	var cell: Variant = site_in_room(effect, room)
	return cell != null and set_prepared_at(effect, cell, enabled)


func is_prepared_at(effect: StringName, cell: Vector3i) -> bool:
	return _installed.get(effect, {}).has(cell)


func installed_unit(effect: StringName, room: StringName) -> int:
	for cell: Vector3i in _installed.get(effect, {}):
		if House.room_at(cell) == room:
			return _installed[effect][cell]
	return 0


func set_reset_bulb_unit(cell: Vector3i, unit: int) -> void:
	_installed[&"bulb"][cell] = unit


func can_edit_site(effect: StringName, cell: Vector3i) -> bool:
	return not _started and cell in SITES.get(effect, []) and (ledger == null \
			or is_prepared_at(effect, cell) or ledger.can_acquire_installed(effect, cell))


func set_prepared_at(effect: StringName, cell: Vector3i, enabled: bool) -> bool:
	if _started or cell not in SITES.get(effect, []):
		return false
	var sites: Dictionary = _installed.get_or_add(effect, {})
	if enabled and cell not in sites:
		var id := 0
		if ledger != null:
			id = ledger.acquire_installed(effect, cell)
			if id == 0:
				return false
		sites[cell] = id
	elif not enabled and cell in sites:
		if ledger != null and not ledger.undo_initial(sites[cell]):
			return false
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
