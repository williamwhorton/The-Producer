extends RefCounted
## Original all-Parlor loadout for deterministic pre-#149 regressions.

const Main = preload("res://main.gd")
const House = preload("res://simulation/house_layout.gd")
const SEED := 21
const PREPARATIONS := {
	"thermostat_rooms": [&"parlor"],
	"telephone": {"cell": House.PHONE_CELL, "disconnected": true, "ringer_prepared": true},
	"creaky_cells": [Vector3i(-2, 0, 0)],
	"bulb_cells": [Vector3i(-3, 0, 1)],
}


static func start(main: Main, seed_value := SEED) -> void:
	main._scenario_seed = seed_value
	for effect: StringName in [&"floorboards", &"thermostat", &"phone", &"bulb"]:
		main._preparations.set_prepared(effect, &"parlor", true)
	if main._preparations.runtime_setup() != PREPARATIONS:
		push_error("The regression loadout no longer matches the original Parlor fixture")
	main._start_skirmish()
