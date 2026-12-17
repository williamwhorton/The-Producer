extends SceneTree
## Exercise the actual skirmish and lifecycle with default seed, cast and tuning.

const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const STEP := Main.TICK_USEC / 1_000_000.0
const FLOOR_POINTS := {&"parlor": Vector3(-0.55, 0, 1.4), &"study": Vector3(0.5, 0, 0)}

var _main: Main
var _hud: CanvasLayer
var _victory_ticks: Array[int] = []
var _late_ticket := 0
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	_bind_scene()
	await _prepare_and_start()
	if _failures != 0:
		quit(1)
		return
	await _check_aftermath()
	await _new_skirmish()
	await _check_abandonment()
	await _new_skirmish()
	await _prepare_and_start()
	await _advance_to_victory()
	await _check_victory_results()
	if _failures == 0:
		print("PASS: paused dropdown orders queue and execute; victory at tick 37; aftermath, results, abandonment and reset")
	quit(0 if _failures == 0 else 1)


func _bind_scene() -> void:
	_main = current_scene
	_main.set_process(false)
	_hud = _main.get_node("HouseHUD")


func _prepare_and_start() -> void:
	for room: StringName in FLOOR_POINTS:
		await _pick_room(room)
		for action: StringName in [&"thermostat", &"floorboards", &"bulb"]:
			await _choose_action(action)
		if room == &"parlor":
			await _choose_action(&"phone")
	await _click_control("PreparationControls/Start")
	if not _main._runtime:
		_check(false, "Start skirmish did not create the runtime")
		quit(1)
		return
	await _click_control("TimeControls/Pause")
	await _pick_room(&"parlor")
	await _choose_action(&"hot")
	var orders: Button = _hud.get_node("TimeControls/Orders")
	var pending: OptionButton = _hud.get_node("OrdersPanel/List/Pending")
	_check(orders.text == "Orders (1)" and pending.item_count == 1
			and pending.get_item_text(0) == "Parlor: Set hot",
			"the first confirmation queues the thermostat order")
	await _pick_room(&"study")
	await _choose_action(&"hot")
	_check(orders.text == "Orders (2)" and pending.item_count == 2
			and pending.get_item_text(0) == "Parlor: Set hot"
			and pending.get_item_text(1) == "Study: Set hot"
			and pending.get_item_id(0) != pending.get_item_id(1),
			"the second confirmation visibly adds a separate order")
	await _screenshot("two-orders")
	await _pick_room(&"parlor")
	await _choose_action(&"ring")
	await _choose_action(&"pop_bulb")
	_check(orders.text == "Orders (4)" and pending.get_item_text(2) == "Parlor: Ring phone"
			and pending.get_item_text(3) == "Parlor: Pop bulb",
			"changing the dropdown selection also adds orders without reselecting the room")
	await _pick_room(&"study")
	await _choose_action(&"pop_bulb")
	_main._process(STEP * 50)
	_check(_main._clock.current_tick() == 0 and orders.text == "Orders (5)"
			and pending.item_count == 5
			and _main._runtime.thermostat_setting(&"parlor") == Runtime.Temperature.COMFORTABLE
			and _main._runtime.bulb_status(&"parlor") == Runtime.Bulb.READY,
			"manual pause keeps all five initial orders pending")
	await _click_control("TimeControls/Pause")


