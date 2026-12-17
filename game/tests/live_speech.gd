extends SceneTree
## The configured preview, with the normal seed and a single producer order.

const Main = preload("res://main.gd")
const PreviewFixture = preload("res://tests/fixtures/preview_preparations.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Projector = preload("res://observation/observation_projector.gd")
const STEP := Main.TICK_USEC / 1_000_000.0
const A := &"test_a"
const B := &"test_b"
const C := &"bystander"
const PARLOR := &"parlor"
const STUDY := &"study"
const PARLOR_CELL := Vector3i(-3, 0, 2)
const STUDY_CELL := Vector3i(1, 0, 1)
const FIRST := "I heard a phone ring."
const SECOND := "It was in the Parlor."

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	var attended := await _preview_exchange(scene, false)
	var partial := await _preview_exchange(scene, true)
	_check(attended == partial, "producer attention changes capture, not delivery")
	_test_delivery()
	if _failures == 0:
		print("PASS: seed-21 live speech, pause, attended gaps, attributed appraisal, withholding and interruption")
	quit(0 if _failures == 0 else 1)


func _preview_exchange(scene: PackedScene, miss_first: bool) -> int:
	var main: Main = scene.instantiate()
	root.add_child(main)
	PreviewFixture.start(main)
	main.set_process(false)
	await process_frame
	var hud := main.get_node("HouseHUD")
	var caption: Label = hud.get_node("Caption")
	main._set_paused(true)
	main._select_target(PARLOR, &"room", Vector3(-0.55, 0, 1.4))
	main._confirm_action(&"ring")
	main._process(STEP)
	_check(main._clock.current_tick() == 0 and caption.text.is_empty(), "paused ring is queued")
	if not miss_first:
		main._select_target(STUDY, &"room", Vector3(0.5, 0, 0))
	main._dismiss_context()
	main._set_paused(false)
	var first_tick := -1
	for tick in range(1, 81):
		main._process(STEP)
		if main._runtime._speech_actions.has(A) and main._runtime._speech_actions[A].next_part == 1:
			first_tick = tick
			break
	_check(first_tick == 17, "the live scene autonomously chooses to speak at tick 17 after the ring")
	if first_tick > 0:
		var history := main._runtime.attended_speech_history()
		_check(main._selected_room == (PARLOR if miss_first else STUDY),
				"no action follows the speaker or selects the mic automatically")
		_check(not FIRST in caption.text if miss_first else "Study: " + FIRST in caption.text,
				"only the in-room microphone shows the first words")
		_check(history.size() == (0 if miss_first else 1)
				and _reports(main._runtime, B).is_empty(), "hearing the start does not deliver a claim")
		if not miss_first:
			await _screenshot("caption")
		main._set_paused(true)
		if miss_first:
			main._select_target(STUDY, &"room", Vector3(0.5, 0, 0))
		main._process(STEP * 10)
		_check(main._clock.current_tick() == first_tick
				and main._runtime.attended_speech_history() == history
				and _reports(main._runtime, B).is_empty(), "pause freezes delivery and cannot recover words")
		main._set_paused(false)
		main._process(STEP)
		var last := {"source": Projector.HOUSE_AUDIO, "tick": first_tick + 1, "text": SECOND,
			"location": {"room_id": STUDY}}
		var lines := [last]
		if not miss_first:
			var first := last.duplicate(true)
			first.merge({"tick": first_tick, "text": FIRST}, true)
			lines.push_front(first)
		_check(main._runtime.attended_speech_history() == [{"lines": lines}],
				"history contains exactly the heard words and no ungrounded speaker identity")
		var listener: Dictionary = main._runtime._actors[B]
		_check(_reports(main._runtime, B).size() == 1 and _reports(main._runtime, A).is_empty()
				and listener.staging_suspicion == 0 and listener.supernatural_belief == 0,
				"the intended listener can receive the complete claim without adopting a theory")
		hud.get_node("TimeControls/History").button_pressed = true
		_check(hud.history_visible() and SECOND in hud.get_node("HistoryPanel/Records").text,
				"the History toggle shows the attended words")
		if not miss_first:
			await _screenshot("history")
	print("Seed %d: first fragment at tick %d" % [PreviewFixture.SEED, first_tick])
	main.free()
	return first_tick


func _test_delivery() -> void:
	for outcome: StringName in [
		&"delivered", &"no_source", &"withheld", &"left_room", &"speaker_interrupted", &"departed",
	]:
		var clock := Scheduler.new(21, 100, 2, 4)
		var cast: Dictionary[StringName, Dictionary] = {
			A: {"start_cell": PARLOR_CELL},
			B: {"start_cell": PARLOR_CELL, "ring_appraisal": Runtime.RingAppraisal.STAGED},
			C: {"start_cell": PARLOR_CELL},
		}
		var contacts := {} if outcome == &"withheld" else {A: [B], B: [C]}
		var audio_rooms := [] if outcome == &"no_source" else [PARLOR, STUDY]
		var projector := Projector.new([PARLOR, STUDY], audio_rooms)
		var runtime := Runtime.new(cast, clock, {}, contacts, {}, &"front", {}, projector)
		runtime.focus_room(PARLOR)
		runtime.perceive_event(PARLOR_CELL, Runtime.Cue.TELEPHONE_RING, [A])
		# Resolve the physical reaction first, then create a stationary contact
		# opportunity. No claim, utterance or speech action is injected.
		runtime._actors[A].pending_cue = null
		clock.advance(100)
		_check(_reports(runtime, B).is_empty(), "no report during the first fragment")
		match outcome:
			&"left_room": runtime._actors[B].cell = STUDY_CELL
			&"speaker_interrupted": runtime.perceive_event(PARLOR_CELL, Runtime.Cue.STARTLE, [A])
			&"departed": runtime._actors.erase(B)
		clock.advance(100)
		var delivered := outcome in [&"delivered", &"no_source"]
		var heard := projector.attended_speech_history()
		var expected_count := 2 if outcome == &"delivered" else 1
		if outcome in [&"no_source", &"withheld"]:
			expected_count = 0
		_check((0 if heard.is_empty() else heard[0].lines.size()) == expected_count
				and not runtime._speech_actions.has(A), "%s: expected capture and action cleanup" % outcome)
		if runtime._actors.has(B):
			var listener: Dictionary = runtime._actors[B]
			_check(_reports(runtime, B) == ([{"tick": 2, "cell": PARLOR_CELL,
				"cue": Runtime.Cue.TELEPHONE_RING, "reported_by": A}] if delivered else [])
				and listener.staging_suspicion == int(delivered) and listener.supernatural_belief == 0
				and listener.ring_familiarity == 0 and listener.fear == 0 and listener.pending_cue == null,
				"%s: recipient appraises the attributed claim without perceiving another ring" % outcome)
		_check(_reports(runtime, C).is_empty(), "a bystander gains no report")
		if delivered:
			for tick in range(3, 8):
				# Repeated co-location never repeats or relays the retained claim.
				for id: StringName in [A, B, C]:
					runtime._actors[id].cell = PARLOR_CELL
					runtime._actors[id].route.clear()
				clock.advance(100)
			_check(projector.attended_speech_history() == heard and _reports(runtime, B).size() == 1
					and _reports(runtime, C).is_empty(), "one delivery per claim and no relay of hearsay")


func _reports(runtime: Runtime, id: StringName) -> Array:
	return runtime._actors[id].memory.filter(func(entry: Dictionary) -> bool:
		return entry.has("reported_by"))


func _screenshot(suffix: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-140-%s.png" % suffix
	_check(root.get_texture().get_image().save_png(path) == OK, "save " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
