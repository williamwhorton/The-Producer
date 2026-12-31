extends Node

const HousePreview = preload("res://observation/house_preview.gd")
const ScenarioLoader = preload("res://simulation/scenario_loader.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Calendar = preload("res://simulation/scenario_calendar.gd")
const ContestantRuntime = preload("res://simulation/contestant_runtime.gd")
const ObservationProjector = preload("res://observation/observation_projector.gd")
const House = preload("res://simulation/house_layout.gd")
const SkirmishPreparations = preload("res://simulation/skirmish_preparations.gd")

# Default preview cadence used by the existing fixtures.
const TICK_USEC: int = ScenarioLoader.DEFAULT_TIMING.normal_tick_usec
const FAST_RATE: int = ScenarioLoader.DEFAULT_TIMING.fast_multiplier
const VERY_FAST_RATE: int = ScenarioLoader.DEFAULT_TIMING.very_fast_multiplier
const SEED_ARGUMENT := "--scenario-seed="
const FOUR_PARTICIPANT_FIXTURE := "res://scenarios/rowan_house_four.json"
const HOUSE_TARGET_NAMES := {&"stairs": "Stair landing", &"reading_chair": "Reading chair"}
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
var _preparations := SkirmishPreparations.new()
var _dossiers: Dictionary[StringName, Dictionary]
var _participant_names: Dictionary[StringName, String] = {}
var _selected_room: StringName = &""
var _selected_target: StringName = &"room"
var _selected_contestant: StringName
var _target_anchor := Vector3.ZERO
var _context_open := false
var _offered_actions: Dictionary[StringName, String] = {}
var _shown_bulb_status := ContestantRuntime.Bulb.UNPREPARED
var _pending_orders: Dictionary[int, String] = {}
var _paused := false
var _showing_results := false
var _next_checkpoint_second: int
var _round_number := 1
var _checkpoint_open := false
var _nightly_preparation_open := false
var _preparation_end_second := 0
var _doll_proposal: Dictionary = {}
var _targeting_bulb := false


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
	var parameters: Dictionary = _scenario.parameters
	_dossiers = _scenario.dossiers
	for id: StringName in _dossiers:
		_participant_names[id] = _dossiers[id].name
	var show_navigation := "--show-navigation" in arguments
	$Dollhouse.show_plan(HousePreview.floor_plan(
			show_navigation, parameters.navigation_example_start, parameters.required_exit_id))
	for effect: StringName in SkirmishPreparations.SITES:
		for room: StringName in SkirmishPreparations.SITES[effect]:
			$Dollhouse.show_preparation_site(effect, room, SkirmishPreparations.SITES[effect][room])
	$Dollhouse.target_selected.connect(_select_target)
	$Dollhouse.selection_dismissed.connect(_dismiss_context)
	$Dollhouse.cancel_requested.connect(_cancel_spatial_selection)
	$Dollhouse.fixture_targeted.connect(_prepare_targeted_bulb)
	$Dollhouse.portable_dropped.connect(_propose_doll)
	$Dollhouse.placement_floor_requested.connect(_show_floor)
	$HouseHUD.pause_changed.connect(_set_paused)
	$HouseHUD.speed_changed.connect(_set_speed)
	$HouseHUD.floor_changed.connect(_show_floor)
	$HouseHUD.overview_requested.connect($Dollhouse.reset_overview)
	$HouseHUD.view_rotated.connect($Dollhouse.rotate_view)
	$HouseHUD.action_confirmed.connect(_confirm_action)
	$HouseHUD.dossier_requested.connect(_open_dossier)
	$HouseHUD.order_cancelled.connect(_cancel_order)
	$HouseHUD.history_opened.connect(_show_history)
	$HouseHUD.drawer_opened.connect(_dismiss_context)
	$HouseHUD.setup_dossier_requested.connect(_show_setup_dossier)
	$HouseHUD.skirmish_started.connect(_start_skirmish)
	$HouseHUD.abandon_confirmed.connect(_abandon_skirmish)
	$HouseHUD.results_requested.connect(_show_results)
	$HouseHUD.new_skirmish_requested.connect(_new_skirmish)
	$HouseHUD.main_menu_requested.connect(_return_to_main_menu)
	$HouseHUD.nightly_preparation_requested.connect(_open_nightly_preparation)
	$HouseHUD.nightly_preparation_confirmed.connect(_confirm_nightly_preparation)
	$HouseHUD.bulb_targeting_requested.connect(_toggle_bulb_targeting)
	$HouseHUD.portable_drag_requested.connect(_begin_doll_drag)
	$HouseHUD.portable_cancel_requested.connect(_clear_doll_proposal)
	$HouseHUD.effect_audio_muted.connect($Dollhouse.set_effect_audio_muted)
	$HouseHUD.flashes_reduced.connect($Dollhouse.set_flashes_reduced)
	$Dollhouse.set_effect_audio_muted($HouseHUD.mute_effect_audio)
	$Dollhouse.set_flashes_reduced($HouseHUD.reduce_flashes)
	$HouseHUD.show_preparation(_participant_names, _scenario.briefing, _scenario_seed)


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
	_set_bulb_targeting(false)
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
	_dismiss_context()
	_selected_room = &""
	$Dollhouse.clear_room_selection()
	$HouseHUD.show_live_controls()
	$HouseHUD.set_paused(start_paused)
	_show_camera_snapshot()


func _process(delta: float) -> void:
	if _showing_results or _checkpoint_open:
		return
	if _runtime == null:
		if _context_open:
			$HouseHUD.place_target($Dollhouse.screen_anchor(_target_anchor))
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
			$HouseHUD.show_pending(_pending_orders)
			_show_target()
		elif _runtime.bulb_status(_selected_room) != _shown_bulb_status:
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
	if _context_open:
		$HouseHUD.place_target($Dollhouse.screen_anchor(_target_anchor))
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
	$Dollhouse.set_nightly_view(false)
	$HouseHUD.hide_round_end()


func _open_nightly_preparation() -> void:
	if not _checkpoint_open or _nightly_preparation_open:
		return
	_nightly_preparation_open = true
	$Dollhouse.process_mode = Node.PROCESS_MODE_INHERIT
	$Dollhouse.context_selection_enabled = false
	$Dollhouse.set_nightly_view(true)
	var doll_for: StringName = _scenario.nightly_doll_for
	$HouseHUD.show_nightly_preparation(_calendar.label_at_second(_preparation_end_second),
			_runtime.can_stage_doll(), _participant_names.get(doll_for, ""))


func _confirm_nightly_preparation(choice: StringName) -> void:
	if not _nightly_preparation_open or _runtime.outcome() != ContestantRuntime.Outcome.ACTIVE:
		return
	match choice:
		&"doll":
			if not _runtime.stage_doll(_doll_proposal):
				return
			$Dollhouse.show_staged_doll(_doll_proposal)
		&"skip":
			pass
		_:
			return
	_close_checkpoint()
	$HouseHUD.start_nightly_window(choice == &"doll")
	$HouseHUD.set_paused(false)


func _begin_doll_drag(point: Vector2) -> void:
	if _nightly_preparation_open and _runtime.can_stage_doll():
		$Dollhouse.begin_portable_drag(point)


func _propose_doll(placement: Dictionary) -> void:
	if not _nightly_preparation_open or not _runtime.can_stage_doll():
		return
	if not placement.is_empty():
		_doll_proposal = placement
	$Dollhouse.show_portable_preview(_doll_proposal)
	var room := "" if _doll_proposal.is_empty() else HousePreview.room_name(House.room_at(_doll_proposal.cell))
	$HouseHUD.show_portable_proposal(room, "Drop on open floor or a supported surface." if placement.is_empty() else "")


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
	$HouseHUD.show_pending(_pending_orders)
	$HouseHUD.show_aftermath()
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
	_dismiss_context()
	$Dollhouse.show_floor(floor)
	$HouseHUD.select_floor(floor)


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
		&"thermostat": SkirmishPreparations.SITES.thermostat.keys().filter(
				func(room: StringName) -> bool: return _runtime.thermostat_setting(room) != -1),
		&"bulb": SkirmishPreparations.SITES.bulb.keys().filter(
				func(room: StringName) -> bool: return _runtime.bulb_status(room) == ContestantRuntime.Bulb.READY),
	})


