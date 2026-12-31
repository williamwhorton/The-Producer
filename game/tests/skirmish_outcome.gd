extends SceneTree
## Exercise the authored skirmish through its ordinary controls and authoritative outcome.

const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const PreviewFixture = preload("res://tests/fixtures/preview_preparations.gd")
const STEP := Main.TICK_USEC / 1_000_000.0
const VICTORY_TICK := 34
const BRIEFING := "Briefing/Center/Card/Content/"
const NIGHTLY := "RoundCheckpoint/Center/Card/Content/"
const PREP := "NightlyPreparation/Content/"
# Exposed floor, clear of the Study participant's starting silhouette.
const FLOOR_POINTS := {&"parlor": Vector3(-0.55, 0, 1.4), &"study": Vector3(0.50, 0, 1.0)}

var _main: Main
var _hud: CanvasLayer
var _victory_ticks: Array[int] = []
var _late_ticket := 0
var _launch_seed: int
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://main.tscn")
	await scene_changed
	_bind_scene()
	_check_seed_arguments()
	await _check_briefing()
	_main._scenario.timing.nightly_checkpoint_second = 8 * 3600 + 40 * 48
	await _prepare_and_start()
	if _failures != 0:
		quit(1)
		return
	await _check_aftermath()
	await _new_skirmish()
	await _check_abandonment()
	await _new_skirmish()
	_main._scenario.timing.start_second = 23 * 3600
	_main._scenario.timing.nightly_checkpoint_second = 23 * 3600 + VICTORY_TICK * 48
	await _prepare_and_start("two-orders-night")
	await _advance_to_victory(false, VICTORY_TICK)
	_check(_hud.get_node("TimeControls/Calendar").text == "Day 1 · 23:27"
			and not _hud.get_node("RoundCheckpoint").visible
			and _hud.get_node("TimeControls/Results").visible,
			"victory on the exact nightly checkpoint tick offers results immediately")
	await _check_victory_results()
	await _new_skirmish()
	await _check_victory_during_preparation_hour()
	if _failures != 0:
		quit(1)
		return
	await _check_victory_results()
	await _new_skirmish()
	_check(_main.get_node("Dollhouse/Floor0").get_node_or_null("StagedDoll") == null,
			"restarting after victory clears the staged prop")
	await _enter_preparation()
	_main._scenario.timing.nightly_checkpoint_second = 8 * 3600 + 48
	await _click_control("PreparationControls/Start")
	_main._process(STEP)
	await _click_control(NIGHTLY + "Continue")
	_check(_hud.get_node(PREP + "Doll").visible and _main._runtime.can_stage_doll(),
			"the first night of a new skirmish offers the doll again")
	if _failures == 0:
		print("PASS: authored briefing and dossiers; seed 21 wins at tick 34 with five orders, remains active at tick 80 without equipment; aftermath, abandonment and clean restart")
	quit(0 if _failures == 0 else 1)


func _bind_scene() -> void:
	_main = current_scene
	_main.set_process(false)
	_hud = _main.get_node("HouseHUD")
	_launch_seed = _main._scenario_seed
	# Keep the exact route available when this fixture is invoked without an override.
	if "--scenario-seed=21" not in OS.get_cmdline_user_args():
		_main._scenario_seed = PreviewFixture.SEED


func _check_seed_arguments() -> void:
	_check(Main._read_launch_seed(["--scenario-seed=9007199254740993"]) == 9007199254740993
			and Main._read_launch_seed(["--scenario-seed=-42"]) == -42,
			"explicit decimal seeds reach the scheduler without floating-point conversion")
	for args: PackedStringArray in [
		["--scenario-seed"], ["--scenario-seed=bad"], ["--scenario-seed=9223372036854775808"],
		["--scenario-seed=21", "--scenario-seed=22"],
	]:
		_check(Main._read_launch_seed(args) == null, "invalid or duplicate overrides fail explicitly")


