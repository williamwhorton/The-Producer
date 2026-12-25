extends SceneTree

const Main = preload("res://main.gd")
const PreviewFixture = preload("res://tests/fixtures/preview_preparations.gd")
const House = preload("res://simulation/house_layout.gd")
const Projector = preload("res://observation/observation_projector.gd")
const STEP := Main.TICK_USEC / 1_000_000.0
const PHONE_CELL := Vector3i(-3, 0, -1)
const PHONE_APPROACH := Vector3i(-3, 0, 0)
const INVESTIGATOR := &"test_b"
const BULB_CELL := Vector3i(-3, 0, 1)
const CREAK_CELL := Vector3i(-2, 0, 0)
const APPARITION_CELL := Vector3i(1, 1, 0)

var _failures := 0
var _inspect := false


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_inspect = "--inspect-effects" in OS.get_cmdline_user_args() \
			and DisplayServer.get_name() != "headless"
	if change_scene_to_file("res://main.tscn") != OK:
		quit(1)
		return
	await scene_changed
	var main: Main = current_scene
	main.set_process(false)
	PreviewFixture.start(main)
	await _test_microphone(main)
	await _test_reduced_modes(main)
	await _test_apparition(main)
	await process_frame
	if _failures == 0:
		print("PASS: tabletop phone selection, capture, cue and investigation; effect audio, pause/focus, settings and apparitions")
	quit(0 if _failures == 0 else 1)


func _test_microphone(main: Main) -> void:
	var world := main.get_node("Dollhouse")
	var caption: Label = main.get_node("HouseHUD/Caption")
	var ring: AudioStreamPlayer = world.get_node("RingAudio")
	var projector: Projector = main._runtime._observations
	_focus(main, &"study")
	main._set_paused(true)
	main._runtime.queue_telephone_ring()
	main._process(STEP * 4)
	_check(main._clock.current_tick() == 0 and not ring.playing and caption.text.is_empty(),
			"pause holds orders without starting evidence")
	main._set_paused(false)
	main._process(STEP)
	_focus(main, &"parlor")
	main._process(0.0)
	_check(not ring.playing and caption.text.is_empty(), "retuning does not recover a missed ring")

	# Use the actual installation and Rowan cast. Control only Daniel's
	# starting position so this replay tests investigation rather than avoidance.
	var actor: Dictionary = main._runtime._actors[INVESTIGATOR]
	actor.cell = Vector3i(-1, 0, 0)
	actor.route.clear()
	main._select_target(&"parlor", &"room", Vector3(-0.55, 0, 1.4))
	main._confirm_action(&"ring")
	main._dismiss_context()
	var captured: Array[Dictionary] = []
	main._clock.schedule_autonomous(main._clock.current_tick() + 1,
			func() -> void: captured.append_array(projector._pending_sounds))
	main._process(STEP)
	_check(captured.size() == 1 and captured[0].kind == &"telephone_ring"
			and captured[0].location == {"room_id": &"parlor", "cell": PHONE_CELL},
			"the prepared phone is captured at its nonwalkable table cell")
	var route: Array[Vector3i] = actor.route.duplicate()
	_check(actor.activity == &"investigate" and not route.is_empty() and route.back() == PHONE_APPROACH
			and PHONE_CELL not in route, "Daniel investigates via the clear side of the table")
	await physics_frame
	var camera: Camera3D = root.get_camera_3d()
	var phone_center := Vector3(-2.10, 0.57, -0.81)
	var pick: Dictionary = world._pick(camera.unproject_position(phone_center))
	var cue: Label3D = world.get_node("RingCue")
	_check(ring.playing and not ring.stream.stereo and caption.text == "Ring"
			and cue.visible, "captured local ring has mono audio and fixture cue")
	_check(not pick.is_empty() and pick.collider.get_meta(&"target", &"") == &"phone"
			and pick.collider.position.is_equal_approx(phone_center)
			and cue.position.is_equal_approx(Vector3(phone_center.x, 1.55, phone_center.z)),
			"selection, telephone mesh and ring cue agree on the coffee-table position")
	await _inspect_frame("ring")
	for cell: Vector3i in route:
		_check(House.can_step(actor.cell, cell), "each step toward the phone is walkable")
		main._process(STEP)
		_check(actor.cell == cell, "the investigator takes the planned step")
	_check(actor.cell == PHONE_APPROACH and actor.facing == Vector2i(0, -1),
			"Daniel arrives on the south side and faces the physical phone")
	await _inspect_frame("phone-approach")
	main._set_paused(true)
	_check(not ring.playing, "pause stops transient playback")
	main._set_paused(false)
	main._process(0.0)
	_check(not ring.playing, "resume does not replay an earlier sound")
	_focus(main, &"study")
	_check(caption.text.is_empty() and not world.get_node("RingCue").visible,
			"retuning clears captions and anchored sound cues")

	var tick := main._clock.current_tick()
	for kind: StringName in [&"knock", &"floorboard_creak"]:
		var event := {"kind": kind, "cell": CREAK_CELL, "tick": tick, "cause": &"staged"}
		projector._capture_sound(event, tick)
		_check(projector._take_audible_events(tick).is_empty(), "ordinary sound does not cross rooms")
		_focus(main, &"parlor")
		projector._capture_sound(event, tick)
		var staged := projector._take_audible_events(tick)
		event.cause = &"supernatural"
		event["entity"] = &"private_test_id"
		projector._capture_sound(event, tick)
		var genuine := projector._take_audible_events(tick)
		_check(staged == genuine and staged.size() == 1 and not staged[0].has("cause")
				and not staged[0].has("entity") and staged[0].location == {"room_id": &"parlor"},
				"equivalent physical sounds expose neither cause nor exact origin")
		projector._capture_sound(event, tick)
		main._process(0.0)
		var player: AudioStreamPlayer = world._effect_players[kind]
		_check(player.playing and not player.stream.stereo, "%s plays the mono mic feed" % kind)
		await _inspect_frame(String(kind))
		_focus(main, &"study")
		_check(not player.playing and caption.text.is_empty(), "retuning cuts the old feed")
		projector._capture_sound(event, tick, Projector.Loudness.VERY_LOUD)
		var remote := projector._take_audible_events(tick)
		_check(remote.size() == 1 and not remote[0].has("location"), "house-wide sound is unlocated")


