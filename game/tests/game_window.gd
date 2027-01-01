extends SceneTree

const WindowPolicy = preload("res://ui/game_window.gd")
const Main = preload("res://main.gd")
const HUD := "HouseHUD/"
const MENU := "Card/Menu/"
const BRIEFING := HUD + "Briefing/Center/Card/Content/"
const ROUND := HUD + "RoundCheckpoint/Center/Card/Content/"
const NIGHTLY := HUD + "NightlyPreparation/Content/"

var _failures := 0
var _bare_x11 := "--bare-x11" in OS.get_cmdline_user_args()


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_check(WindowPolicy.fit_minimum(Vector2i(1920, 1080)) == Vector2i(1248, 768),
			"ample desktop uses the preferred minimum")
	_check(WindowPolicy.fit_minimum(Vector2i(1024, 728)) == Vector2i(1024, 630),
			"narrow work area reduces both dimensions")
	_check(WindowPolicy.fit_minimum(Vector2i(1366, 680)) == Vector2i(1105, 680),
			"short work area reduces both dimensions")
	if DisplayServer.get_name() != "headless":
		create_timer(20.0).timeout.connect(func() -> void:
			push_error("Timed out waiting for the graphical window checks")
			quit(1))
		await _check_gui()
	if _failures == 0:
		print("PASS: game window sizing and small work-area fallback")
	quit(0 if _failures == 0 else 1)


func _check_gui() -> void:
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	await create_timer(0.6).timeout
	var screen := root.current_screen
	var work := DisplayServer.screen_get_usable_rect(screen)
	var minimum := DisplayServer.window_get_min_size()
	print("%s screen=%s work=%s dpi=%s scale=%s client=%s minimum=%s" % [
		DisplayServer.get_name(), DisplayServer.screen_get_size(screen), work,
		DisplayServer.screen_get_dpi(screen), DisplayServer.screen_get_scale(screen),
		DisplayServer.window_get_size(), minimum])
	_check(minimum == root.min_size and minimum.x > 64 and minimum.y > 64
			and minimum.x <= work.size.x and minimum.y <= work.size.y,
			"native backend reports the fitted window constraint")
	_check(root.content_scale_size == Vector2i(1040, 640), "logical canvas is unchanged")
	if _bare_x11:
		_check(DisplayServer.get_name() == "X11" and work.size == Vector2i(1024, 600),
				"the bare X11 fixture is a 1024×600 virtual screen")
		_check(minimum == Vector2i(975, 600) and work.encloses(Rect2i(
				root.get_position_with_decorations(), root.get_size_with_decorations())),
				"fallback fits the native window inside the small screen at startup")
	if work.size.x >= 1700 and work.size.y >= 960:
		_check(minimum == Vector2i(1248, 768), "ample desktop has the exact preferred constraint")
		root.size = Vector2i(1600, 900)
		await create_timer(0.3).timeout
		_check(DisplayServer.window_get_size() == Vector2i(1600, 900), "native window can grow")
	var undersized := Vector2i(640, 400).min(minimum / 2)
	if DisplayServer.get_name() == "X11" and not _bare_x11:
		# Send the resize to X11 directly to exercise the window manager's
		# native size hint, rather than only Godot's Window.size clamp.
		DisplayServer.window_set_size(undersized)
	else:
		root.size = undersized
	await create_timer(0.3).timeout
	print("Below-minimum resize: native=", DisplayServer.window_get_size())
	_check(_native_size_matches(minimum), "below-minimum resize stops at the native limit")
	await _capture("title")
	await _click_button(MENU + "OpenSettings")
	await _capture("settings")
	await _click_button("Card/Settings/Back")
	await _click_button(MENU + "NewGame")
	var main := current_scene as Main
	_check(main.get_node(BRIEFING + "Continue").is_visible_in_tree(), "New Game opens the briefing")
	await _capture("briefing")
	# Same off-grid checkpoint fixture as nightly_checkpoint.gd, without a
	# long live wait before inspecting the actual nightly screen.
	main._scenario.timing.start_second = 7190
	main._scenario.timing.nightly_checkpoint_second = 7200
	await _click_button(BRIEFING + "Continue")
	await _click_parlor_floor()
	_check(main._selected_room == &"parlor", "client coordinates pick the Parlor in setup")
	await _capture("setup")
	await _click_button(HUD + "PreparationControls/StartPaused")
	await _click_parlor_floor()
	_check(main._selected_room == &"parlor" and main._paused, "live click selects Parlor while paused")
	await _capture("live")
	await _check_dock(main, &"parlor", "minimum")

	# A bare Xvfb server has no window manager to perform maximize/restore.
	if not _bare_x11:
		await _check_maximize_restore(main, minimum)
	await _click_button(HUD + "TimeControls/Pause")
	await create_timer(0.5).timeout
	_check(main._checkpoint_open and main._paused, "resuming reaches the nightly pause")
	await _capture("checkpoint")
	await _click_button(ROUND + "Continue")
	await _capture("nightly")
	await _click_button(NIGHTLY + "Resume")
	await _click_button(HUD + "TimeControls/Abandon")
	var dialog: ConfirmationDialog = main.get_node(HUD + "AbandonConfirmation")
	_check(dialog.visible, "Abandon still opens its confirmation dialog")
	await _capture("confirm-abandon")
	dialog.get_ok_button().pressed.emit()
	await process_frame
	await _capture("results")
	await _click_button(HUD + "Results/Card/Content/MainMenu")
	_check(DisplayServer.window_get_min_size() == minimum
			and current_scene.get_node(MENU + "Exit").is_visible_in_tree(),
			"return to title keeps the native minimum and the Exit action")