func _check_briefing() -> void:
	_check(_hud.get_node("Briefing").visible and not _hud.get_node("PreparationControls/Start").visible
			and _hud.get_node(BRIEFING + "Title").text == "The Rowan House Study"
			and "paid residential study" in _hud.get_node(BRIEFING + "Premise").text
			and "consented to room cameras and microphones" in _hud.get_node(BRIEFING + "Premise").text
			and "permanent haunting" in _hud.get_node(BRIEFING + "Objective").text
			and _hud.get_node(BRIEFING + "Seed").text == "Scenario seed: %d" % _launch_seed,
			"the first screen gives the study cover, objective and exact run seed")
	await _screenshot("briefing", 49)
	var dossiers: MenuButton = _hud.get_node("PreparationControls/Cast")
	var popup := dossiers.get_popup()
	_check(popup.item_count == 2, "two participants are available before preparation")
	for index in 2:
		await _click_control("PreparationControls/Cast")
		_check(popup.visible, "participant dossier menu opens")
		await _click(Vector2(popup.position) + Vector2(popup.size.x * 0.5, popup.size.y * (index + 0.5) / 2))
		_check(_hud.get_node("DossierPanel").visible
				and _hud.get_node("DossierPanel/Card/Name").text == ["Mara Ellis", "Daniel Shaw"][index]
				and "Joined" in _hud.get_node("DossierPanel/Card/Biography").text,
				"study participants have authored names and reasons for joining")
		await _screenshot("dossier-%d" % index, 49)
		await _click_control("DossierPanel/Card/Close")
	_check(_main._runtime == null and _main._clock == null, "briefing and dossier inspection never start time")


func _enter_preparation() -> void:
	await _click_control(BRIEFING + "Continue")
	_check(not _hud.get_node("Briefing").visible and _hud.get_node("PreparationControls/Start").visible
			and _main._clock == null, "continue exposes untimed preparation")


func _prepare_and_start(queue_capture := "two-orders") -> void:
	await _enter_preparation()
	var fixtures: PopupMenu = _hud.get_node("PreparationControls/Fixtures").get_popup()
	var world := _main.get_node("Dollhouse")
	for room: StringName in FLOOR_POINTS:
		for index in fixtures.item_count:
			var effect: StringName = fixtures.get_item_metadata(index)
			var cell: Variant = Main.SkirmishPreparations.site_in_room(effect, room)
			if cell == null:
				continue
			var point: Vector3 = world._cell_center(cell)
			match effect:
				&"bulb":
					point = world._bulb_position(cell)
				&"floorboards":
					point.y += 0.004
				&"thermostat":
					point += Vector3(Main.House.THERMOSTAT_WALLS[cell] * 0.36, 1.32, 0)
				&"phone":
					point += Main.House.PHONE_OFFSET + Vector3.UP * 0.57
			fixtures.index_pressed.emit(index)
			await _click(world.screen_anchor(point))
		await _pick_room(room)
		for action: StringName in [&"thermostat", &"floorboards"]:
			await _choose_action(action)
		if room == &"parlor":
			await _choose_action(&"phone")
		await _click_control("PreparationControls/Bulb")
		var bulb := Vector3(-2.5 if room == &"parlor" else 3.5,
				preload("res://world/dollhouse.gd").BULB_HEIGHT, 1.0)
		var point := root.get_camera_3d().unproject_position(bulb)
		if room == &"parlor":
			for notch in 20:
				var wheel := InputEventMouseButton.new()
				wheel.button_index = MOUSE_BUTTON_WHEEL_UP
				wheel.pressed = true
				wheel.position = point
				root.push_input(wheel, true)
		await _click(point)
		await _click_control("Overview")
	await _click_control("PreparationControls/StartPaused")
	if not _main._runtime:
		_check(false, "Start paused did not create the runtime")
		quit(1)
		return
	_check(_main._clock._initial_seed() == PreviewFixture.SEED, "the runtime uses the requested seed")
	var markers: Dictionary = _main.get_node("Dollhouse")._contestant_markers
	_check(markers[&"test_a"].get_node("Identity").text == "Mara Ellis"
			and markers[&"test_b"].get_node("Identity").text == "Daniel Shaw",
			"camera markers use authored names")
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
	await _screenshot(queue_capture)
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
			"Start paused keeps all five initial orders pending without racing the first tick: %s"
			% _main._pending_orders)
	await _click_control("TimeControls/Pause")


