extends Node

const HousePreview = preload("res://observation/house_preview.gd")
const ScenarioLoader = preload("res://simulation/scenario_loader.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const ContestantRuntime = preload("res://simulation/contestant_runtime.gd")
const ObservationProjector = preload("res://observation/observation_projector.gd")
const House = preload("res://simulation/house_layout.gd")

# Provisional preview timing, independent of the simulation rules.
const TICK_USEC := 500_000
const FAST_RATE := 2
const VERY_FAST_RATE := 4
const PREVIEW_SEED := 21
# Prototype preparations installed before the live preview starts.
const PREPARATIONS := {
	"thermostat_rooms": [&"parlor"],
	"telephone": {"cell": Vector3i(-2, 0, 1), "disconnected": true, "ringer_prepared": true},
	# On a walkable approach to the Study doorway; some ordinary routes bypass it.
	"creaky_cells": [Vector3i(-2, 0, 0)],
	"bulb_cells": [Vector3i(-3, 0, 1)],
}
const SETPOINTS := {
	&"hot": ContestantRuntime.Temperature.HOT,
	&"cold": ContestantRuntime.Temperature.COLD,
	&"comfortable": ContestantRuntime.Temperature.COMFORTABLE,
}

var _clock: Scheduler
var _runtime: ContestantRuntime
var _selected_room: StringName = &""
var _shown_bulb_status := ContestantRuntime.Bulb.UNPREPARED
var _pending_orders: Dictionary[int, String] = {}
var _paused := false


func _ready() -> void:
	var result := ScenarioLoader.load_file(ScenarioLoader.DEFAULT_PATH)
	if not result.error.is_empty():
		push_error("Cannot launch house preview: " + result.error)
		set_process(false)
		get_tree().quit(1)
		return

	var parameters: Dictionary = result.scenario.parameters
	var projector := ObservationProjector.new(result.scenario.surveillance.camera_rooms, House.ROOMS.keys())
	_clock = Scheduler.new(PREVIEW_SEED, TICK_USEC, FAST_RATE, VERY_FAST_RATE)
	var motives := {&"test_b": ContestantRuntime.Motive.UNDERSTAND_CUE}
	_runtime = ContestantRuntime.new(result.scenario.cast, _clock, motives, {}, {},
			parameters.required_exit_id, PREPARATIONS, projector)

	var show_navigation := "--show-navigation" in OS.get_cmdline_user_args()
	$Dollhouse.show_plan(HousePreview.floor_plan(
			show_navigation, parameters.navigation_example_start, parameters.required_exit_id))
	$Dollhouse.room_selected.connect(_show_room)
	$HouseHUD.pause_changed.connect(_set_paused)
	$HouseHUD.speed_changed.connect(_set_speed)
	$HouseHUD.action_confirmed.connect(_confirm_action)
	$HouseHUD.order_cancelled.connect(_cancel_order)
	_show_room(&"")
	_show_camera_snapshot()


func _process(delta: float) -> void:
	var previous_tick := _clock.current_tick()
	_clock.advance(roundi(delta * 1_000_000.0))
	if _clock.current_tick() != previous_tick:
		_show_camera_snapshot()
		if not _pending_orders.is_empty():
			# The scheduler has attempted every confirmed order on the first tick.
			_pending_orders.clear()
			$HouseHUD.show_pending(_pending_orders)
			_show_target()
		elif _runtime.bulb_status(_selected_room) != _shown_bulb_status:
			_show_target()
	var live_delta := 0.0 if _paused else delta
	$Dollhouse.update_sound_cues(live_delta, _runtime.take_audible_events())
	$Dollhouse.update_bulb_flash(live_delta, _runtime.take_bulb_flashes())


func _set_paused(paused: bool) -> void:
	_paused = paused
	_clock.set_paused(paused)


func _set_speed(index: int) -> void:
	_clock.set_speed(Scheduler.Speed.values()[index])


func _show_camera_snapshot() -> void:
	$Dollhouse.show_contestants(_runtime.camera_snapshot().contestants)
	$Dollhouse.show_room_lighting(_runtime.dimmed_room_observations())


func _show_room(room_id: StringName) -> void:
	_selected_room = room_id
	_show_target()


func _show_target() -> void:
	var room_name := HousePreview.room_name(_selected_room)
	_shown_bulb_status = _runtime.bulb_status(_selected_room)
	var actions: Dictionary[StringName, String] = {}
	var devices := "Select an exposed floor."
	if not room_name.is_empty():
		var setting := _runtime.thermostat_setting(_selected_room)
		var thermostat := "Thermostat: not prepared"
		if setting != -1:
			for action: StringName in SETPOINTS:
				var name := String(action).capitalize()
				actions[action] = "Set " + name.to_lower()
				if SETPOINTS[action] == setting:
					thermostat = "Thermostat: " + name
		var phone := "No prepared phone here"
		if _selected_room == _runtime.telephone_room():
			phone = "Disconnected phone: ready"
			actions[&"ring"] = "Ring disconnected phone"
		devices = thermostat + "\n" + phone
		match _shown_bulb_status:
			ContestantRuntime.Bulb.READY:
				devices += "\nPrepared bulb: ready"
				actions[&"pop_bulb"] = "Pop prepared bulb"
			ContestantRuntime.Bulb.SPENT:
				devices += "\nBulb: spent"
			ContestantRuntime.Bulb.REPLACED:
				devices += "\nBulb: replaced"
	$HouseHUD.show_target(room_name, devices, actions)


func _confirm_action(action: StringName) -> void:
	var room_name := HousePreview.room_name(_selected_room)
	if room_name.is_empty():
		return
	var ticket: int
	var description: String
	if action == &"ring" and _selected_room == _runtime.telephone_room():
		ticket = _runtime.queue_telephone_ring()
		description = "Ring phone"
	elif action == &"pop_bulb" and _runtime.bulb_status(_selected_room) == ContestantRuntime.Bulb.READY:
		ticket = _runtime.queue_bulb_pop(_selected_room)
		description = "Pop bulb"
	elif SETPOINTS.has(action) and _runtime.thermostat_setting(_selected_room) != -1:
		ticket = _runtime.queue_temperature(_selected_room, SETPOINTS[action])
		description = "Set " + String(action)
	else:
		return
	_pending_orders[ticket] = room_name + ": " + description
	$HouseHUD.show_pending(_pending_orders)


func _cancel_order(ticket: int) -> void:
	if _pending_orders.has(ticket) and _clock.cancel_live_trigger(ticket):
		_pending_orders.erase(ticket)
		$HouseHUD.show_pending(_pending_orders)
