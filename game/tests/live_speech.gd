extends SceneTree
## The configured preview, with the normal seed and a single producer order.

const Main = preload("res://main.gd")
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
const SECOND := "It was in the Parlor. I'd rather leave it alone."
const REPLY := "Could it just be a fault with the phone?"
const BOOK_QUESTION := "Is that book from the Study shelf?"
const BOOK_REPLY := "Yes, I picked it up in the Study."

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := preload("res://main.tscn")
	var attended := await _preview_exchange(scene, false)
	var partial := await _preview_exchange(scene, true)
	_check(attended == partial, "producer attention changes capture, not delivery")
	await _quiet_check_in(scene)
	_test_delivery()
	_test_reply()
	_test_seeking_contact()
	_test_overlap()
	if _failures == 0:
		print("PASS: grounded check-ins and replies, partial hearing, known/withheld evidence, contact routes and overlap")
	quit(0 if _failures == 0 else 1)


func _preview_exchange(scene: PackedScene, miss_first: bool) -> int:
	var main: Main = scene.instantiate()
	root.add_child(main)
	main._scenario_seed = 21
	main._preparations.set_prepared(&"phone", PARLOR, true)
	main._start_skirmish(true)
	main.set_process(false)
	await process_frame
	var hud := main.get_node("HouseHUD")
	var pause: Button = hud.get_node("TimeControls/Pause")
	var mara: Node3D = main.get_node("Dollhouse")._contestant_markers[A].get_node("PickBody/Figure")
	var daniel: Node3D = main.get_node("Dollhouse")._contestant_markers[B].get_node("PickBody/Figure")
	var caption: Label = hud.get_node("Caption")
	main._select_target(PARLOR, &"room", Vector3(-0.55, 0, 1.4))
	main._confirm_action(&"ring")
	main._process(STEP)
	_check(main._clock.current_tick() == 0 and caption.text.is_empty(), "paused ring is queued")
	if not miss_first:
		main._select_target(STUDY, &"room", Vector3(0.5, 0, 0))
	main._dismiss_context()
	pause.button_pressed = false
	var first_tick := -1
	for tick in range(1, 81):
		main._process(STEP)
		if tick == 1:
			main._process(STEP * 0.5)
			_check(mara.pose == &"turns_toward_sound" and daniel.pose != &"turns_toward_sound",
					"only the witness physically turns, even when the camera's room mic misses the ring")
			if not miss_first:
				await _screenshot("ring-turn")
		if main._runtime._speech_actions.has(A) and main._runtime._speech_actions[A].next_part == 1:
			first_tick = tick
			break
	_check(first_tick == 9, "the live scene autonomously chooses to speak at tick 9 after the ring")
	if first_tick > 0:
		var history := main._runtime.attended_speech_history()
		_check(main._selected_room == (PARLOR if miss_first else STUDY),
				"no action follows the speaker or selects the mic automatically")
		_check(not FIRST in caption.text if miss_first else "Study: " + FIRST in caption.text,
				"only the in-room microphone shows the first words")
		_check(mara.pose == &"speaking" and daniel.pose != &"speaking",
				"the speaker gestures regardless of which room mic is selected")
		_check(history.size() == (0 if miss_first else 1)
				and _reports(main._runtime, B).is_empty(), "hearing the start does not deliver a claim")
		if not miss_first:
			await _screenshot("caption")
		pause.button_pressed = true
		if miss_first:
			main._select_target(STUDY, &"room", Vector3(0.5, 0, 0))
		main._process(STEP * 10)
		_check(main._clock.current_tick() == first_tick
				and main._runtime.attended_speech_history() == history
				and mara.pose == &"speaking"
				and _reports(main._runtime, B).is_empty(), "pause freezes delivery and cannot recover words")
		pause.button_pressed = false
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
		main._process(STEP)
		var reply := last.duplicate(true)
		reply.merge({"tick": first_tick + 2, "text": REPLY}, true)
		lines.append(reply)
		_check(main._runtime.attended_speech_history() == [{"lines": lines}]
			and "Study: " + REPLY in caption.text and daniel.pose == &"speaking"
			and mara.pose != &"speaking", "one grounded response with a change in visible speaker")
		hud.get_node("TimeControls/History").button_pressed = true
		_check(hud.history_visible() and SECOND in hud.get_node("HistoryPanel/Records").text,
				"the History toggle shows the attended words")
		if not miss_first:
			await _screenshot("history")
	print("Seed 21: first fragment at tick %d" % first_tick)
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