func _advance_to_victory(check_pending_on_crossing: bool, final_tick := VICTORY_TICK + 3) -> void:
	_victory_ticks.clear()
	_main._runtime.haunting_established.connect(func() -> void:
		_victory_ticks.append(_main._clock.current_tick()))
	# Queue a new order from an earlier event on the crossing tick. It belongs
	# to the following tick, even if both ticks resolve in a single advance call.
	if check_pending_on_crossing:
		_main._clock.schedule_autonomous(VICTORY_TICK, func() -> void:
			_late_ticket = _main._runtime.queue_temperature(&"study", Runtime.Temperature.COLD))
	for tick in range(1, VICTORY_TICK):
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
	_check(_main._runtime.camera_snapshot().get("apparitions", []).is_empty(),
			"temporary manifestation gives the cameras no apparition")
	_main._process(STEP * 4)
	if check_pending_on_crossing:
		_check(_late_ticket > 0 and _main._runtime.thermostat_setting(&"study") == Runtime.Temperature.HOT,
				"an order queued during the crossing tick does not execute on the following tick")
	_check(_victory_ticks == [VICTORY_TICK] and _main._clock.current_tick() == final_tick
			and _main._runtime.outcome() == Runtime.Outcome.VICTORY,
			"victory latches on the exact residency tick inside a multi-tick frame")


func _check_aftermath() -> void:
	await _click_control("TimeControls/Abandon")
	var dialog: ConfirmationDialog = _hud.get_node("AbandonConfirmation")
	_check(dialog.visible, "abandonment asks for confirmation")
	await _advance_to_victory(true)
	_check(not dialog.visible and not _main._runtime.abandon()
			and not _hud.get_node("RoundCheckpoint").visible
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
	var attended := runtime.attended_speech_history()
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
				return key in ["contestant_id", "source", "tick", "location", "activity", "facing", "gesture"]),
				"aftermath camera still exposes only authorized physical evidence")
	_check(actor_changed and heard_knock and runtime._emergence._room_energy.study > energy
			and _victory_ticks == [VICTORY_TICK] and runtime.camera_snapshot().get("apparitions", []).is_empty(),
			"resumed aftermath advances existing participant and ghost behavior without retriggering victory")
	_check(runtime.attended_speech_history() == attended
			and not _hud.get_node("Caption").text.contains("Haunting"),
			"no automatic record or extra surveillance evidence from the outcome")
	await _check_victory_results()


