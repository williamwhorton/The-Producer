extends SceneTree
## Compare player-selected loadouts in the configured main scene.

const Main = preload("res://main.gd")
const PARLOR := &"parlor"
const STUDY := &"study"
const PARLOR_FLOOR := Vector3(-0.55, 0, 1.4)
const STUDY_FLOOR := Vector3(0.5, 0, 0)
const BULB_HEIGHT := preload("res://world/dollhouse.gd").BULB_HEIGHT
const PARLOR_BULB := Vector3(-2.5, BULB_HEIGHT, 1)
const STUDY_BULB := Vector3(3.5, BULB_HEIGHT, 1)
const STEP := Main.TICK_USEC / 1_000_000.0

var _main: Main
var _hud: CanvasLayer
var _world: Node3D
var _action: OptionButton
var _caption: Label
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _load_skirmish()
	await _check_phone_loadout()
	_main.free()
	await _load_skirmish()
	await _check_bulb_loadout()
	if _failures == 0:
		print("PASS: frozen setup, dossier, invalid placements, removal, start and distinct live effects")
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
	_check(dossiers.get_popup().item_count == 2, "both authored dossiers are offered before arrival")
	dossiers.get_popup().index_pressed.emit(0)
	await process_frame
	_check(card.visible and card.get_node("Card/Name").text == "Mara Ellis"
			and "Bookshop clerk" in card.get_node("Card/Biography").text,
			"the same authored research card opens during setup")
	await _screenshot("dossier")
	await _click_control("DossierPanel/Card/Close")
	await _pick_world(Vector3(-1.5, 0, -4))
	_check(not _action.visible and "No preparation sites" in _hud.get_node("Interventions/Devices").text,
			"an ineligible room offers no installation")
	_main._confirm_action(&"phone")
	_check(not _main._preparations.set_prepared(&"phone", STUDY, true)
			and not _main._preparations.set_prepared(&"floorboards", &"outdoors", true)
			and not _main._preparations.runtime_setup().has("telephone"),
			"invalid placements cannot create a second phone or an off-house board")

	await _pick_world(Vector3(-2.10, 0.57, -0.81))
	_check(_main._selected_target == &"phone" and _actions() == [&"phone"],
			"the physical telephone offers only its own preparation")
	await _apply(&"phone")
	await _pick_world(PARLOR_FLOOR)
	await _apply(&"thermostat")
	_check(&"bulb" not in _actions(), "a floor context cannot install a bulb")
	await _click_control("PreparationControls/Bulb")
	await _pick_world(PARLOR_FLOOR)
	_check(_main._targeting_bulb and not _main._preparations.is_prepared(&"bulb", PARLOR),
			"the armed preparation rejects an ordinary floor pick")
	await _pick_world(Vector3(-2.10, 0.57, -0.81))
	_check(_main._targeting_bulb and not _main._preparations.is_prepared(&"bulb", PARLOR),
			"another fixture cannot be targeted as a bulb")
	await _pick_world(PARLOR_BULB)
	_check(not _main._targeting_bulb and _main._preparations.is_prepared(&"bulb", PARLOR),
			"only a click on the eligible fixture prepares it")
	await _click_control("PreparationControls/Bulb")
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
	await _pick_world(PARLOR_FLOOR)
	await _apply(&"floorboards")
	await _click_control("PreparationControls/Bulb")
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


func _start() -> void:
	await _click_control("PreparationControls/Start")
	if _main._runtime == null:
		_check(false, "start button did not activate skirmish")
		quit(1)
		return
	_check(_main._clock.current_tick() == 0 and _world._contestant_markers.size() == 2
			and not _hud.get_node("PreparationControls").visible
			and _hud.get_node("TimeControls").visible and _hud.get_node("Footer/Room").text == "Mic off",
			"start commits at tick zero, activates the cast and leaves mic focus deliberate")


func _actions() -> Array[StringName]:
	var actions: Array[StringName] = []
	if _action.visible:
		for index in _action.item_count:
			actions.append(_action.get_item_metadata(index))
	return actions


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
	await process_frame
	_main._process(0.0)
	RenderingServer.force_draw(false)
	var path := "res://.godot/issue-149-%s.png" % label
	_check(root.get_texture().get_image().save_png(path) == OK, "saved screenshot " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
