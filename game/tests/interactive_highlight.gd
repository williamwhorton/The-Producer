extends SceneTree

const Main = preload("res://main.gd")
const World = preload("res://world/dollhouse.gd")
const STEP := Main.TICK_USEC / 1_000_000.0

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene_path := "res://main.tscn"
	if change_scene_to_file(scene_path) != OK:
		quit(1)
		return
	await scene_changed
	var main: Main = current_scene
	var world: World = main.get_node("Dollhouse")
	var hud := main.get_node("HouseHUD")
	var mic: Label = hud.get_node("Footer/Room")
	var context: Control = hud.get_node("Interventions")
	var pause: Button = hud.get_node("TimeControls/Pause")
	var parlor := world._floors[&"parlor"]
	var upstairs := world._floors[&"reading_room"]
	var bulb := _fixture(world, &"bulb", &"parlor")
	var phone := _fixture(world, &"phone", &"parlor")
	var confirm: Button = hud.get_node("Interventions/Confirm")
	main.set_process(false)
	main._scenario_seed = 21
	await _click_button(hud.get_node("Briefing/Center/Card/Content/Continue"))
	await _key(KEY_H)
	await _key(KEY_H, false)
	await _key(KEY_H, true, true)
	_check(bulb.material_overlay != null and phone.material_overlay != null,
			"toggle survives release and key repeat; both sites are selectable in prep")
	var gear: PopupMenu = hud.get_node("PreparationControls/Fixtures").get_popup()
	gear.index_pressed.emit(3)
	await _click(world.screen_anchor(bulb.global_position))
	_check(main._preparations.is_prepared(&"bulb", &"parlor"), "select then click prepares the fixture")
	await _click_button(hud.get_node("PreparationControls/Start"))
	_check(bulb.material_overlay != null and phone.material_overlay == null
			and mic.text == "Mic off" and not context.visible and not main._paused,
			"toggle persists into live play but excludes unprepared fixtures")
	# Click an actual control; H must still work without stealing keyboard focus.
	await _click_button(pause)
	var focused := root.gui_get_focus_owner()
	var tick := main._clock.current_tick()
	await _key(KEY_H)
	_check(parlor.material_overlay == null and root.gui_get_focus_owner() == focused
			and focused == pause, "toggle off preserves existing keyboard focus")
	await _screenshot("off")
	await _key(KEY_ALT)
	_check(parlor.material_overlay != null, "Alt still works with toggle off")
	await _key(KEY_ALT, false)
	_check(parlor.material_overlay == null, "releasing Alt clears the hold")
	await _key(KEY_H)
	await _key(KEY_ALT)
	await _key(KEY_ALT, false)
	_check(parlor.material_overlay != null, "releasing Alt leaves the toggle on")
	await _screenshot("on")

	await _click(world.screen_anchor(bulb.global_position))
	_check(context.visible and mic.text == "Mic · Parlor"
			and main._offered_actions.has(&"pop_bulb"), "highlighted bulb opens its ordinary context")
	await _screenshot("context")
	await _key(KEY_ESCAPE)
	_check(not context.visible and mic.text == "Mic · Parlor" and bulb.material_overlay != null,
			"Escape dismisses context without changing the mic or highlight mode")
	var floor_menu: OptionButton = hud.get_node("Floor")
	floor_menu.select(1)
	floor_menu.item_selected.emit(1)
	await _settle()
	_check(upstairs.material_overlay != null and parlor.material_overlay == null
			and bulb.material_overlay == null and mic.text == "Mic · Parlor",
			"only the displayed floor highlights; navigation does not retune the mic")
	await _screenshot("upper")
	floor_menu.select(0)
	floor_menu.item_selected.emit(0)
	await _settle()
	await _click(world.screen_anchor(bulb.global_position))
	await _click_button(confirm)
	main._process(STEP)
	_check(main._clock.current_tick() == tick and bulb.material_overlay != null,
			"manual pause still freezes time and keeps the queued bulb available")
	await _click_button(pause)
	main._process(STEP)
	await _settle()
	_check(main._clock.current_tick() == tick + 1 and bulb.material_overlay == null
			and parlor.material_overlay != null and not main._offered_actions.has(&"pop_bulb"),
			"resuming executes the order; a spent bulb loses its highlight and action")
	await _key(KEY_H)
	main._process(STEP)
	_check(main._clock.current_tick() == tick + 2 and mic.text == "Mic · Parlor",
			"toggle does not pause a running clock or retune the mic")
	if _failures == 0:
		print("PASS: highlight hold, toggle, target availability, navigation, context and pause")
	quit(0 if _failures == 0 else 1)


func _fixture(world: World, target: StringName, room: StringName) -> MeshInstance3D:
	for mesh: MeshInstance3D in world._interactive:
		var body := mesh.get_parent()
		if body.get_meta(&"target", &"room") == target and body.get_meta(&"room_id") == room:
			return mesh
	return null


func _key(code: Key, pressed := true, echo := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = pressed
	event.echo = echo
	root.push_input(event)
	await _settle()


func _click_button(button: Button) -> void:
	await _click(button.get_global_rect().get_center())


func _click(position: Vector2) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)
	await _settle()


func _settle() -> void:
	await physics_frame
	await physics_frame


func _screenshot(label: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-142-%s.png" % label
	_check(root.get_texture().get_image().save_png(path) == OK, "saved screenshot " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
