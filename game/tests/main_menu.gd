extends SceneTree

const MENU := "Card/Menu/"
const SETTINGS := "Card/Settings/"
const HUD := "HouseHUD/"
const RESULTS := HUD + "Results/Card/Content/"
const Main = preload("res://main.gd")
const Preparations = preload("res://simulation/skirmish_preparations.gd")

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	create_timer(20.0).timeout.connect(func() -> void:
		push_error("Timed out waiting for a menu transition or Exit")
		quit(1))
	if not _check(change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene")) == OK,
			"configured startup scene loads"):
		quit(1)
		return
	await scene_changed
	await process_frame
	_check(current_scene.get_node(MENU + "Title").text == "The Producer", "working title at startup")
	_check(root.get_camera_3d() == null, "no skirmish is loaded behind the menu")
	var load_game: Button = current_scene.get_node(MENU + "LoadGame")
	_check(load_game.disabled and "unavailable" in load_game.text, "Load Game is visibly unavailable")
	await _capture("title")
	await _click(MENU + "LoadGame")
	_check(current_scene.has_node(MENU + "NewGame"), "clicking disabled Load Game leaves the menu open")
	await _click(MENU + "OpenSettings")
	_check(not load_game.is_visible_in_tree() and current_scene.get_node("Card/Settings").visible,
			"settings replace the title actions")
	await _click(SETTINGS + "Mute")
	await _click(SETTINGS + "ReduceFlashes")
	await _capture("settings")
	await _click(SETTINGS + "Back")
	_check(root.gui_get_focus_owner() == current_scene.get_node(MENU + "OpenSettings"),
			"Back returns keyboard focus to Settings")
	await _click(MENU + "NewGame")
	var first := current_scene as Main
	if not _check(first != null, "New Game opens the authored skirmish"):
		quit(1)
		return
	_check_clean_briefing(first)
	var dollhouse := first.get_node("Dollhouse")
	var options: PopupMenu = first.get_node(HUD + "EffectOptions")
	_check(dollhouse._effect_audio_muted and dollhouse._flashes_reduced
			and options.is_item_checked(0) and options.is_item_checked(1),
			"title settings apply to both the live effects and the F6 menu")
	await _capture("briefing")
	await _click(HUD + "Briefing/Center/Card/Content/Continue")
	_check(first._preparations.set_prepared(&"thermostat", &"parlor", true),
			"seed a nonempty preparation to check that New Game clears it")
	await _click(HUD + "PreparationControls/StartPaused")
	_check(first._runtime != null and first._paused and not first.get_node(RESULTS + "MainMenu").is_visible_in_tree(),
			"paused active play has no immediate Main Menu action")
	await _click(HUD + "TimeControls/Abandon")
	var dialog: ConfirmationDialog = first.get_node(HUD + "AbandonConfirmation")
	_check(dialog.visible and not first._showing_results, "Abandon asks before ending active play")
	await _capture("confirm-abandon")
	# Use the dialog's button signals so this works with both embedded and native windows.
	dialog.get_cancel_button().pressed.emit()
	await process_frame
	_check(not dialog.visible and not first._showing_results, "Cancel preserves active play")
	await _click(HUD + "TimeControls/Abandon")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	_check(first.get_node(RESULTS + "Outcome").text == "Skirmish abandoned", "confirmed abandonment shows results")
	await _capture("results")
	await _click(RESULTS + "NewSkirmish")
	_check(not is_instance_valid(first), "restart releases the previous scenario")
	_check_clean_briefing(current_scene as Main)
	await _click(HUD + "Briefing/Center/Card/Content/Continue")
	_check(current_scene._preparations.set_prepared(&"bulb", &"study", true),
			"the restarted run has distinct equipment to discard on return to menu")
	await _click(HUD + "PreparationControls/StartPaused")
	await _click(HUD + "TimeControls/Abandon")
	dialog = current_scene.get_node(HUD + "AbandonConfirmation")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	var restarted := current_scene
	await _click(RESULTS + "MainMenu")
	_check(not is_instance_valid(restarted), "return to menu releases the previous scenario")
	await _click(MENU + "OpenSettings")
	_check(current_scene.get_node(SETTINGS + "Mute").button_pressed
			and current_scene.get_node(SETTINGS + "ReduceFlashes").button_pressed,
			"effect preferences survive return to the title screen")
	await _click(SETTINGS + "Back")
	await _click(MENU + "NewGame")
	_check_clean_briefing(current_scene as Main)
	if _failures > 0:
		quit(1)
		return
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	await process_frame
	print("PASS: title, disabled loading, shared effects, confirmed abandon and clean restart/New Game; clicking Exit")
	await _click(MENU + "Exit")


func _check_clean_briefing(main: Main) -> void:
	_check(main != null and main.get_node(HUD + "Briefing").visible
			and main._runtime == null and main._pending_orders.is_empty()
			and not main._showing_results
			and main._preparations.runtime_setup() == Preparations.new().runtime_setup(),
			"briefing opens with no equipment, orders, runtime or outcome")


func _click(path: NodePath) -> void:
	var button: BaseButton = current_scene.get_node(path)
	var position := button.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.global_position = position
		event.pressed = pressed
		root.push_input(event, true)
	if current_scene == null:
		await scene_changed
	await process_frame


func _capture(label: String) -> void:
	if "--screenshots" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := "res://.godot/issue-205-%s.png" % label
		_check(root.get_texture().get_image().save_png(path) == OK, "captured " + path)


func _check(passed: bool, description: String) -> bool:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
	return passed
