extends SceneTree
## Compare player-selected loadouts in the configured main scene.

const Main = preload("res://main.gd")
const House = preload("res://simulation/house_layout.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const PARLOR := &"parlor"
const STUDY := &"study"
const PARLOR_FLOOR := Vector3(-0.55, 0, 1.4)
const STUDY_FLOOR := Vector3(0.5, 0, 0)
const BULB_HEIGHT := preload("res://world/dollhouse.gd").BULB_HEIGHT
const PARLOR_BULB := Vector3(-2.5, BULB_HEIGHT, 1)
const STUDY_BULB := Vector3(3.5, BULB_HEIGHT, 1)
const PARLOR_PHONE := Vector3(-2.10, 0.57, -0.81)
const PARLOR_THERMOSTAT := Vector3(-4.86, 1.32, 2)
const PARLOR_BOARD := Vector3(-1.5, 0.004, 0)
const STEP := Main.TICK_USEC / 1_000_000.0

var _main: Main
var _hud: CanvasLayer
var _world: Node3D
var _action: OptionButton
var _caption: Label
var _failures := 0
var _cast_size := 4 if "--rowan-house-four" in OS.get_cmdline_user_args() else 2


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _load_skirmish()
	await _check_phone_loadout()
	_main.free()
	await _load_skirmish()
	await _check_bulb_loadout()
	_main.free()
	await _load_skirmish()
	await _check_whole_house()
	_main.free()
	if _failures == 0:
		print("PASS: %d-person setup, physical targets, stair traversal, queued effects and nightly placement" % _cast_size)
	quit(0 if _failures == 0 else 1)


func _load_skirmish() -> void:
	var scene := preload("res://main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	_main.set_process(false)
	_main._scenario_seed = 21
	_hud = _main.get_node("HouseHUD")
	_world = _main.get_node("Dollhouse")
	_action = _hud.get_node("Interventions/Action")
	_caption = _hud.get_node("Caption")
	await physics_frame
	await process_frame
	await _click_control("Briefing/Center/Card/Content/Continue")
	_check(_main._preparations.runtime_setup() == {
		"thermostat_rooms": [], "creaky_cells": [], "bulb_cells": [],
	}, "fresh skirmish installs nothing")
	_check(_main._runtime == null and _main._clock == null
			and not _hud.get_node("TimeControls").visible and _world._contestant_markers.is_empty(),
			"preparation has no active contestants or live clock")


func _check_phone_loadout() -> void:
	var dossiers: MenuButton = _hud.get_node("PreparationControls/Cast")
	var card: Control = _hud.get_node("DossierPanel")
	_check(dossiers.get_popup().item_count == _cast_size, "all authored dossiers are offered before arrival")
	dossiers.get_popup().index_pressed.emit(0)
	await process_frame
	_check(card.visible and card.get_node("Card/Name").text == "Mara Ellis"
			and "Bookshop clerk" in card.get_node("Card/Biography").text,
			"the same authored research card opens during setup")
	await _screenshot("dossier")
	await _click_control("DossierPanel/Card/Close")
	await _pick_world(Vector3(-1.5, 0, -4))
	_check(not _action.visible, "a room pick offers no installation shortcut")
	_main._confirm_action(&"phone")
	_check(not _main._preparations.set_prepared(&"phone", STUDY, true)
			and not _main._preparations.set_prepared(&"floorboards", &"outdoors", true)
			and not _main._preparations.runtime_setup().has("telephone"),
			"invalid placements cannot create a second phone or an off-house board")

	_choose_preparation(&"phone")
	await _pick_world(PARLOR_PHONE)
	_check(_main._preparations.is_prepared(&"phone", PARLOR), "targeting the real phone prepares it")
	_choose_preparation(&"thermostat")
	await _pick_world(PARLOR_THERMOSTAT)
	_check(_main._preparations.is_prepared(&"thermostat", PARLOR), "targeting the wall control prepares it")
	_choose_preparation(&"bulb")
	await _pick_world(PARLOR_FLOOR)
	_check(_main._targeted_preparation == &"bulb" and not _main._preparations.is_prepared(&"bulb", PARLOR),
			"the armed preparation rejects an ordinary floor pick")
	await _pick_world(PARLOR_PHONE)
	_check(_main._targeted_preparation == &"bulb" and not _main._preparations.is_prepared(&"bulb", PARLOR),
			"another fixture cannot be targeted as a bulb")
	await _pick_world(PARLOR_BULB)
	_check(_main._targeted_preparation == &"" and _main._preparations.is_prepared(&"bulb", PARLOR),
			"only a click on the eligible fixture prepares it")
	_choose_preparation(&"bulb")
	await _pick_world(PARLOR_BULB)
	_check(not _main._preparations.is_prepared(&"bulb", PARLOR), "target the same fixture to remove its preparation")
	_main._process(STEP * 120)
	_check(_main._runtime == null and _main._clock == null and _world._contestant_markers.is_empty()
			and _caption.text.is_empty() and _main._pending_orders.is_empty(),
			"setup edits and elapsed time do not run the simulation or queue live orders")
	await _screenshot("phone-setup")

	await _start()
	await _pick_world(PARLOR_FLOOR)
	_check(_actions() == [&"hot", &"cold", &"comfortable", &"ring"],
			"only the installed phone and configured thermostat are available")
	await _apply(&"ring")
	_main._process(STEP)
	_check(_world.get_node("RingCue").visible and _caption.text == "Ring"
			and not _world.get_node("BulbFlash").visible
			and _main._runtime.attended_speech_history().is_empty(),
			"the focused mic captures the prepared ring, with no pop or phone transcript")
	await _screenshot("phone-live")


func _check_bulb_loadout() -> void:
	_choose_preparation(&"floorboards")
	await _pick_world(PARLOR_BOARD)
	_choose_preparation(&"bulb")
	await _screenshot("bulb-targeting")
	await _pick_world(STUDY_BULB)
	await _screenshot("bulb-setup")
	await _start()
	await _pick_world(PARLOR_FLOOR)
	_check(_actions().is_empty(), "Parlor has only passive boards and no live orders")
	_main._confirm_action(&"ring")
	_main._confirm_action(&"thermostat")
	_check(_main._pending_orders.is_empty(), "unprepared and setup-only actions cannot be ordered")
	var creak := false
	for i in 120:
		_main._process(STEP)
		if "Creak" in _caption.text:
			creak = true
			break
	_check(creak, "ordinary footfall over the selected Parlor boards produces a captured creak")
	await _pick_world(STUDY_FLOOR)
	_check(_actions() == [&"pop_bulb"], "Study exposes only its prepared bulb")
	await _apply(&"pop_bulb")
	_main._process(STEP)
	_check(_world.get_node("BulbFlash").visible and _world.get_node("PopCue").visible
			and "Sharp pop" in _caption.text.split("\n") and not _world.get_node("RingCue").visible
			and _world._dimmed_rooms == [STUDY] and _actions().is_empty(),
			"the selected Study bulb flashes, pops, dims only Study, and is spent")
	await _screenshot("bulb-live")
	var pop_audio: AudioStreamPlayer = _world.get_node("PopAudio")
	if pop_audio.playing:
		await pop_audio.finished
		await process_frame


func _start() -> void:
	await _click_control("PreparationControls/Start")
	if _main._runtime == null:
		_check(false, "start button did not activate skirmish")
		quit(1)
		return
	_check(_main._clock.current_tick() == 0 and _world._contestant_markers.size() == _cast_size
			and not _hud.get_node("PreparationControls").visible
			and _hud.get_node("TimeControls").visible and _hud.get_node("Footer/Room").text == "Mic off",
			"start commits at tick zero, activates the cast and leaves mic focus deliberate")


func _check_whole_house() -> void:
	var dining_light := Vector3i(-3, 0, -5)
	var lamp := Vector3i(-5, 1, -2)
	var thermostat := Vector3i(0, 1, -4)
	var landing := Vector3i(4, 1, -3)
	var tread_position: Vector3 = _world._stair_position(House.STAIRS[0][0], House.STAIRS[0][1],
			House.STAIR_CREAK_PROGRESS)
	_choose_preparation(&"floorboards")
	await _screenshot("stair-target")
	await _pick_world(tread_position)
	_check(_main._preparations.is_prepared_at(&"floorboards", House.STAIR_CREAK_CELL)
			and not House.is_walkable(House.STAIR_CREAK_CELL), "a real tread, separate from route cells, is prepared")
	_choose_preparation(&"bulb")
	await _pick_world(_world._bulb_position(dining_light))
	_choose_preparation(&"bulb")
	_main._show_floor(1)
	await _screenshot("upper-targets")
	await _pick_world(_world._bulb_position(lamp))
	_choose_preparation(&"thermostat")
	await _pick_world(_world._cell_center(thermostat) + Vector3(-0.36, 1.32, 0))
	_choose_preparation(&"phone")
	await _pick_world(_world._cell_center(landing))
	_check(_main._targeted_preparation == &"phone"
			and not _main._preparations.runtime_setup().has("telephone"),
			"an upstairs landing cannot become a second phone location")
	_main._cancel_spatial_selection()
	_check(_main._targeted_preparation == &"", "cancel clears targeting without installing anything")
	var setup := _main._preparations.runtime_setup()
	_check(setup.bulb_cells == [dining_light, lamp] and setup.thermostat_rooms == [&"landing"],
			"the world picks select both bulbs and the landing wall control: %s" % setup)

	# Give the fixture enough ordinary ticks for both directions before the
	# nightly boundary; no extra capabilities or time paths in the player build.
	var timing: Dictionary = _main._scenario.timing
	timing.start_second = timing.nightly_checkpoint_second - timing.calendar_seconds_per_tick * 10
	await _click_control("PreparationControls/StartPaused")
	var runtime := _main._runtime
	var mara: Dictionary = runtime._actors[&"test_a"]
	var lower: Vector3i = House.STAIRS[0][0]
	var upper: Vector3i = House.STAIRS[0][1]
	mara.cell = lower
	mara.route.assign([upper, lower])
	_main._show_camera_snapshot()
	_main._select_target(&"bedroom", &"bulb", _world._bulb_position(lamp))
	_main._confirm_action(&"pop_bulb")
	_main._confirm_action(&"pop_bulb")
	_main._select_target(&"landing", &"thermostat", _world._cell_center(thermostat))
	_main._confirm_action(&"cold")
	_main._process(STEP)
	_check(runtime.bulb_status(&"bedroom") == Runtime.Bulb.READY
			and _main._pending_orders.size() == 3 and mara.cell == lower, "pause holds orders and traversal")
	_main._select_target(&"bedroom", &"bulb", _world._bulb_position(lamp))
	_hud.set_paused(false)
	_main._process(STEP)
	_check(runtime.bulb_status(&"bedroom") == Runtime.Bulb.SPENT
			and runtime.bulb_status(&"dining") == Runtime.Bulb.READY
			and runtime.thermostat_setting(&"landing") == Runtime.Temperature.COLD,
			"orders affect only the selected zone and fixture (Bedroom %s; Dining %s; Landing %s)" % [
				runtime.bulb_status(&"bedroom"), runtime.bulb_status(&"dining"),
				runtime.thermostat_setting(&"landing")])
	var flash: Node3D = _world.get_node("BulbFlash")
	_check(flash.visible and flash.position.is_equal_approx(_world._bulb_position(lamp)),
			"the flash uses the bedside lamp position (visible %s; position %s; floor %s)" % [
				flash.visible, flash.position, _world._displayed_floor])
	await _screenshot("upper-lamp-pop")
	# The stair mic was not selected at ascent. The traverser still heard it.
	_check(mara.cell == upper and _remembered(mara, Runtime.Cue.FLOORBOARD_CREAK, House.STAIR_CREAK_CELL),
			"the actual ascending participant perceives the tread before reaching the landing")
	_main._process(STEP * 0.65)
	_check(not "Creak" in _caption.text, "the Bedroom mic gets no stair creak")
	_main._show_floor(0)
	_main._select_target(&"stair_hall", &"stairs", tread_position)
	_main._process(STEP * 0.35)
	_check(mara.cell == lower and not "Creak" in _caption.text, "descent starts silently before the prepared tread")
	_main._process(STEP * (1.0 - House.STAIR_CREAK_PROGRESS + 0.005))
	var marker: Node3D = _world._contestant_markers[&"test_a"].get_node("PickBody")
	_check("Creak" in _caption.text and marker.global_position.distance_to(tread_position) < 0.05,
			"the focused creak cue coincides with the traverser at the prepared tread")
	_check(not _world._sound_labels.has(&"floorboard_creak"), "the room mic provides no pinpoint creak marker")
	await _screenshot("stair-crossing")

	mara.cell = Vector3i(-2, 0, -3)
	mara.route.clear()
	_main._select_target(&"dining", &"bulb", _world._bulb_position(dining_light))
	_main._confirm_action(&"pop_bulb")
	_main._process(STEP)
	_check(flash.visible and flash.position.is_equal_approx(_world._bulb_position(dining_light))
			and _remembered(mara, Runtime.Cue.BULB_POP, dining_light),
			"a ceiling fixture above solid furniture keeps its exact flash and perceived source")

	_main._process(STEP * 10)
	_check(_main._checkpoint_open, "ordinary scheduler reaches the nightly checkpoint")
	for actor: Dictionary in runtime._actors.values():
		if actor.cell == landing:
			actor.cell += Vector3i.FORWARD
	_main._show_camera_snapshot()
	await _click_control("RoundCheckpoint/Center/Card/Content/Continue")
	var floor_point := Vector3(-2.8, 0.89, -5.5)
	_check(_world._portable_candidate(_world.screen_anchor(floor_point)).get("valid", false),
			"the dining tabletop supports a grounded doll")
	await _drag_doll(tread_position)
	_check(_main._doll_proposal.is_empty(), "dragging onto the flight commits no candidate")
	_main._show_floor(1)
	await physics_frame
	_check(_world._portable_candidate(_world.screen_anchor(Vector3(0.65, 4.205, 3.15))).get("valid", false),
			"the clear part of the Reading Room desk supports a doll beside the lamp")
	await _drag_doll(_world._cell_center(upper))
	_check(_main._doll_proposal.is_empty(), "the upper stair access stays clear")
	await _drag_doll(_world._cell_center(landing))
	_check(_main._doll_proposal.get("cell") == landing and runtime.can_stage_doll(),
			"the side of the upper landing stages a pending proposal without spending the slot")
	await _screenshot("landing-proposal")
	_main._confirm_nightly_preparation(&"doll")
	_main._confirm_nightly_preparation(&"doll")
	mara.cell = landing + Vector3i.FORWARD
	mara.route.clear()
	_main._process(STEP)
	_check(not runtime.can_stage_doll() and _remembered(mara, Runtime.Cue.DOLL_SEEN, landing),
			"ordinary play discovers the actual committed landing prop")
	_main._process(STEP * 75)
	var staged: Node3D = _world.get_node_or_null("Floor1/StagedDoll")
	_check(_main._preparation_end_second == 0 and staged != null
			and staged.position.distance_to(_world._cell_center(landing)) < 0.01
			and runtime.bulb_status(&"bedroom") == Runtime.Bulb.SPENT
			and runtime.thermostat_setting(&"landing") == Runtime.Temperature.COLD,
			"the single prop, spent bulb and thermostat state persist through the one-hour window")
	await _screenshot("landing-committed")


func _remembered(actor: Dictionary, cue: Runtime.Cue, cell: Vector3i) -> bool:
	return actor.memory.any(func(entry: Dictionary) -> bool:
		return entry.cue == cue and entry.cell == cell)


func _drag_doll(position: Vector3) -> void:
	var button: Button = _hud.get_node("NightlyPreparation/Content/Doll")
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = button.get_global_rect().get_center()
	root.push_input(press, true)
	var point := _world.screen_anchor(position) as Vector2
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	await physics_frame
	await physics_frame
	var release := InputEventMouseButton.new()
	release.button_index = MOUSE_BUTTON_LEFT
	release.position = point
	root.push_input(release, true)
	await physics_frame
	await physics_frame
	await process_frame


func _actions() -> Array[StringName]:
	var actions: Array[StringName] = []
	if _action.visible:
		for index in _action.item_count:
			actions.append(_action.get_item_metadata(index))
	return actions


func _choose_preparation(effect: StringName) -> void:
	var gear: PopupMenu = _hud.get_node("PreparationControls/Fixtures").get_popup()
	for index in gear.item_count:
		if gear.get_item_metadata(index) == effect:
			gear.index_pressed.emit(index)
			return
	_check(false, "requested preparation is offered: " + effect)


func _apply(action: StringName) -> void:
	var index := _actions().find(action)
	_check(index >= 0, "requested action is offered: " + action)
	if index >= 0:
		_action.get_popup().index_pressed.emit(index)
		await _click_control("Interventions/Confirm")


func _pick_world(position: Vector3) -> void:
	await _click(root.get_camera_3d().unproject_position(position))


func _click_control(path: NodePath) -> void:
	await _click(_hud.get_node(path).get_global_rect().get_center())


func _click(position: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)
	await physics_frame
	await physics_frame
	await process_frame


func _screenshot(label: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	# Manual stepping freezes _process; refresh the anchor after layout settles.
	await physics_frame
	await physics_frame
	await process_frame
	_main._process(0.0)
	RenderingServer.force_draw(false)
	var path := "res://.godot/issue-253-%d-%s.png" % [_cast_size, label]
	_check(root.get_texture().get_image().save_png(path) == OK, "saved screenshot " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
