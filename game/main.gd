extends Node

const HousePreview = preload("res://observation/house_preview.gd")
const ScenarioLoader = preload("res://simulation/scenario_loader.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Calendar = preload("res://simulation/scenario_calendar.gd")
const ContestantRuntime = preload("res://simulation/contestant_runtime.gd")
const ObservationProjector = preload("res://observation/observation_projector.gd")
const House = preload("res://simulation/house_layout.gd")
const SkirmishPreparations = preload("res://simulation/skirmish_preparations.gd")
const Ledger = preload("res://simulation/intervention_ledger.gd")
const Catalogue = preload("res://simulation/intervention_catalogue.gd")

# Default preview cadence used by the existing fixtures.
const TICK_USEC: int = ScenarioLoader.DEFAULT_TIMING.normal_tick_usec
const FAST_RATE: int = ScenarioLoader.DEFAULT_TIMING.fast_multiplier
const VERY_FAST_RATE: int = ScenarioLoader.DEFAULT_TIMING.very_fast_multiplier
const SEED_ARGUMENT := "--scenario-seed="
const FOUR_PARTICIPANT_FIXTURE := "res://scenarios/rowan_house_four.json"
const REMOTE_ACTIONS := {
	&"phone": {&"ring": "Ring phone"},
	&"bulb": {&"pop_bulb": "Pop bulb"},
	&"thermostat": {&"hot": "Hot", &"cold": "Cold", &"comfortable": "Normal"},
}
const SETPOINTS := {
	&"hot": ContestantRuntime.Temperature.HOT,
	&"cold": ContestantRuntime.Temperature.COLD,
	&"comfortable": ContestantRuntime.Temperature.COMFORTABLE,
}

@export_file("*.json") var scenario_path := ScenarioLoader.DEFAULT_PATH

var _clock: Scheduler
var _calendar: Calendar
var _runtime: ContestantRuntime
var _camera_frame: Dictionary
var _prior_contestants: Array[Dictionary]
var _scenario: Dictionary
var _scenario_seed: int
var _preparations: SkirmishPreparations
var _dossiers: Dictionary[StringName, Dictionary]
var _participant_names: Dictionary[StringName, String] = {}
var _selected_room: StringName = &""
var _selected_target: StringName = &"room"
var _selected_contestant: StringName
var _context_open := false
var _pending_orders: Dictionary[int, String] = {}
var _pending_devices: Dictionary[int, String] = {}
var _paused := false
var _showing_results := false
var _next_checkpoint_second: int
var _round_number := 1
var _checkpoint_open := false
var _nightly_preparation_open := false
var _preparation_end_second := 0
var _doll_proposal: Dictionary = {}
var _targeted_preparation: StringName
var _staged_room: StringName


func _ready() -> void:
	var arguments := OS.get_cmdline_user_args()
	var launch_seed: Variant = _read_launch_seed(arguments)
	if launch_seed == null:
		push_error("Expected a single --scenario-seed=<signed 64-bit integer>")
		set_process(false)
		get_tree().quit(1)
		return
	_scenario_seed = launch_seed
	var path := scenario_path
	if OS.has_feature("editor") and "--rowan-house-four" in arguments:
		path = FOUR_PARTICIPANT_FIXTURE
	var result := ScenarioLoader.load_file(path)
	if not result.error.is_empty():
		push_error("Cannot launch house preview: " + result.error)
		set_process(false)
		get_tree().quit(1)
		return

	_scenario = result.scenario
	_preparations = SkirmishPreparations.new(_scenario.preparation_resources)
	var parameters: Dictionary = _scenario.parameters
	_dossiers = _scenario.dossiers
	for id: StringName in _dossiers:
		_participant_names[id] = _dossiers[id].name
	var show_navigation := "--show-navigation" in arguments
	$Dollhouse.show_plan(HousePreview.floor_plan(
			show_navigation, parameters.navigation_example_start, parameters.required_exit_id))
	for effect: StringName in SkirmishPreparations.SITES:
		for cell: Vector3i in SkirmishPreparations.SITES[effect]:
			$Dollhouse.show_preparation_site(effect, House.room_at(cell), cell)
	$Dollhouse.target_selected.connect(_select_target)
	$Dollhouse.selection_dismissed.connect(_dismiss_context)
	$Dollhouse.cancel_requested.connect(_cancel_spatial_selection)
	$Dollhouse.fixture_targeted.connect(_prepare_targeted_site)
	$Dollhouse.portable_dropped.connect(_propose_doll)
	$Dollhouse.placement_floor_requested.connect(_show_floor)
	$HouseHUD.pause_changed.connect(_set_paused)
	$HouseHUD.speed_changed.connect(_set_speed)
	$HouseHUD.floor_changed.connect(_show_floor)
	$HouseHUD.overview_requested.connect($Dollhouse.reset_overview)
	$HouseHUD.view_rotated.connect($Dollhouse.rotate_view)
	$HouseHUD.view_zoomed.connect($Dollhouse._zoom)
	$HouseHUD.dock_changed.connect($Dollhouse.set_dock_width)
	$HouseHUD.order_requested.connect(func(room: StringName, action: StringName) -> void:
		_confirm_action(action, room))
	$HouseHUD.dossier_requested.connect(_open_dossier)
	$HouseHUD.order_cancelled.connect(_cancel_order)
	$HouseHUD.history_opened.connect(_show_history)
	$HouseHUD.setup_dossier_requested.connect(_show_setup_dossier)
	$HouseHUD.skirmish_started.connect(_start_skirmish)
	$HouseHUD.abandon_confirmed.connect(_abandon_skirmish)
	$HouseHUD.results_requested.connect(_show_results)
	$HouseHUD.new_skirmish_requested.connect(_new_skirmish)
	$HouseHUD.main_menu_requested.connect(_return_to_main_menu)
	$HouseHUD.nightly_preparation_requested.connect(_open_nightly_preparation)
	$HouseHUD.nightly_preparation_confirmed.connect(_confirm_nightly_preparation)
	$HouseHUD.preparation_drag_requested.connect(_begin_preparation_drag)
	$HouseHUD.kit_changed.connect(_change_kit)
	$HouseHUD.portable_cancel_requested.connect(_clear_doll_proposal)
	$HouseHUD.effect_audio_muted.connect($Dollhouse.set_effect_audio_muted)
	$HouseHUD.flashes_reduced.connect($Dollhouse.set_flashes_reduced)
	$Dollhouse.set_effect_audio_muted($HouseHUD.mute_effect_audio)
	$Dollhouse.set_flashes_reduced($HouseHUD.reduce_flashes)
	$HouseHUD.show_preparation(_participant_names, _scenario.briefing, _scenario_seed)
	_refresh_preparation_inventory()


static func _read_launch_seed(arguments: PackedStringArray) -> Variant:
	var fixed_seed: Variant = null
	for argument: String in arguments:
		if argument == "--scenario-seed":
			return null
		if not argument.begins_with(SEED_ARGUMENT):
			continue
		var value := argument.trim_prefix(SEED_ARGUMENT)
		# Compare the round trip to reject overflow and partial numeric strings.
		if fixed_seed != null or not value.is_valid_int() or str(value.to_int()) != value:
			return null
		fixed_seed = value.to_int()
	return randi() if fixed_seed == null else fixed_seed


func _start_skirmish(start_paused := false) -> void:
	if _runtime != null:
		return
	_set_fixture_targeting(&"")
	_preparations.start()
	var parameters: Dictionary = _scenario.parameters
	var projector := ObservationProjector.new(_scenario.surveillance.camera_rooms, House.ROOMS.keys())
	var timing: Dictionary = _scenario.timing
	_calendar = Calendar.new(timing.start_second, timing.calendar_seconds_per_tick)
	_next_checkpoint_second = _calendar.first_checkpoint_after_start(timing.nightly_checkpoint_second)
	_clock = Scheduler.new(_scenario_seed, timing.normal_tick_usec, timing.fast_multiplier,
			timing.very_fast_multiplier, Callable(), timing.slow_divisor)
	var setup := _preparations.runtime_setup()
	setup["nightly_doll_for"] = _scenario.nightly_doll_for
	_runtime = ContestantRuntime.new(_scenario.cast, _clock, _scenario.motives, _scenario.trusted_contacts, {},
			parameters.required_exit_id, setup, projector,
			parameters.additional_reading_spots, ContestantRuntime.DEFAULT_ANCHOR_THRESHOLD,
			ScenarioLoader.select_natural_floorboards(_scenario.natural_floorboards, _scenario_seed), _calendar)
	_runtime.haunting_established.connect(_enter_aftermath)
	if _preparations.ledger != null:
		_runtime.prepared_bulb_spent.connect(_record_bulb_spent)
	_dismiss_context()
	_selected_room = &""
	$Dollhouse.clear_room_selection()
	$HouseHUD.show_live_controls()
	$HouseHUD.set_paused(start_paused)
	_show_camera_snapshot()
	_refresh_equipment()


func _record_bulb_spent(room: StringName) -> void:
	_preparations.ledger.record_activation(_preparations.installed_unit(&"bulb", room))


func _process(delta: float) -> void:
	if _showing_results or _checkpoint_open:
		return
	if _runtime == null:
		return
	var previous_tick := _clock.current_tick()
	var elapsed := roundi(delta * 1_000_000.0)
	var resolving_preparation := _preparation_end_second > 0
	var reached_boundary := false
	if _runtime.outcome() == ContestantRuntime.Outcome.ACTIVE:
		var stop := _calendar.tick_at_second(
				_preparation_end_second if resolving_preparation else _next_checkpoint_second)
		var stop_tick := floori(stop)
		reached_boundary = _clock.advance(elapsed, stop_tick, stop - stop_tick, _sample_camera)
	else:
		_clock.advance(elapsed, -1, 0.0, _sample_camera)
	if _clock.current_tick() != previous_tick:
		_show_camera_snapshot(_camera_frame)
		if not _pending_orders.is_empty():
			# The scheduler has attempted every confirmed order on the first tick.
			_pending_orders.clear()
			_pending_devices.clear()
			$HouseHUD.show_pending(_pending_orders)
		_refresh_equipment()
		_show_target()
	else:
		$Dollhouse.update_participant_motion(_clock.tick_progress())
	var live_delta := 0.0 if _paused else delta
	var sounds := _runtime.take_audible_events()
	var flashes := _runtime.take_bulb_flashes()
	if _paused:
		sounds.clear()
		flashes.clear()
	$Dollhouse.update_sound_cues(live_delta, sounds)
	$HouseHUD.update_captions(live_delta, sounds)
	if $HouseHUD.history_visible() and sounds.any(func(event: Dictionary) -> bool:
		return event.kind == &"speech"):
		_show_history()
	$Dollhouse.update_bulb_flash(live_delta, flashes)
	if _selected_contestant != &"" and sounds.any(func(event: Dictionary) -> bool:
		return event.kind == &"speech"):
		_show_target()
	# Resolve the entire boundary tick first: victory takes precedence over the
	# round view, and orders and observations are handled as on any live tick.
	if reached_boundary and _runtime.outcome() == ContestantRuntime.Outcome.ACTIVE:
		if resolving_preparation:
			_show_calendar_boundary(_preparation_end_second)
			_preparation_end_second = 0
			$HouseHUD.finish_nightly_window()
		else:
			_open_checkpoint()


func _show_calendar_boundary(second: int) -> void:
	$HouseHUD.show_calendar(_calendar.label_at_second(second))
	$Dollhouse.show_daylight(_calendar.daylight_at_second(second))


func _open_checkpoint() -> void:
	$HouseHUD.set_paused(true)
	_checkpoint_open = true
	_refresh_equipment()
	_dismiss_context()
	$Dollhouse.process_mode = Node.PROCESS_MODE_DISABLED
	_show_calendar_boundary(_next_checkpoint_second)
	$HouseHUD.show_round_end(_round_number, _calendar.label_at_second(_next_checkpoint_second))
	_preparation_end_second = _next_checkpoint_second + _scenario.timing.nightly_preparation_seconds
	_next_checkpoint_second += Calendar.SECONDS_PER_DAY
	_round_number += 1


func _close_checkpoint() -> void:
	_clear_doll_proposal()
	_checkpoint_open = false
	_nightly_preparation_open = false
	$Dollhouse.process_mode = Node.PROCESS_MODE_INHERIT
	$Dollhouse.context_selection_enabled = true
	$HouseHUD.hide_round_end()


func _open_nightly_preparation() -> void:
	if not _checkpoint_open or _nightly_preparation_open:
		return
	_nightly_preparation_open = true
	$Dollhouse.process_mode = Node.PROCESS_MODE_INHERIT
	$Dollhouse.context_selection_enabled = false
	var doll_for: StringName = _scenario.nightly_doll_for
	var ledger := _preparations.ledger
	if ledger != null:
		ledger.open_night(_round_number - 1)
	$HouseHUD.show_nightly_preparation(_calendar.label_at_second(_preparation_end_second),
			_can_stage_doll(), _participant_names.get(doll_for, ""),
			ledger != null and _staged_room == &"" and _retained_doll() == 0)


func _confirm_nightly_preparation(choice: StringName) -> void:
	if not _nightly_preparation_open or _runtime.outcome() != ContestantRuntime.Outcome.ACTIVE:
		return
	var ledger := _preparations.ledger
	var night := _round_number - 1
	match choice:
		&"doll":
			if not _can_stage_doll() or _doll_proposal.is_empty():
				return
			if ledger != null and not ledger.revise_night(night, [{
				"kind": Catalogue.Operation.PLACE, "unit": _retained_doll(),
				"cell": _doll_proposal.cell, "on_furniture": _doll_proposal.on_furniture,
			}]):
				return
			if not _runtime.stage_doll(_doll_proposal):
				if ledger != null:
					ledger.revise_night(night, [])
				return
			$Dollhouse.show_staged_doll(_doll_proposal)
			_staged_room = House.room_at(_doll_proposal.cell)
		&"skip":
			pass
		_:
			return
	if ledger != null:
		ledger.commit_night(night)
	_close_checkpoint()
	$HouseHUD.start_nightly_window(choice == &"doll")
	$HouseHUD.set_paused(false)
	_refresh_equipment()


func _begin_preparation_drag(effect: StringName, point: Vector2) -> void:
	if _runtime == null and SkirmishPreparations.SITES.has(effect):
		_set_fixture_targeting(effect)
	elif effect != &"doll" or not _nightly_preparation_open or not _can_stage_doll():
		return
	$Dollhouse.begin_placement_drag(point)


func _propose_doll(placement: Dictionary) -> void:
	if not _nightly_preparation_open or not _can_stage_doll():
		return
	if not placement.is_empty():
		_doll_proposal = placement
	$Dollhouse.show_portable_preview(_doll_proposal)
	var room := "" if _doll_proposal.is_empty() else HousePreview.room_name(House.room_at(_doll_proposal.cell))
	$HouseHUD.show_portable_proposal(room, "Drop on open floor or a supported surface." if placement.is_empty() else "")


func _can_stage_doll() -> bool:
	return _runtime.can_stage_doll() and (_preparations.ledger == null or _retained_doll() != 0)


func _retained_doll() -> int:
	var units: Dictionary = _preparations.ledger.snapshot().units
	for id: int in units:
		if units[id].capability == &"doll" and units[id].state == Ledger.State.KIT:
			return id
	return 0


func _change_kit(effect: StringName, retain: bool) -> void:
	var ledger := _preparations.ledger
	if _runtime != null or ledger == null or effect != &"doll" or _scenario.nightly_doll_for == &"":
		return
	# The current checkpoint can stage only one doll per run.
	var doll := _retained_doll()
	var changed: bool
	if retain:
		changed = doll == 0 and not ledger.acquire_kit(effect).is_empty()
	else:
		changed = ledger.undo_initial(doll)
	var feedback := "Kit updated." if changed else "No change. Check points, space and retained stock."
	_set_fixture_targeting(&"", feedback)
	_refresh_preparation_inventory()


func _refresh_preparation_inventory() -> void:
	var ledger := _preparations.ledger
	$HouseHUD.show_preparation_resources(ledger.snapshot() if ledger != null else {},
			_scenario.nightly_doll_for != &"")


func _clear_doll_proposal() -> void:
	_doll_proposal.clear()
	$Dollhouse.cancel_portable_drag()
	$Dollhouse.show_portable_preview({})
	if _nightly_preparation_open:
		$HouseHUD.show_portable_proposal("", "Drag to open floor or a supported surface.")


func _set_paused(paused: bool) -> void:
	_paused = paused
	_clock.set_paused(paused)
	if paused:
		$Dollhouse.stop_effect_audio()


func _set_speed(speed: int) -> void:
	_clock.set_speed(speed)


func _enter_aftermath() -> void:
	_preparation_end_second = 0
	if _checkpoint_open:
		_close_checkpoint()
	_pending_orders.clear()
	_pending_devices.clear()
	$HouseHUD.show_pending(_pending_orders)
	$HouseHUD.show_aftermath()
	_refresh_equipment()
	if _context_open:
		_show_target()


func _abandon_skirmish() -> void:
	if _runtime != null and _runtime.abandon():
		_show_results()


func _show_results() -> void:
	if _runtime == null or _runtime.outcome() == ContestantRuntime.Outcome.ACTIVE or _showing_results:
		return
	if _checkpoint_open:
		_close_checkpoint()
	_preparation_end_second = 0
	_showing_results = true
	_set_paused(true)
	_pending_orders.clear()
	_pending_devices.clear()
	$HouseHUD.show_pending(_pending_orders)
	_dismiss_context()
	$Dollhouse.clear_sound_cues()
	$Dollhouse.hide()
	$Dollhouse.process_mode = Node.PROCESS_MODE_DISABLED
	$HouseHUD.show_results(_runtime.outcome() == ContestantRuntime.Outcome.VICTORY, _scenario_seed)


func _new_skirmish() -> void:
	if _showing_results:
		var error := get_tree().reload_current_scene()
		if error != OK:
			push_error("Cannot restart skirmish: " + error_string(error))


func _return_to_main_menu() -> void:
	if _showing_results:
		var error := get_tree().change_scene_to_file("res://ui/main_menu.tscn")
		if error != OK:
			push_error("Cannot return to the main menu: " + error_string(error))


func _show_floor(floor: int) -> void:
	$Dollhouse.show_floor(floor)
	$HouseHUD.select_floor(floor)
	_show_target()


func _sample_camera() -> void:
	# Even in catch-up, use the actual penultimate observation. Keep only the
	# pair needed for the current frame; there is no presentation backlog.
	_prior_contestants = _camera_frame.get("contestants", [] as Array[Dictionary])
	_camera_frame = _runtime.camera_snapshot()


func _show_camera_snapshot(snapshot := {}) -> void:
	if snapshot.is_empty():
		_sample_camera()
		snapshot = _camera_frame
	var tick := _clock.current_tick()
	$HouseHUD.show_calendar(_calendar.label_at_tick(tick))
	$Dollhouse.show_daylight(_calendar.daylight_at_tick(tick))
	$Dollhouse.show_room_lighting(_runtime.dimmed_room_observations())
	$Dollhouse.show_contestants(snapshot.contestants, _prior_contestants, _participant_names)
	$Dollhouse.update_participant_motion(_clock.tick_progress())
	$Dollhouse.show_apparitions(snapshot.get("apparitions", [] as Array[Dictionary]))
	# Use the same known equipment availability as the contextual controls.
	if _runtime.outcome() != ContestantRuntime.Outcome.ACTIVE:
		$Dollhouse.show_available_fixtures({&"phone": [], &"thermostat": [], &"bulb": []})
		return
	$Dollhouse.show_available_fixtures({
		&"phone": [_runtime.telephone_room()],
		&"thermostat": House.ROOMS.keys().filter(
				func(room: StringName) -> bool: return _runtime.thermostat_setting(room) != -1),
		&"bulb": House.ROOMS.keys().filter(
				func(room: StringName) -> bool: return _runtime.bulb_status(room) == ContestantRuntime.Bulb.READY),
	})


func _select_target(room_id: StringName, target: StringName, _anchor: Vector3,
		contestant_id: StringName = &"") -> void:
	if _showing_results or _checkpoint_open:
		return
	if contestant_id == &"" and _runtime != null and room_id != _selected_room:
		_runtime.focus_room(room_id)
		$Dollhouse.clear_sound_cues()
		$HouseHUD.clear_captions()
	if contestant_id == &"":
		_selected_room = room_id
		if _runtime != null:
			$HouseHUD.show_focus(HousePreview.room_name(room_id))
	_selected_target = target
	_selected_contestant = contestant_id
	_context_open = true
	if _runtime != null:
		$HouseHUD.reveal_context()
	_show_target()


func _dismiss_context() -> void:
	_close_target()
	$HouseHUD.hide_dossier()


func _cancel_spatial_selection() -> void:
	if _targeted_preparation != &"":
		_set_fixture_targeting(&"", "Installation cancelled.")
	elif _nightly_preparation_open:
		if _can_stage_doll():
			if $Dollhouse.is_placement_dragging():
				$Dollhouse.cancel_portable_drag()
				_propose_doll({})
			else:
				_clear_doll_proposal()
	else:
		_dismiss_context()


func _set_fixture_targeting(effect: StringName, feedback := "") -> void:
	if _runtime != null:
		return
	_targeted_preparation = effect
	if effect == &"":
		$Dollhouse.cancel_portable_drag()
	var sites: Array = SkirmishPreparations.SITES.get(effect, [])
	$Dollhouse.target_fixture(effect, sites.filter(
			func(cell: Vector3i) -> bool: return _preparations.is_prepared_at(effect, cell)),
			sites.filter(func(cell: Vector3i) -> bool: return _preparations.can_edit_site(effect, cell)))
	$HouseHUD.show_fixture_targeting(effect, feedback)


func _prepare_targeted_site(cell: Variant) -> void:
	if _runtime != null or _targeted_preparation == &"":
		return
	var effect := _targeted_preparation
	var name: String = SkirmishPreparations.NAMES[effect]
	var install: bool = cell is Vector3i and not _preparations.is_prepared_at(effect, cell)
	if not cell is Vector3i or not _preparations.set_prepared_at(effect, cell, install):
		_set_fixture_targeting(&"", "Drop rejected. Use a highlighted fixture and check remaining points.")
		return
	var change := "Prepared" if install else "Removed"
	var site := "Stair tread" if cell == House.STAIR_CREAK_CELL else HousePreview.room_name(House.room_at(cell))
	_set_fixture_targeting(&"", "%s: %s · %s" % [change, name, site])
	_refresh_preparation_inventory()
	_refresh_equipment()


func _close_target() -> void:
	_context_open = false
	_selected_contestant = &""
	$HouseHUD.hide_target()


func _open_dossier() -> void:
	if _context_open and _selected_target == &"contestant" and _dossiers.has(_selected_contestant):
		$HouseHUD.show_dossier(_dossiers[_selected_contestant])


func _show_setup_dossier(id: StringName) -> void:
	if not _dossiers.has(id):
		return
	if _runtime == null:
		$HouseHUD.show_dossier(_dossiers[id])
	else:
		_selected_contestant = id
		_selected_target = &"contestant"
		_context_open = true
		$HouseHUD.reveal_context()
		_show_target()


func _show_history() -> void:
	$HouseHUD.show_history(_runtime.attended_speech_history(), _calendar.label_at_tick)


func _show_target() -> void:
	if _runtime == null or not _context_open:
		return
	if _dossiers.has(_selected_contestant):
		var card: Dictionary = _dossiers[_selected_contestant]
		var recent: Array[String] = []
		for record: Dictionary in _runtime.attended_speech_history():
			for line: Dictionary in record.lines:
				if line.get("speaker") == _selected_contestant:
					recent.append("%s · %s" % [_calendar.label_at_tick(line.tick), $HouseHUD.speech_text(line)])
		var summary := "%s · Age %d\nPre-study dossier" % [card.occupation, card.age]
		$HouseHUD.show_target(card.name, summary, "RECENT ATTRIBUTED DIALOGUE\n\n" +
				("\n\n".join(recent.slice(-3)) if not recent.is_empty() else "No captured lines."), true)
		return
	var details: PackedStringArray = []
	for entry: Dictionary in _equipment_entries():
		if entry.room == _selected_room:
			details.append("%s: %s" % [entry.function, entry.state])
	if _preparations.is_prepared(&"floorboards", _selected_room):
		details.append("Prepared creaks · passive")
	if _staged_room == _selected_room and _staged_room != &"":
		details.append("Porcelain doll · staged")
	var occupants: PackedStringArray = []
	for entry: Dictionary in _camera_frame.get("contestants", []):
		if entry.location.room_id == _selected_room and entry.location.cell.y == $Dollhouse.displayed_floor() \
				and _participant_names.has(entry.contestant_id):
			occupants.append(_participant_names[entry.contestant_id])
	if not occupants.is_empty():
		details.append("\nOn camera: " + ", ".join(occupants))
	$HouseHUD.show_target(HousePreview.room_name(_selected_room), "\n".join(details), "")


func _equipment_entries() -> Array[Dictionary]:
	var entries: Array[Dictionary] = []
	for room: StringName in House.ROOMS:
		for effect: StringName in REMOTE_ACTIONS:
			if not _preparations.is_prepared(effect, room):
				continue
			var state := "installed"
			var enabled := _runtime != null and not _checkpoint_open \
					and _runtime.outcome() == ContestantRuntime.Outcome.ACTIVE
			if _runtime != null:
				match effect:
					&"thermostat":
						var setting: Variant = SETPOINTS.find_key(_runtime.thermostat_setting(room))
						state = REMOTE_ACTIONS.thermostat.get(setting, "unavailable")
						enabled = enabled and setting != null
					&"phone":
						state = "available" if _runtime.telephone_room() == room else "unavailable"
						enabled = enabled and _runtime.telephone_room() == room
					&"bulb":
						var bulb := _runtime.bulb_status(room)
						state = {ContestantRuntime.Bulb.READY: "available", ContestantRuntime.Bulb.SPENT: "spent",
								ContestantRuntime.Bulb.REPLACED: "replaced"}.get(bulb, "unavailable")
						enabled = enabled and bulb == ContestantRuntime.Bulb.READY
			var key := _device_key(room, effect)
			var count := _pending_devices.values().count(key)
			if count > 0:
				state += " · %d pending" % count
			entries.append({"room": room, "site": _qualified_room(room), "effect": effect,
					"function": {&"thermostat": "Temperature", &"phone": "Ring phone", &"bulb": "Pop bulb"}[effect],
					"state": state, "actions": REMOTE_ACTIONS[effect], "enabled": enabled})
	return entries


func _qualified_room(room: StringName) -> String:
	var floor: String = "Ground" if House.ROOMS[room].floor == 0 else "Upper"
	return "%s / %s" % [floor, HousePreview.room_name(room)]


func _device_key(room: StringName, effect: StringName) -> String:
	return "%s/%s" % [room, effect]


func _refresh_equipment() -> void:
	$HouseHUD.show_equipment(_equipment_entries())


func _confirm_action(action: StringName, room: StringName = &"") -> void:
	if room == &"":
		room = _selected_room
	if _runtime == null or _checkpoint_open or not House.ROOMS.has(room):
		return
	if _runtime.outcome() != ContestantRuntime.Outcome.ACTIVE:
		return
	var room_name := _qualified_room(room)
	var ticket: int
	var description: String
	var effect: StringName
	if action == &"ring" and room == _runtime.telephone_room():
		ticket = _runtime.queue_telephone_ring()
		description = "Ring phone"
		effect = &"phone"
	elif action == &"pop_bulb" and _runtime.bulb_status(room) == ContestantRuntime.Bulb.READY:
		ticket = _runtime.queue_bulb_pop(room)
		description = "Pop bulb"
		effect = &"bulb"
	elif SETPOINTS.has(action) and _runtime.thermostat_setting(room) != -1:
		ticket = _runtime.queue_temperature(room, SETPOINTS[action])
		description = "Temperature: " + REMOTE_ACTIONS.thermostat[action]
		effect = &"thermostat"
	else:
		return
	if ticket != 0:
		_pending_orders[ticket] = room_name + ": " + description
		_pending_devices[ticket] = _device_key(room, effect)
		$HouseHUD.show_pending(_pending_orders)
		_refresh_equipment()
		_show_target()


func _cancel_order(ticket: int) -> void:
	if _pending_orders.has(ticket) and _clock.cancel_live_trigger(ticket):
		_pending_orders.erase(ticket)
		_pending_devices.erase(ticket)
		$HouseHUD.show_pending(_pending_orders)
		_refresh_equipment()
		_show_target()