func _check_victory_during_preparation_hour() -> void:
	_main._scenario.timing.start_second = 23 * 3600
	_main._scenario.timing.nightly_checkpoint_second = 23 * 3600 + 12 * 48
	await _prepare_and_start("two-orders-window")
	_victory_ticks.clear()
	_main._runtime.haunting_established.connect(func() -> void:
		_victory_ticks.append(_main._clock.current_tick()))
	_main._process(STEP * 50)
	_check(_main._clock.current_tick() == 12 and _hud.get_node("RoundCheckpoint").visible,
			"the established victory route can reach the checkpoint before winning")
	await _click_control(NIGHTLY + "Continue")
	var doll: Button = _hud.get_node(PREP + "Doll")
	_mouse_button(doll.get_global_rect().get_center(), true)
	var tabletop := root.get_camera_3d().unproject_position(Vector3(-2.72, 0.445, -0.75))
	var motion := InputEventMouseMotion.new()
	motion.position = tabletop
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	_mouse_button(tabletop, false)
	await physics_frame
	await physics_frame
	_check(not _main._doll_proposal.is_empty(), "tabletop drop is proposed before the victory-window test")
	await _click_control(PREP + "Resume")
	_hud.get_node("TimeControls/Speed").get_popup().index_pressed.emit(3)
	_main._process(STEP * 6.25)
	_check(_victory_ticks == [VICTORY_TICK] and _main._runtime.outcome() == Runtime.Outcome.VICTORY
			and _main._preparation_end_second == 0
			and "VICTORY" in _hud.get_node("Heading/Subtitle").text
			and _hud.get_node("TimeControls/Results").visible
			and not _hud.get_node("RoundCheckpoint").visible,
			"actual residency ends preparation immediately, before the one-hour window expires")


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
	await _enter_preparation()
	await _click_control("PreparationControls/Start")
	await _click_control("TimeControls/Pause")
	await _click_control("TimeControls/Abandon")
	var dialog: ConfirmationDialog = _hud.get_node("AbandonConfirmation")
	await _screenshot("confirmation")
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	_check(not dialog.visible and _main._runtime.outcome() == Runtime.Outcome.ACTIVE
			and _main._clock.current_tick() == 0,
			"cancel leaves paused skirmish active")
	await _click_control("TimeControls/Pause")
	var saw_reading := false
	for tick in range(1, 81):
		_main._process(STEP)
		for actor: Dictionary in _main._runtime.camera_snapshot().contestants:
			saw_reading = saw_reading or actor.activity == &"reading"
	_check(saw_reading and not _main._runtime._emergence._can_manifest()
			and _main._runtime.outcome() == Runtime.Outcome.ACTIVE,
			"seed 21 without devices reaches ordinary reading and remains active without a ghost at tick 80")
	await _click_control("TimeControls/Pause")
	await _click_control("TimeControls/Abandon")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	_main._process(STEP * 50)
	_check(_main._runtime.outcome() == Runtime.Outcome.ABANDONED
			and _hud.get_node("Results/Card/Content/Outcome").text == "Skirmish abandoned"
			and _main._clock.current_tick() == 80,
			"explicit confirmation produces a distinct abandoned result and stops time")
	await _screenshot("abandoned")


func _new_skirmish() -> void:
	var old_launch_seed := _launch_seed
	_click_at(_hud.get_node("Results/Card/Content/NewSkirmish").get_global_rect().get_center())
	await scene_changed
	_bind_scene()
	_check(_main._runtime == null and _main._clock == null and _main._pending_orders.is_empty()
			and _main._preparations.runtime_setup() == {
				"thermostat_rooms": [], "creaky_cells": [], "bulb_cells": [],
			} and _hud.get_node("Briefing").visible and not _hud.get_node("Results").visible,
			"New skirmish returns to briefing with empty setup and without prior orders, runtime or outcome")
	if "--scenario-seed=21" in OS.get_cmdline_user_args():
		_check(_launch_seed == 21 and old_launch_seed == 21, "an explicit launch seed survives restart")
	else:
		_check(_launch_seed != old_launch_seed, "an ordinary restart draws a fresh seed")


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
	await _click(Vector2(10, 100))
	await _click(root.get_camera_3d().unproject_position(FLOOR_POINTS[room]))


func _click_control(path: NodePath) -> void:
	# Option selection and order counts can resize or reanchor these controls.
	# Let that layout settle before sampling the click position.
	_main._process(0.0)
	await process_frame
	await _click(_hud.get_node(path).get_global_rect().get_center())


func _click(position: Vector2) -> void:
	var motion := InputEventMouseMotion.new()
	motion.position = position
	motion.global_position = position
	root.push_input(motion, true)
	_mouse_button(position, true)
	await process_frame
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


func _screenshot(label: String, issue := 51) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-%d-%s.png" % [issue, label]
	_check(root.get_texture().get_image().save_png(path) == OK, "saved " + path)


func _check(passed: bool, description: String) -> bool:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
	return passed