func _select_target(room_id: StringName, target: StringName, anchor: Vector3,
		contestant_id: StringName = &"") -> void:
	if _showing_results or _checkpoint_open:
		return
	if _runtime != null and room_id != _selected_room:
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
	if _runtime != null:
		$HouseHUD.show_focus(HousePreview.room_name(room_id))
	_show_target()
	$HouseHUD.place_target($Dollhouse.screen_anchor(anchor))


func _dismiss_context() -> void:
	_close_target()
	$HouseHUD.hide_dossier()


func _cancel_spatial_selection() -> void:
	if _targeting_bulb:
		_set_bulb_targeting(false)
	elif _nightly_preparation_open:
		if _runtime.can_stage_doll():
			_clear_doll_proposal()
	else:
		_dismiss_context()


func _toggle_bulb_targeting() -> void:
	if _runtime == null:
		_set_bulb_targeting(not _targeting_bulb)


func _set_bulb_targeting(active: bool, feedback := "") -> void:
	_targeting_bulb = active
	_dismiss_context()
	$Dollhouse.clear_room_selection()
	$Dollhouse.target_fixture(&"bulb" if active else &"")
	$HouseHUD.show_bulb_targeting(active, feedback)


func _prepare_targeted_bulb(room: StringName) -> void:
	if _runtime != null or not _targeting_bulb:
		return
	var install := not _preparations.is_prepared(&"bulb", room)
	if not _preparations.set_prepared(&"bulb", room, install):
		$HouseHUD.show_bulb_targeting(true, "No eligible bulb there. Click a highlighted bulb or press Esc.")
		return
	var change := "Bulb prepared" if install else "Preparation removed"
	_set_bulb_targeting(false, "%s · %s" % [change, HousePreview.room_name(room)])


