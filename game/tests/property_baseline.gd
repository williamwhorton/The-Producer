extends SceneTree
## #177: disposable audit of the existing evidence path. The three candidate
## causes are controlled inputs, never additions to the playable scenario.

const Main = preload("res://main.gd")
const Projector = preload("res://observation/observation_projector.gd")
const House = preload("res://simulation/house_layout.gd")
const STUDY := &"study"
const PARLOR := &"parlor"
const CREAK_CELL := Vector3i(0, 0, 1)

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var screenshots := "--screenshots" in OS.get_cmdline_user_args()
	if screenshots and DisplayServer.get_name() == "headless":
		push_error("--screenshots requires a graphical Godot run")
		quit(1)
		return
	if change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene")) != OK:
		quit(1)
		return
	await scene_changed
	var main: Main = current_scene
	main.set_process(false)
	main._scenario_seed = 21
	main._start_skirmish()
	var world := main.get_node("Dollhouse")
	var caption: Label = main.get_node("HouseHUD/Caption")
	var audio: AudioStreamPlayer = world.get_node("CreakAudio")
	var stream: AudioStreamWAV = audio.stream
	var projector: Projector = main._runtime._observations
	var tick := main._clock.current_tick()
	var camera := main._runtime.camera_snapshot()
	var expected := [{"kind": &"floorboard_creak", "source": Projector.HOUSE_AUDIO,
		"tick": tick, "location": {"room_id": STUDY}, "freshness": &"current"}]
	_check(House.room_at(CREAK_CELL) == STUDY and House.rooms_are_adjacent(STUDY, PARLOR),
			"fixture uses an actual Study cell and the adjacent Parlor")
	_check(stream != null and not stream.stereo and not stream.data.is_empty(),
			"creak uses a generated mono waveform")

	# Deliberately include private metadata at the capture boundary. All three
	# inputs describe the same physical sound and differ only in hidden cause.
	for cause: StringName in [&"natural", &"staged", &"entity"]:
		var event := {"kind": &"floorboard_creak", "cell": CREAK_CELL, "tick": tick,
			"cause": cause, "private_emitter": &"fixture_only"}
		_focus(main, PARLOR)
		projector._capture_sound(event, tick)
		main._process(0.0)
		_check(caption.text.is_empty() and not audio.playing,
				"%s ordinary sound is missed on the adjacent mic" % cause)
		_focus(main, STUDY)
		main._process(0.0)
		_check(caption.text.is_empty() and not audio.playing,
				"%s missed sound cannot be recovered by retuning" % cause)
		if screenshots and cause == &"natural":
			await _save_frame("missed")

		projector._capture_sound(event, tick)
		_check(main._runtime.take_audible_events() == expected,
				"%s projects the exact room-only sensory evidence" % cause)
		_check(main._runtime.take_audible_events().is_empty(), "capture is consumed once")
		projector._capture_sound(event, tick)
		main._process(0.0)
		_check(caption.text == "Creak" and audio.playing and audio.stream == stream,
				"%s uses the same caption and mono audio player" % cause)
		_check(not world.get_node("RingCue").visible and not world.get_node("PopCue").visible
				and not world.get_node("BulbFlash").visible and world._apparitions.is_empty()
				and main._runtime.camera_snapshot() == camera,
				"%s supplies no visual event marker or apparition" % cause)
		if screenshots:
			await _save_frame(String(cause))
		await process_frame

	_check(main._runtime.attended_speech_history().is_empty(), "creaks leave no history")
	_check(main._runtime._emergence._entity.is_empty() and not main._runtime.has_established_haunting()
			and main._clock.current_tick() == tick,
			"capture-only fixture never advances time or creates an entity")
	world.stop_effect_audio()
	await process_frame
	if _failures == 0:
		print("PASS: three creak inputs share one caption and mono cue, without source or replay")
	quit(0 if _failures == 0 else 1)


func _focus(main: Main, room: StringName) -> void:
	main._select_target(room, &"room", Vector3.ZERO)
	main._dismiss_context()


func _save_frame(label: String) -> void:
	await process_frame
	RenderingServer.force_draw(false)
	var path := "res://.godot/issue-177-%s.png" % label
	_check(root.get_texture().get_image().save_png(path) == OK, "save " + path)
	await create_timer(0.8).timeout


func _check(condition: bool, description: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: " + description)