func _advance_to_victory() -> void:
	_victory_ticks.clear()
	_main._runtime.haunting_established.connect(func() -> void:
		_victory_ticks.append(_main._clock.current_tick()))
	# Queue a new order from an earlier event on the crossing tick. It belongs
	# to tick 38, even if both ticks are resolved in a single advance call.
	_main._clock.schedule_autonomous(37, func() -> void:
		_late_ticket = _main._runtime.queue_temperature(&"study", Runtime.Temperature.COLD))
	for tick in range(1, 37):
		_main._process(STEP)
		if tick == 1:
			_check(_main._runtime.thermostat_setting(&"parlor") == Runtime.Temperature.HOT
					and _main._runtime.thermostat_setting(&"study") == Runtime.Temperature.HOT
					and _main._runtime.bulb_status(&"parlor") == Runtime.Bulb.SPENT
					and _main._runtime.bulb_status(&"study") == Runtime.Bulb.SPENT
					and not _hud.get_node("TimeControls/Orders").visible,
					"the queued thermostat and bulb effects execute on the first resumed tick")
		if tick == 10:
			_check(_main._runtime._emergence._can_manifest()
					and _main._runtime.outcome() == Runtime.Outcome.ACTIVE,
					"temporary autonomous manifestation is not victory")
	_check(_victory_ticks.is_empty() and not _main._runtime.has_established_haunting()
			and _hud.get_node("TimeControls/Abandon").visible,
			"no success or advance notification before threshold crossing")
	_main._process(STEP * 4)
	_check(_late_ticket > 0 and _main._runtime.thermostat_setting(&"study") == Runtime.Temperature.HOT,
			"an order queued during the crossing tick does not execute on tick 38")
	_check(_victory_ticks == [37] and _main._clock.current_tick() == 40
			and _main._runtime.outcome() == Runtime.Outcome.VICTORY,
			"victory latches on the exact residency tick inside a multi-tick frame")


func _check_aftermath() -> void:
	await _click_control("TimeControls/Abandon")
	var dialog: ConfirmationDialog = _hud.get_node("AbandonConfirmation")
	_check(dialog.visible, "abandonment asks for confirmation")
	await _advance_to_victory()
	_check(not dialog.visible and not _main._runtime.abandon()
			and not _hud.get_node("TimeControls/Abandon").visible
			and _hud.get_node("TimeControls/Results").visible
			and "VICTORY" in _hud.get_node("Heading/Subtitle").text,
			"victory supersedes even an open abandon confirmation")
	await _pick_room(&"study")
	_main._confirm_action(&"cold")
	_check(not _hud.get_node("Interventions/Action").visible
			and not _hud.get_node("Interventions/Confirm").visible
			and _main._pending_orders.is_empty()
			and _main._runtime.queue_temperature(&"study", Runtime.Temperature.COLD) == 0
			and _main._runtime.queue_bulb_pop(&"study") == 0
			and _main._runtime.queue_telephone_ring() == 0,
			"aftermath removes order controls and rejects commands at the queue boundary")
	var runtime := _main._runtime
	_check(runtime.bulb_status(&"study") == Runtime.Bulb.SPENT
			and not runtime.camera_snapshot().contestants.is_empty(),
			"the existing lighting and cast survive victory")
	await _click_control("TimeControls/Pause")
	var snapshot := runtime.camera_snapshot()
	var initial_locations := {}
	for actor: Dictionary in snapshot.contestants:
		initial_locations[actor.contestant_id] = actor.location
	var energy: int = runtime._emergence._room_energy.study
	_main._process(STEP * 90)
	_check(runtime.camera_snapshot() == snapshot and runtime._emergence._room_energy.study == energy,
			"manual pause freezes actors and ghost in aftermath")
	_hud.get_node("Floor").select(1)
	_hud.get_node("Floor").item_selected.emit(1)
	_check(_main.get_node("Dollhouse")._displayed_floor == 1
			and _hud.get_node("Footer/Room").text == "Mic · Study",
			"offscreen navigation retains the deliberately focused microphone")
	_hud.get_node("Floor").select(0)
	_hud.get_node("Floor").item_selected.emit(0)
	await _click_control("TimeControls/History")
	_check(_hud.get_node("HistoryPanel").visible, "attended history remains available")
	await _click_control("TimeControls/History")
	await _pick_room(&"study")
	await _screenshot("aftermath")
	await _click_control("TimeControls/Pause")
	var actor_changed := false
	var heard_knock := false
	for i in range(40):
		_main._process(STEP)
		heard_knock = heard_knock or "Knock" in _hud.get_node("Caption").text
		for actor: Dictionary in runtime.camera_snapshot().contestants:
			actor_changed = actor_changed or actor.location != initial_locations.get(actor.contestant_id)
			_check(actor.keys().all(func(key: String) -> bool:
				return key in ["contestant_id", "source", "tick", "location", "activity", "gesture"]),
				"aftermath camera still exposes only authorized physical evidence")
	_check(actor_changed and heard_knock and runtime._emergence._room_energy.study > energy
			and _victory_ticks == [37],
			"resumed aftermath advances existing participant and ghost behavior without retriggering victory")
	_check(runtime.attended_speech_history().is_empty()
			and not _hud.get_node("Caption").text.contains("Haunting"),
			"no automatic record or extra surveillance evidence from the outcome")
	await _check_victory_results()


