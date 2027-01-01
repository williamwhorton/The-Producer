extends RefCounted
## The supported Rowan House equipment, with provisional resource costs.

const House = preload("res://simulation/house_layout.gd")

static var FIXTURE_SITES := {
	&"floorboards": House.PREPARABLE_BOARDS,
	&"thermostat": House.THERMOSTAT_WALLS.keys(),
	&"phone": [House.PHONE_CELL],
	&"bulb": House.CEILING_BULBS + House.LAMP_BULBS.keys(),
}

enum Lifecycle { PASSIVE, CONSUMABLE, REPEATABLE, ADJUSTABLE, REUSABLE }
enum Operation { PLACE, RELOCATE, RECOVER, RESET }

# Capability IDs match the existing preparation/equipment IDs.
const DEFINITIONS := {
	&"floorboards": {"points": 3, "bulk": 2, "initial": true,
		"lifecycle": Lifecycle.PASSIVE, "nightly": {}},
	&"bulb": {"points": 2, "bulk": 1, "initial": true,
		"lifecycle": Lifecycle.CONSUMABLE, "nightly": {Operation.RESET: 3}},
	&"phone": {"points": 3, "bulk": 2, "initial": true,
		"lifecycle": Lifecycle.REPEATABLE, "nightly": {}},
	&"thermostat": {"points": 4, "bulk": 2, "initial": true,
		"lifecycle": Lifecycle.ADJUSTABLE, "nightly": {}},
	&"doll": {"points": 2, "bulk": 2, "initial": true,
		"lifecycle": Lifecycle.REUSABLE,
		"nightly": {Operation.PLACE: 1, Operation.RELOCATE: 2, Operation.RECOVER: 1}},
}


static func supports_target(capability: StringName, cell: Vector3i, on_furniture: bool) -> bool:
	if capability == &"doll":
		return House.supports_portable(cell, on_furniture)
	return not on_furniture and cell in FIXTURE_SITES.get(capability, [])


static func installation_slot(capability: StringName, cell: Vector3i, on_furniture: bool) -> Array:
	# The current runtime addresses bulbs by room, with one bulb record per room.
	# A prepared board, floor prop, and overhead bulb may share a grid cell.
	match capability:
		&"bulb", &"thermostat":
			return [capability, House.room_at(cell)]
		&"doll":
			return [capability, cell, on_furniture]
		_:
			return [capability, cell]