func _test_reduced_modes(main: Main) -> void:
	var world := main.get_node("Dollhouse")
	var hud := main.get_node("HouseHUD")
	var options: PopupMenu = hud.get_node("EffectOptions")
	var projector: Projector = main._runtime._observations
	_focus(main, &"parlor")
	var tick := main._clock.current_tick()
	var pop := {"kind": &"bulb_pop", "cell": BULB_CELL, "tick": tick}
	# A transient occurring on another floor is missed visually even if heard.
	_show_floor(main, House.UPPER)
	projector._capture_bulb_flash(pop, tick)
	main._process(0.0)
	_show_floor(main, House.GROUND)
	_check(not world.get_node("BulbFlash").visible, "returning to a floor cannot replay a missed flash")
	projector._capture_sound(pop, tick)
	projector._capture_bulb_flash(pop, tick)
	main._process(0.0)
	_check(world.get_node("PopAudio").playing and world.get_node("BulbFlash").visible,
			"default settings allow captured sound and flash")
	await _inspect_frame("pop")
	if _inspect:
		var shortcut := InputEventKey.new()
		shortcut.keycode = KEY_F6
		shortcut.pressed = true
		root.push_input(shortcut)
		_check(options.visible, "F6 opens the on-demand options popup")
		options.hide()
	options.index_pressed.emit(0)
	options.index_pressed.emit(1)
	_check(options.is_item_checked(0) and options.is_item_checked(1)
			and not world.get_node("PopAudio").playing and not world.get_node("BulbFlash").visible,
			"changing settings stops current audio and removes current flash")
	main._runtime.queue_bulb_pop(&"parlor")
	main._process(STEP)
	_check(not world.get_node("PopAudio").playing and not world.get_node("BulbFlash").visible
			and world.get_node("PopCue").visible and hud.get_node("Caption").text == "Sharp pop"
			and &"parlor" in world._dimmed_rooms,
			"muted/reduced pop retains captured caption, fixture cue and lighting change")
	await _inspect_frame("reduced-pop")
	options.index_pressed.emit(0)
	options.index_pressed.emit(1)
	main._process(0.0)
	_check(not world.get_node("PopAudio").playing and not world.get_node("BulbFlash").visible
			and main._runtime.attended_speech_history().is_empty(),
			"restoring effects does not replay and no non-dialogue history is retained")


