extends SceneTree
## Exercise the normal preview's world picks and HUD buttons.

const Main = preload("res://main.gd")
const World = preload("res://world/dollhouse.gd")
const STEP := Main.TICK_USEC / 1_000_000.0

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	var main: Main = scene.instantiate()
	root.add_child(main)
	main.set_process(false)
	main._scenario_seed = 21
	main._start_skirmish()
	var world: World = main.get_node("Dollhouse")
	var hud := main.get_node("HouseHUD")
	var panel: Control = hud.get_node("DossierPanel")
	var open_card: Button = hud.get_node("Interventions/Dossier")
	var mic: Label = hud.get_node("Footer/Room")
	var biography: Label = panel.get_node("Card/Biography")
	var hook: Label = panel.get_node("Card/KnownHook")
	var name_label: Label = panel.get_node("Card/Name")
	var portrait: TextureRect = panel.get_node("Card/Portrait")
	var close: Button = panel.get_node("Card/Close")
	var first: Node3D = world._contestant_markers[&"test_a"]
	var second: Node3D = world._contestant_markers[&"test_b"]
	await physics_frame
	await physics_frame
	_check(not panel.visible and not open_card.is_visible_in_tree() and mic.text == "Mic off",
			"no card or dossier action on launch")
	await _press(world.screen_anchor(first.position + Vector3.UP * 0.32))
	_check(open_card.is_visible_in_tree() and not panel.visible and mic.text == "Mic · Parlor",
			"deliberate contestant selection opens room-anchored context only")
	await _screenshot("context")
	await _press(open_card.get_global_rect().get_center())
	_check(panel.visible and not open_card.is_visible_in_tree() and name_label.text == "Mara Ellis"
			and biography.text == "Age: 34  ·  Sex: Female\nOccupation: Bookshop clerk\n\n"
			+ "Met Daniel while organizing the library book sale. "
			+ "Joined the study to help cover the cost of a bookkeeping course."
			and hook.visible and "intake interview" in hook.text and portrait.texture != null,
			"the card shows only the selected contestant's authored research")
	var fixed_rect := panel.get_global_rect()
	_check(fixed_rect.end.y - close.get_global_rect().end.y <= 12.0,
			"the card background ends just below its content")
	await _screenshot("with-hook")
	var crossed := false
	for i in range(36):
		main._process(STEP)
		for entry: Dictionary in main._runtime.camera_snapshot().contestants:
			if entry.contestant_id == &"test_a" and entry.location.room_id != &"parlor":
				crossed = true
		if crossed:
			break
	_check(main._clock.current_tick() > 0 and crossed and mic.text == "Mic · Parlor"
			and panel.visible and panel.get_global_rect() == fixed_rect and name_label.text == "Mara Ellis",
			"time runs, and neither the card nor microphone follows actual contestant movement")

	var pause: Button = hud.get_node("TimeControls/Pause")
	await _press(pause.get_global_rect().get_center())
	var paused_tick := main._clock.current_tick()
	await _press(world.screen_anchor(second.position + Vector3.UP * 0.32))
	_check(not panel.visible and open_card.is_visible_in_tree(),
			"another deliberate world pick dismisses the old card")
	await _press(open_card.get_global_rect().get_center())
	main._process(STEP * 3)
	_check(panel.visible and name_label.text == "Daniel Shaw" and "Print technician" in biography.text
			and not hook.visible and hook.text.is_empty()
			and main._clock.current_tick() == paused_tick and pause.button_pressed,
			"the other card has no invented hook and can be read without unpausing")
	await _screenshot("without-hook")
	var focused_room := mic.text
	await _press(close.get_global_rect().get_center())
	_check(not panel.visible and mic.text == focused_room, "closing the card does not retune the mic")
	await _press(world.screen_anchor(second.position + Vector3.UP * 0.32))
	await _press(open_card.get_global_rect().get_center())
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	root.push_input(escape, true)
	_check(not panel.visible and mic.text == focused_room, "Escape dismisses the open card")
	var history: Button = hud.get_node("TimeControls/History")
	await _press(history.get_global_rect().get_center())
	var records: RichTextLabel = hud.get_node("HistoryPanel/Records")
	_check(records.is_visible_in_tree() and records.text == "No attended dialogue yet."
			and hud.get_node("Caption").text.is_empty()
			and not main._runtime.camera_snapshot().has("dossiers"),
			"research is absent from camera snapshots, captions and attended dialogue")
	if _failures == 0:
		print("PASS: contextual dossiers, source separation, fixed focus, time and dismissal")
	quit(0 if _failures == 0 else 1)


func _press(position: Vector2) -> void:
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
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-141-%s.png" % label
	_check(root.get_texture().get_image().save_png(path) == OK, "saved screenshot " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