func _quiet_check_in(scene: PackedScene) -> void:
	var main: Main = scene.instantiate()
	root.add_child(main)
	main._scenario_seed = 47
	main._start_skirmish()
	main.set_process(false)
	await process_frame
	var mara: Node3D = main.get_node("Dollhouse")._contestant_markers[A].get_node("PickBody/Figure")
	var daniel: Node3D = main.get_node("Dollhouse")._contestant_markers[B].get_node("PickBody/Figure")
	main._select_target(PARLOR, &"room", Vector3(-0.55, 0, 1.4))
	main._dismiss_context()
	var found := false
	for tick in range(1, 121):
		var previous: Array = main._runtime.camera_snapshot().contestants
		var rest: Dictionary = main._runtime._actors[A].ordinary
		var remaining: int = rest.get("remaining", 0)
		main._process(STEP)
		if tick == 81:
			main._process(STEP * 0.5)
			_check(mara.pose in [&"standing_rest", &"seated_rest"] and not mara._book.visible
					and daniel.pose == &"reading" and daniel._book.visible,
					"quiet occupation shows rest and a visible book only for the reader")
			await _screenshot("quiet-occupations")
		var history := main._runtime.attended_speech_history()
		if history.is_empty():
			continue
		_check(previous.any(func(person: Dictionary) -> bool:
			return person.contestant_id == A and person.activity == &"resting")
			and remaining > 0 and rest.remaining == remaining, "quiet opener pauses but retains the rest")
		_check(previous.any(func(person: Dictionary) -> bool:
			return person.contestant_id == B and person.activity == &"reading"),
			"the book question follows actual visible reading")
		_check(history.size() == 1 and history[0].lines[0].text == BOOK_QUESTION,
			"quiet contact starts with a grounded question")
		_check(mara.pose == &"speaking" and daniel.pose == &"reading",
				"the question has a visible gesture while the reader remains occupied")
		await _screenshot("quiet-question")
		main._process(STEP)
		history = main._runtime.attended_speech_history()
		_check(history.size() == 1 and history[0].lines.size() == 2
			and history[0].lines.back().text == BOOK_REPLY, "the reader answers once about the actual pickup")
		_check(main._runtime._actors[A].ordinary.remaining == remaining - 1,
			"the rest resumes while the reader answers")
		_check(_reports(main._runtime, A).is_empty() and _reports(main._runtime, B).is_empty(),
			"ordinary dialogue conveys no fabricated disturbance")
		var hud := main.get_node("HouseHUD")
		hud.get_node("TimeControls/History").button_pressed = true
		await _screenshot("quiet-history")
		found = true
		print("Quiet seed 47: Parlor check-in at tick %d, reply at %d" % [tick, tick + 1])
		break
	_check(found, "seed 47 produces a quiet conversation through the main scene without equipment")
	main.free()


func _test_reply() -> void:
	for mode: String in ["firsthand", "staged", "declines", "interrupted"]:
		var clock := Scheduler.new(21, 100, 2, 4)
		var cast: Dictionary[StringName, Dictionary] = {
			A: {"start_cell": PARLOR_CELL},
			B: {"start_cell": PARLOR_CELL},
		}
		if mode == "staged":
			cast[B]["ring_appraisal"] = Runtime.RingAppraisal.STAGED
		var motive := Runtime.Motive.KEEP_DISTANCE if mode == "declines" else Runtime.Motive.UNDERSTAND_CUE
		var runtime := Runtime.new(cast, clock, {B: motive}, {A: [B]}, {}, &"front", {},
			Projector.new([PARLOR], [PARLOR]))
		runtime.focus_room(PARLOR)
		var witnesses: Array[StringName] = [A]
		if mode == "firsthand":
			witnesses.append(B)
		runtime.perceive_event(PARLOR_CELL, Runtime.Cue.TELEPHONE_RING, witnesses)
		# Isolate the conversation after the initial cue decision. Keep the
		# recipient in a legal local rest while they choose whether to answer.
		runtime._actors[A].pending_cue = null
		runtime._actors[B].pending_cue = null
		var listener: Dictionary = runtime._actors[B]
		listener.cell = Vector3i(-3, 0, 0)
		listener.activity = &"rest"
		listener.ordinary = {"target": listener.cell, "phase": Runtime.OrdinaryPhase.SUSTAIN,
			"remaining": 12, "holds_book": false}
		clock.advance(200)
		if mode == "interrupted":
			runtime.perceive_event(PARLOR_CELL, Runtime.Cue.STARTLE, [B])
		clock.advance(100)
		var lines: Array = runtime.attended_speech_history()[0].lines
		var expected := {
			"firsthand": "I heard it too. I'd like to try the phone myself.",
			"staged": "Someone could have set it up to ring.",
			"declines": SECOND, "interrupted": SECOND,
		}
		_check(lines.size() == (2 if mode in ["declines", "interrupted"] else 3)
			and lines.back().text == expected[mode], "%s: grounded reply or credible silence" % mode)
		_check(_reports(runtime, B).size() == (0 if mode == "firsthand" else 1),
			"%s: do not replace firsthand memory with equivalent hearsay" % mode)
		if mode == "declines":
			_check(listener.ordinary.remaining == 9, "declining leaves the ordinary activity running")
		if mode == "interrupted":
			_check(listener.activity == &"investigate", "a fresh witnessed cue trumps the reply")
		clock.advance(100)
		_check(runtime.attended_speech_history()[0].lines == lines, "there is no response chain or delayed reply")