func _close_target() -> void:
	_context_open = false
	$HouseHUD.hide_target()


func _open_dossier() -> void:
	if _context_open and _selected_target == &"contestant" and _dossiers.has(_selected_contestant):
		_close_target()
		$HouseHUD.show_dossier(_dossiers[_selected_contestant])


func _show_setup_dossier(id: StringName) -> void:
	if _runtime == null and _dossiers.has(id):
		_close_target()
		$HouseHUD.show_dossier(_dossiers[id])


func _show_history() -> void:
	$HouseHUD.show_history(_runtime.attended_speech_history(), _calendar.label_at_tick)


func _show_target() -> void:
	if _runtime == null:
		_show_preparation_target()
		return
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
		details.append("Participant camera")
	elif HOUSE_TARGET_NAMES.has(_selected_target):
		details.append(HOUSE_TARGET_NAMES[_selected_target])
	if _runtime.outcome() != ContestantRuntime.Outcome.ACTIVE:
		actions.clear()
	$HouseHUD.show_target(room_name, "\n".join(details), actions,
			_selected_target == &"contestant" and _dossiers.has(_selected_contestant))
	_offered_actions = actions


func _show_preparation_target() -> void:
	var actions: Dictionary[StringName, String] = {}
	var details: Array[String] = []
	for effect: StringName in SkirmishPreparations.SITES:
		if not SkirmishPreparations.SITES[effect].has(_selected_room) \
				or _selected_target not in [&"room", effect]:
			continue
		var name: String = SkirmishPreparations.NAMES[effect]
		var prepared := _preparations.is_prepared(effect, _selected_room)
		if prepared:
			details.append(name + " · prepared")
		if effect == &"bulb":
			if not prepared:
				details.append(name + " · select Prepare popping bulb to target")
			continue
		actions[effect] = ("Remove: " if prepared else "Prepare: ") + name
	if actions.is_empty() and details.is_empty():
		if HOUSE_TARGET_NAMES.has(_selected_target):
			details.append(HOUSE_TARGET_NAMES[_selected_target])
		details.append("No preparation sites here")
	$HouseHUD.show_target(HousePreview.room_name(_selected_room), "\n".join(details), actions)
	_offered_actions = actions


func _confirm_action(action: StringName) -> void:
	if _checkpoint_open or not _context_open or not _offered_actions.has(action):
		return
	if _runtime == null:
		_preparations.set_prepared(action, _selected_room,
				not _preparations.is_prepared(action, _selected_room))
		_show_target()
		return
	if _runtime.outcome() != ContestantRuntime.Outcome.ACTIVE:
		return
	var room_name := HousePreview.room_name(_selected_room)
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
	if ticket != 0:
		_pending_orders[ticket] = room_name + ": " + description
		$HouseHUD.show_pending(_pending_orders)


func _cancel_order(ticket: int) -> void:
	if _pending_orders.has(ticket) and _clock.cancel_live_trigger(ticket):
		_pending_orders.erase(ticket)
		$HouseHUD.show_pending(_pending_orders)