func _check_victory_results() -> void:
	var tick := _main._clock.current_tick()
	await _click_control("TimeControls/Results")
	_main._process(STEP * 50)
	_check(_hud.get_node("Results").visible
			and _hud.get_node("Results/Card/Content/Outcome").text == "Victory"
			and not _main.get_node("Dollhouse").visible and _main._clock.current_tick() == tick,
			"results are available immediately and stop simulation")
	await _screenshot("victory")


func _check_abandonment() -> void:
	await _click_control("PreparationControls/Start")
	await _click_control("TimeControls/Pause")
	await _click_control("TimeControls/Abandon")
	var dialog: ConfirmationDialog = _hud.get_node("AbandonConfirmation")
	await _screenshot("confirmation")
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	_check(not dialog.visible and _main._runtime.outcome() == Runtime.Outcome.ACTIVE,
			"cancel leaves paused skirmish active")
	await _click_control("TimeControls/Abandon")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	_main._process(STEP * 50)
	_check(_main._runtime.outcome() == Runtime.Outcome.ABANDONED
			and _hud.get_node("Results/Card/Content/Outcome").text == "Skirmish abandoned"
			and _main._clock.current_tick() == 0,
			"explicit confirmation produces a distinct abandoned result and stops time")
	await _screenshot("abandoned")


func _new_skirmish() -> void:
	_click_at(_hud.get_node("Results/Card/Content/NewSkirmish").get_global_rect().get_center())
	await scene_changed
	_bind_scene()
	_check(_main._runtime == null and _main._clock == null and _main._pending_orders.is_empty()
			and not _main._preparations.runtime_setup().has("telephone")
			and _main._preparations.runtime_setup().thermostat_rooms.is_empty()
			and _hud.get_node("PreparationControls").visible and not _hud.get_node("Results").visible,
			"New skirmish reloads the normal preparation scene without old state")


func _choose_action(action: StringName) -> void:
	var choices: OptionButton = _hud.get_node("Interventions/Action")
	for index in choices.item_count:
		if choices.get_item_metadata(index) == action:
			await _click_control("Interventions/Action")
			var popup := choices.get_popup()
			if not _check(popup.visible, "dropdown opens for " + action):
				return
			# The default popup has equally sized text rows and no separators.
			var offset := Vector2(popup.size.x / 2.0,
					popup.size.y * (index + 0.5) / choices.item_count)
			await _click(Vector2(popup.position) + offset)
			if _check(not popup.visible and choices.get_selected_metadata() == action,
					"dropdown selects " + action):
				await _click_control("Interventions/Confirm")
			return
	_check(false, "missing action: " + action)


func _pick_room(room: StringName) -> void:
	await _click(root.get_camera_3d().unproject_position(FLOOR_POINTS[room]))


func _click_control(path: NodePath) -> void:
	await _click(_hud.get_node(path).get_global_rect().get_center())


func _click(position: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	root.push_input(motion, true)
	_mouse_button(position, true)
	await process_frame
	_main._process(0.0)
	_mouse_button(position, false)
	await physics_frame
	await physics_frame
	await process_frame
	_main._process(0.0)
	await process_frame


func _click_at(position: Vector2) -> void:
	for pressed: bool in [true, false]:
		_mouse_button(position, pressed)


func _mouse_button(position: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	event.position = position
	event.global_position = position
	event.pressed = pressed
	root.push_input(event, true)


func _screenshot(label: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-51-%s.png" % label
	_check(root.get_texture().get_image().save_png(path) == OK, "saved " + path)


func _check(passed: bool, description: String) -> bool:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
	return passed