func _test_seeking_contact() -> void:
	for contact_stays: bool in [true, false]:
		var clock := Scheduler.new(21, 100, 2, 4)
		var rest_cell := Vector3i(-3, 0, 0)
		var cast: Dictionary[StringName, Dictionary] = {
			A: {"start_cell": PARLOR_CELL},
			B: {"start_cell": rest_cell},
		}
		var runtime := Runtime.new(cast, clock, {}, {A: [B]}, {}, &"front", {},
			Projector.new([PARLOR, STUDY], [PARLOR, STUDY]))
		runtime.focus_room(PARLOR)
		var listener: Dictionary = runtime._actors[B]
		listener.activity = &"rest"
		listener.ordinary = {"target": rest_cell, "phase": Runtime.OrdinaryPhase.SUSTAIN,
			"remaining": 12, "holds_book": false}
		clock.advance(100)
		var speaker: Dictionary = runtime._actors[A]
		speaker.cell = STUDY_CELL
		runtime._finish_ordinary(A, speaker, &"interrupted")
		runtime._begin(speaker, &"", [])
		if not contact_stays:
			listener.activity = &"leave"
			listener.route.clear()
		runtime.perceive_event(STUDY_CELL, Runtime.Cue.STAGING_EVIDENCE, [A])
		clock.advance(100)
		_check(speaker.activity == &"seek_contact" and speaker.route.back() == rest_cell,
			"seek the last locally witnessed position, including when contact has left")
		var previous: Vector3i = speaker.cell
		while speaker.activity == &"seek_contact" and not speaker.route.is_empty():
			clock.advance(100)
			_check(Runtime.House.can_step(previous, speaker.cell), "contact seeking uses legal movement")
			previous = speaker.cell
		clock.advance(200)
		_check(runtime.attended_speech_history().is_empty() == not contact_stays,
			"only a reachable contact in the same room receives the report")
		if contact_stays:
			_check(_reports(runtime, B).size() == 1, "arrival can lead to an attributed report")


func _test_overlap() -> void:
	var clock := Scheduler.new(21, 100, 2, 4)
	var cast: Dictionary[StringName, Dictionary] = {
		A: {"start_cell": PARLOR_CELL},
		B: {"start_cell": PARLOR_CELL},
	}
	var runtime := Runtime.new(cast, clock, {}, {A: [B], B: [A]}, {}, &"front", {},
		Projector.new([PARLOR], [PARLOR]))
	runtime.focus_room(PARLOR)
	runtime.perceive_event(PARLOR_CELL, Runtime.Cue.STAGING_EVIDENCE, [A])
	runtime.perceive_event(PARLOR_CELL, Runtime.Cue.ANOMALOUS_EVIDENCE, [B])
	clock.advance(100)
	var audio := runtime.take_audible_events()
	_check(audio.size() == 1 and audio[0].kind == &"indistinct_speech",
		"real simultaneous openers are indistinct to the room microphone")
	clock.advance(200)
	_check(runtime.attended_speech_history().is_empty() and _reports(runtime, A).is_empty()
		and _reports(runtime, B).is_empty() and runtime._speech_actions.is_empty(),
		"overlapping claims produce neither memories, replies, history, nor an endless retry")


func _reports(runtime: Runtime, id: StringName) -> Array:
	return runtime._actors[id].memory.filter(func(entry: Dictionary) -> bool:
		return entry.has("reported_by"))


func _screenshot(suffix: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-211-%s.png" % suffix
	_check(root.get_texture().get_image().save_png(path) == OK, "save " + path)


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