func _test_apparition(main: Main) -> void:
	var world := main.get_node("Dollhouse")
	_focus(main, &"study")
	var projector: Projector = main._runtime._observations
	var cast: Dictionary[StringName, Dictionary] = {}
	var tick := main._clock.current_tick()
	var empty := {"tick": tick, "contestants": []}
	var capture := {"kind": &"apparition", "source": &"participant", "tick": tick,
		"cell": APPARITION_CELL, "entity": &"private_test_id", "payload": {"cause": &"hidden"}}
	_check(projector._project_cameras(tick, cast, [capture]) == empty
			and world._apparitions.is_empty(), "participant-only evidence cannot create a player figure")
	capture.erase("source")
	_check(projector._project_cameras(tick, cast, [capture]) == empty,
			"camera coverage alone cannot create a figure")
	capture["source"] = Projector.HOUSE_CAMERAS
	var uncovered := Projector.new([&"parlor"], [])
	_check(uncovered._project_cameras(tick, cast, [capture]) == empty
			and projector._project_cameras(tick + 1, cast, [capture]) ==
			{"tick": tick + 1, "contestants": []},
			"uncovered or past camera capture is rejected")
	var snapshot := projector._project_cameras(tick, cast, [capture])
	var expected := {"tick": tick, "contestants": [], "apparitions": [{
		"source": Projector.HOUSE_CAMERAS, "tick": tick,
		"location": {"room_id": House.room_at(APPARITION_CELL), "cell": APPARITION_CELL},
	}]}
	_check(snapshot == expected, "camera capture exposes only allowlisted visual evidence")
	if snapshot != expected:
		return
	world.show_apparitions(snapshot.apparitions)
	var shape: MeshInstance3D = world._apparitions.front()
	_check(not shape.is_visible_in_tree(), "other-floor figure is hidden")
	_show_floor(main, House.UPPER)
	_check(shape.is_visible_in_tree() and shape.get_child_count() == 0,
			"authorized figure is rendered in the scene without a marker or pick target")
	await _inspect_frame("authorized-apparition")
	main._show_camera_snapshot()
	_check(not main._runtime.camera_snapshot().has("apparitions")
			and not shape.is_visible_in_tree() and world._apparitions.is_empty(),
			"next snapshot without an observation removes the figure")
	await _inspect_frame("no-apparition")


func _focus(main: Main, room: StringName) -> void:
	main._select_target(room, &"room", Vector3.ZERO)
	main._dismiss_context()


func _show_floor(main: Main, floor: int) -> void:
	var picker: OptionButton = main.get_node("HouseHUD/Floor")
	picker.select(floor)
	picker.item_selected.emit(floor)


func _inspect_frame(label: String) -> void:
	if not _inspect:
		return
	await process_frame
	RenderingServer.force_draw(false)
	var path := "res://.godot/issue-44-%s.png" % label
	_check(root.get_texture().get_image().save_png(path) == OK, "save " + path)
	await create_timer(0.8).timeout


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: " + description)