func _check_maximize_restore(main: Main, minimum: Vector2i) -> void:
	root.mode = Window.MODE_MAXIMIZED
	await create_timer(0.6).timeout
	print("Maximized native client: ", DisplayServer.window_get_size())
	_check(root.mode == Window.MODE_MAXIMIZED, "native window maximizes")
	_check(main._paused and main._clock.current_tick() == 0 and main._selected_room == &"parlor",
			"maximizing preserves pause, time and selection")
	await _click(root.get_camera_3d().unproject_position(Vector3(1.50, 0, 0)))
	_check(main._selected_room == &"study", "clicking Study still lands when maximized")
	await _capture("maximized")
	await _check_dock(main, &"study", "maximized")
	root.mode = Window.MODE_WINDOWED
	await create_timer(0.6).timeout
	print("Restored native client: ", DisplayServer.window_get_size())
	_check(root.mode == Window.MODE_WINDOWED and _native_size_matches(minimum),
			"restoring returns to the minimum client area")
	_check(main._paused and main._clock.current_tick() == 0 and main._selected_room == &"study",
			"restoring preserves pause, time and selection")
	await _click_parlor_floor()
	_check(main._selected_room == &"parlor", "clicking Parlor still lands after restore")


func _check_dock(main: Main, room: StringName, label: String) -> void:
	var world := main.get_node("Dollhouse")
	var open_view: Rect2 = world._house_view()
	await _click_button(HUD + "DockToggle")
	_check(world._house_view().size.x > open_view.size.x and main._selected_room == room
			and main._paused and main._clock.current_tick() == 0,
			"collapsed dock reclaims world space and keeps time and listening focus")
	await _capture(label + "-collapsed")
	await _click_button(HUD + "DockToggle")
	_check(world._house_view() == open_view and main._selected_room == room,
			"reopening the dock restores the reserved region and room context")


func _native_size_matches(expected: Vector2i) -> bool:
	var difference := (DisplayServer.window_get_size() - expected).abs()
	# Wayland converts the native hint to compositor coordinates and back
	# to buffer pixels; fractional scaling can round by a pixel per axis.
	var tolerance := 1 if DisplayServer.get_name() == "Wayland" else 0
	return difference.x <= tolerance and difference.y <= tolerance


func _click_parlor_floor() -> void:
	await physics_frame
	await _click(root.get_camera_3d().unproject_position(Vector3(-0.55, 0, 1.4)))


func _click_button(path: NodePath) -> void:
	var button: Button = current_scene.get_node(path)
	await _click(button.get_global_rect().get_center())


func _click(point: Vector2) -> void:
	# Supply coordinates in native client space rather than bypassing the
	# window's stretch/letterbox transform with viewport-local test input.
	for pressed in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = root.get_final_transform() * point
		event.global_position = event.position
		event.pressed = pressed
		root.push_input(event, false)
	if current_scene == null:
		await scene_changed
	await process_frame


func _capture(label: String) -> void:
	if "--screenshots" in OS.get_cmdline_user_args():
		await RenderingServer.frame_post_draw
		var backend := "x11-small" if _bare_x11 else DisplayServer.get_name().to_lower()
		_check(root.get_texture().get_image().save_png("res://.godot/issue-257-%s-%s.png" % [
			backend, label]) == OK, "captured " + label)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
