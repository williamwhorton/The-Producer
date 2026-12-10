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

@export_file("*.json") var scenario_path := ScenarioLoader.DEFAULT_PATH

var _clock: Scheduler
var _runtime: ContestantRuntime
var _dossiers: Dictionary[StringName, Dictionary]
var _selected_room: StringName = &""
var _selected_target: StringName = &"room"
var _selected_contestant: StringName
var _target_anchor := Vector3.ZERO
var _context_open := false
var _offered_actions: Dictionary[StringName, String] = {}
var _shown_bulb_status := ContestantRuntime.Bulb.UNPREPARED
var _pending_orders: Dictionary[int, String] = {}
var _paused := false


func _ready() -> void:
	var result := ScenarioLoader.load_file(scenario_path)
	if not result.error.is_empty():
		push_error("Cannot launch house preview: " + result.error)
		set_process(false)
		get_tree().quit(1)
		return

	var parameters: Dictionary = result.scenario.parameters
	_dossiers = result.scenario.dossiers
	var projector := ObservationProjector.new(result.scenario.surveillance.camera_rooms, House.ROOMS.keys())
	_clock = Scheduler.new(PREVIEW_SEED, TICK_USEC, FAST_RATE, VERY_FAST_RATE)
	var motives := {&"test_b": ContestantRuntime.Motive.UNDERSTAND_CUE}
	# Provisional directional contact from #33, independent of any intervention.
	var trusted_contacts := {&"test_a": [&"test_b"]}
	_runtime = ContestantRuntime.new(result.scenario.cast, _clock, motives, trusted_contacts, {},
			parameters.required_exit_id, PREPARATIONS, projector, parameters.additional_reading_spots)

	var show_navigation := "--show-navigation" in OS.get_cmdline_user_args()
	$Dollhouse.show_plan(HousePreview.floor_plan(
			show_navigation, parameters.navigation_example_start, parameters.required_exit_id))
	$Dollhouse.show_prepared_fixture(&"phone", _runtime.telephone_room(), PREPARATIONS.telephone.cell)
	$Dollhouse.show_prepared_fixture(&"bulb", &"parlor", PREPARATIONS.bulb_cells[0])
	$Dollhouse.show_prepared_fixture(&"thermostat", &"parlor", Vector3i(-4, 0, 1))
	$Dollhouse.target_selected.connect(_select_target)
	$Dollhouse.selection_dismissed.connect(_dismiss_context)
	$HouseHUD.pause_changed.connect(_set_paused)
	$HouseHUD.speed_changed.connect(_set_speed)
	$HouseHUD.floor_changed.connect(_show_floor)
	$HouseHUD.action_confirmed.connect(_confirm_action)
	$HouseHUD.dossier_requested.connect(_open_dossier)
	$HouseHUD.order_cancelled.connect(_cancel_order)
	$HouseHUD.history_opened.connect(_show_history)
	$HouseHUD.drawer_opened.connect(_dismiss_context)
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
	$Dollhouse.update_stair_motion(_clock.tick_progress())
	var sounds := _runtime.take_audible_events()
	$Dollhouse.update_sound_cues(live_delta, sounds)
	$HouseHUD.update_captions(live_delta, sounds)
	if $HouseHUD.history_visible() and sounds.any(func(event: Dictionary) -> bool:
		return event.kind == &"speech"):
		_show_history()
	$Dollhouse.update_bulb_flash(live_delta, _runtime.take_bulb_flashes())
	if _context_open:
		$HouseHUD.place_target($Dollhouse.screen_anchor(_target_anchor))


func _set_paused(paused: bool) -> void:
	_paused = paused
	_clock.set_paused(paused)


func _set_speed(index: int) -> void:
	_clock.set_speed(Scheduler.Speed.values()[index])


func _show_floor(floor: int) -> void:
	_dismiss_context()
	$Dollhouse.show_floor(floor)


func _show_camera_snapshot() -> void:
	$HouseHUD.show_tick(_clock.current_tick())
	$Dollhouse.show_contestants(_runtime.camera_snapshot().contestants)
	$Dollhouse.show_room_lighting(_runtime.dimmed_room_observations())


func _select_target(room_id: StringName, target: StringName, anchor: Vector3,
		contestant_id: StringName = &"") -> void:
	if room_id != _selected_room:
		_runtime.focus_room(room_id)
		$Dollhouse.clear_sound_cues()
		$HouseHUD.clear_captions()
	_selected_room = room_id
	_selected_target = target
	_selected_contestant = contestant_id
	_target_anchor = anchor
	_context_open = true
	$HouseHUD.close_drawers()
	$HouseHUD.hide_dossier()
	$HouseHUD.show_focus(HousePreview.room_name(room_id))
	_show_target()
	$HouseHUD.place_target($Dollhouse.screen_anchor(anchor))


func _dismiss_context() -> void:
	_close_target()
	$HouseHUD.hide_dossier()


func _close_target() -> void:
	_context_open = false
	$HouseHUD.hide_target()


func _open_dossier() -> void:
	if _context_open and _selected_target == &"contestant" and _dossiers.has(_selected_contestant):
		_close_target()
		$HouseHUD.show_dossier(_dossiers[_selected_contestant])


func _show_history() -> void:
	$HouseHUD.show_history(_runtime.attended_speech_history())


func _show_target() -> void:
	var room_name := HousePreview.room_name(_selected_room)
	_shown_bulb_status = _runtime.bulb_status(_selected_room)
	var actions: Dictionary[StringName, String] = {}
	var details: Array[String] = []
	if _selected_target in [&"room", &"thermostat"]:
		var setting := _runtime.thermostat_setting(_selected_room)
		if setting != -1:
			var thermostat := "Thermostat"
			for action: StringName in SETPOINTS:
				var name := String(action).capitalize()
				actions[action] = "Set " + name.to_lower()
				if SETPOINTS[action] == setting:
					thermostat = "Thermostat: " + name
			details.append(thermostat)
	if _selected_target in [&"room", &"phone"]:
		if _selected_room == _runtime.telephone_room():
			details.append("Disconnected phone: ready")
			actions[&"ring"] = "Ring disconnected phone"
	if _selected_target in [&"room", &"bulb"]:
		match _shown_bulb_status:
			ContestantRuntime.Bulb.READY:
				details.append("Prepared bulb: ready")
				actions[&"pop_bulb"] = "Pop prepared bulb"
			ContestantRuntime.Bulb.SPENT:
				details.append("Bulb: spent")
			ContestantRuntime.Bulb.REPLACED:
				details.append("Bulb: replaced")
	if _selected_target == &"contestant":
		details.append("Contestant camera")
	$HouseHUD.show_target(room_name, "\n".join(details), actions,
			_selected_target == &"contestant" and _dossiers.has(_selected_contestant))
	_offered_actions = actions


func _confirm_action(action: StringName) -> void:
	var room_name := HousePreview.room_name(_selected_room)
	if not _context_open or not _offered_actions.has(action):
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
