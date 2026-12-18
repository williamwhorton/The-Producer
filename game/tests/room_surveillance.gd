extends SceneTree
## Runs against the normal scene with controlled acoustic inputs.

const Main = preload("res://main.gd")
const PreviewFixture = preload("res://tests/fixtures/preview_preparations.gd")
const Projector = preload("res://observation/observation_projector.gd")
const World = preload("res://world/dollhouse.gd")
const STEP := Main.TICK_USEC / 1_000_000.0
const PARLOR := &"parlor"
const STUDY := &"study"
const PARLOR_FLOOR := Vector3(-0.55, 0, 1.4)
const STUDY_FLOOR := Vector3(0.5, 0, 0)

var _failures := 0
var _main: Main
var _world: World
var _hud: CanvasLayer
var _caption: Label


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	if scene == null:
		quit(1)
		return
	# The scheduled conversation uses the original two-room activity sequence.
	_main = scene.instantiate()
	_main.scenario_path = "res://tests/fixtures/original_activities.json"
	root.add_child(_main)
	PreviewFixture.start(_main)
	_main.set_process(false)
	_world = _main.get_node("Dollhouse")
	_hud = _main.get_node("HouseHUD")
	_caption = _hud.get_node("Caption")
	var mic: Label = _hud.get_node("Footer/Room")
	var context: Control = _hud.get_node("Interventions")
	var records: RichTextLabel = _hud.get_node("HistoryPanel/Records")
	var pause: Button = _hud.get_node("TimeControls/Pause")
	var history: Button = _hud.get_node("TimeControls/History")
	var actor: Node3D = _world._contestant_markers[&"test_a"]
	await process_frame
	_check(mic.text == "Mic off" and _world._contestant_markers.size() == 2
			and _caption.text.is_empty() and not context.visible,
			"both cameras start live with no microphone, caption or context open")
	var fixture: MeshInstance3D = _world._interactive[_world._floors.size()]
	_alt(true)
	await physics_frame
	await physics_frame
	_check(fixture.material_overlay != null, "holding Alt reveals a prepared interactive fixture")
	_alt(false)
	await physics_frame
	await physics_frame
	_check(fixture.material_overlay == null, "releasing Alt removes the fixture highlight")
	await _select(actor.position + Vector3.UP * 0.32)
	_check(_main._selected_target == &"contestant" and mic.text == "Mic · Parlor"
			and not _hud.get_node("Interventions/Dossier").is_visible_in_tree(),
			"clicking a visible contestant selects its room without inventing absent research")
	_schedule_speech(1, "The door was open.", Projector.Loudness.ORDINARY)
	_schedule_speech(2, "Unheard whisper words.", Projector.Loudness.WHISPER)
	_schedule_speech(3, "Missed while in Study.", Projector.Loudness.ORDINARY)
	_schedule_speech(4, "Could you come here?", Projector.Loudness.LOUD)
	_main._clock.schedule_autonomous(5, func() -> void:
		_main._runtime._observations._capture_sound({
			"kind": &"knock", "tick": 5, "cell": Vector3i(-2, 0, 1),
		}, 5, Projector.Loudness.VERY_LOUD))
	_schedule_speech(6, "I found the key.", Projector.Loudness.ORDINARY)
	_main._process(STEP)
	_check(_caption.text == "Parlor · test_a: The door was open." and _main._clock.current_tick() == 1,
			"authorized local words and attribution appear without auto-pause")
	await _select(PARLOR_FLOOR)
	await _screenshot("context")
	_pan(Vector2(1800, 0))
	_mouse(Vector2(600, 420), MOUSE_BUTTON_WHEEL_UP)
	_main._process(0.0)
	_check(mic.text == "Mic · Parlor" and not context.visible,
			"pan and zoom can move the anchor offscreen without shifting mic focus")
	_main._process(STEP)
	_check(_caption.text == "Indistinct speech", "offscreen mic still captures only indistinct whispers")
	_mouse(Vector2(600, 420), MOUSE_BUTTON_WHEEL_DOWN)
	_pan(Vector2(-1800, 0))
	await _select(STUDY_FLOOR)
	_main._process(STEP)
	_check(mic.text == "Mic · Study" and _caption.text.is_empty(),
			"deliberate selection changes the mic and misses ordinary speech in the other room")
	_main._process(STEP)
	_check(_caption.text == "Could you come here?", "adjacent speech shows no unavailable attribution")
	_main._process(STEP)
	_check("Knock" in _caption.text, "very loud evidence can appear without changing the mic")
	_click(pause.get_global_rect().get_center())
	await _select(PARLOR_FLOOR)
	_click(history.get_global_rect().get_center())
	_main._process(STEP * 6)
	_check(_main._clock.current_tick() == 5 and _caption.text.is_empty()
			and "I found the key." not in records.text and "Unheard whisper" not in records.text
			and "Missed while" not in records.text and "Knock" not in records.text,
			"manual pause and rereading cannot advance speech or reconstruct gaps or non-dialogue")
	_click(pause.get_global_rect().get_center())
	_main._process(STEP)
	_check(records.text == "Day 1 · 08:00 · Room mic\nParlor · test_a: The door was open.\n\n"
			+ "Day 1 · 08:03 · Room mic\nCould you come here?\n\n"
			+ "Day 1 · 08:04 · Room mic\nParlor · test_a: I found the key.",
			"the open history refreshes with detached chronological records and grounded attribution")
	await _screenshot("history")
	_click(history.get_global_rect().get_center())
	# A headless run may reach here before the newly rendered actor positions
	# have been synchronized with their physics pick bodies.
	await physics_frame
	await physics_frame
	await _select(actor.position + Vector3.UP * 0.32)
	_check(_main._selected_target == &"contestant" and mic.text == "Mic · Parlor",
			"monitoring a contestant still begins with a deliberate room selection")
	# The ordinary autonomous route is allowed to cross into the other room;
	# mic focus is a remembered room, never bound to a contestant reference.
	var crossed := false
	for i in range(36):
		_main._process(STEP)
		for marker: Dictionary in _main._runtime.camera_snapshot().contestants:
			if marker.contestant_id == &"test_a" and marker.location.room_id == STUDY:
				crossed = true
		if crossed:
			break
	_check(crossed and mic.text == "Mic · Parlor" and _main._selected_room == PARLOR,
			"actual contestant movement across the doorway never follows the marker")
	if _failures == 0:
		print("PASS: direct target focus, highlighting, offscreen mic, no follow, live captions, gaps, history and pause")
	quit(0 if _failures == 0 else 1)


func _schedule_speech(tick: int, words: String, loudness: Projector.Loudness) -> void:
	_main._clock.schedule_autonomous(tick, func() -> void:
		_main._runtime._observations._capture_speech([{
			"kind": &"room_speech", "tick": tick, "cell": Vector3i(-2, 0, 1),
			"text": words, "loudness": loudness, "recognized_voice": &"test_a",
		}], tick))


func _select(point: Vector3) -> void:
	_click(_world.screen_anchor(point))
	await physics_frame
	await physics_frame


func _click(position: Vector2) -> void:
	_mouse(position, MOUSE_BUTTON_LEFT)


func _mouse(position: Vector2, button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.position = position
		event.pressed = pressed
		root.push_input(event, true)


func _alt(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_ALT
	event.pressed = pressed
	root.push_input(event, true)


func _pan(relative: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = Vector2(600, 420)
	event.button_mask = MOUSE_BUTTON_MASK_RIGHT
	event.relative = relative
	root.push_input(event, true)


func _screenshot(label: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-41-%s.png" % label
	_check(DirAccess.make_dir_recursive_absolute("res://.godot") == OK
			and root.get_texture().get_image().save_png(path) == OK, "saved screenshot " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
