extends SceneTree
## Seeded main-scene replay plus controlled contact cases using the same runtime.

const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Projector = preload("res://observation/observation_projector.gd")
const House = preload("res://simulation/house_layout.gd")
const A := &"test_a"
const B := &"test_b"
const C := &"leena_rao"
const D := &"owen_price"
const PARLOR := &"parlor"
const STUDY := &"study"
const UPSTAIRS := &"reading_room"
const STEP := Main.TICK_USEC / 1_000_000.0
const BRIEFING := "Briefing/Center/Card/Content/"
const RESULTS := "Results/Card/Content/"
const FLOOR_POINTS := {PARLOR: Vector3(-0.55, 0, 1.4), STUDY: Vector3(0.5, 0, 1.2)}
const EMPTY_SETUP := {"thermostat_rooms": [], "creaky_cells": [], "bulb_cells": []}

var _main: Main
var _hud: CanvasLayer
var _four := "--rowan-house-four" in OS.get_cmdline_user_args()
var _names := ["Mara Ellis", "Daniel Shaw"]
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if _four:
		_names.append_array(["Leena Rao", "Owen Price"])
	change_scene_to_file("res://ui/main_menu.tscn")
	await scene_changed
	current_scene.get_node("Card/Menu/NewGame").pressed.emit()
	await scene_changed
	_bind()
	if not _check(_main._scenario_seed == 21 and _main._dossiers.size() == _names.size(),
			"New Game uses the requested seed and cast (run with --scenario-seed=21)"):
		quit(1)
		return
	await _briefing()
	await _quiet()
	await _abandon_and_restart()
	await _disturbed()
	await _restart()
	await _departure()
	if _four:
		_test_parallel()
		_test_overlap()
		_test_bystanders()
	# The scheduler only supplies private diagnostic traces in headless source runs.
	if DisplayServer.get_name() == "headless":
		_test_counterplay()
	if _failures == 0:
		if _four:
			print("PASS: disjoint, reciprocal and converging speech; bystander and departure isolation")
		print("PASS: Rowan House %d-person briefing, camera picks, quiet/disturbed runs, exit, outcome and restart" % _names.size())
	quit(0 if _failures == 0 else 1)


func _bind() -> void:
	_main = current_scene
	_main.set_process(false)
	_hud = _main.get_node("HouseHUD")


func _briefing() -> void:
	var menu: PopupMenu = _hud.get_node("PreparationControls/Cast").get_popup()
	_check(_hud.get_node("Briefing").visible and menu.item_count == _names.size(),
			"briefing gives one dossier entry per participant before preparation")
	for index in menu.item_count:
		menu.index_pressed.emit(index)
		_check(menu.get_item_text(index) == _names[index] and
				_hud.get_node("DossierPanel/Scroll/Card/Name").text == _names[index] and
				"Joined" in _hud.get_node("DossierPanel/Scroll/Card/Biography").text,
				"authored dossier for " + _names[index])
		await _screenshot("dossier-%d" % index)
		_press("DossierPanel/Scroll/Card/Close")
	var starts := {}
	for participant: Dictionary in _main._scenario.cast.values():
		var cell: Vector3i = participant.start_cell
		_check(House.is_walkable(cell) and not starts.has(cell), "each participant has a distinct valid start")
		starts[cell] = true


func _quiet() -> void:
	_press(BRIEFING + "Continue")
	await _screenshot("ground-plan")
	_main._show_floor(House.UPPER)
	await _screenshot("upper-plan")
	_main._show_floor(House.GROUND)
	_press("PreparationControls/StartPaused")
	await physics_frame
	await physics_frame
	await _screenshot("ground-cast")
	if _four:
		_main._show_floor(House.UPPER)
		await _screenshot("upper-cast")
		await _capture_upper_fronts()
	var ids := _main._dossiers.keys()
	for id: StringName in ids:
		var marker: Node3D = _main.get_node("Dollhouse")._contestant_markers[id]
		_main._show_floor(marker.get_meta(&"cell").y)
		await _pick_person(id)
		if id == D:
			await _screenshot("upstairs")
	_main._show_floor(0)
	if _four:
		_check(_main._selected_room == &"" and _hud.get_node("Footer/Room").text == "Mic off",
				"inspecting upstairs participants and changing floors leave the microphone off")
	_hud.get_node("TimeControls/Pause").button_pressed = false
	var previous := _cells()
	var occupations := {}
	var overlap_tick := 0
	var manifested := false
	var stairs := []
	for tick in range(1, 161):
		_main._process(STEP)
		manifested = manifested or _main._runtime._emergence._can_manifest()
		var cells := _cells()
		for id: StringName in cells:
			if previous[id] != cells[id]:
				_check(House.can_step(previous[id], cells[id]), "ordinary movement uses a legal house edge")
				if previous[id].y != cells[id].y:
					stairs.append([id, tick, previous[id].y, cells[id].y])
		previous = cells
		for entry: Dictionary in _main._runtime.camera_snapshot().contestants:
			if entry.activity in [&"resting", &"reading"]:
				occupations[entry.contestant_id] = true
		if overlap_tick == 0:
			for index in ids.size():
				var first: StringName = ids[index]
				for second: StringName in ids.slice(index + 1):
					if cells[first] != cells[second] or _main._runtime._actors[first].has("seated_at") \
							or _main._runtime._actors[second].has("seated_at"):
						continue
					overlap_tick = tick
					_main._show_floor(cells[first].y)
					await _pick_person(first)
					await _pick_person(second)
					await _screenshot("shared-cell")
					break
				if overlap_tick > 0:
					break
	_check(occupations.size() == ids.size() and overlap_tick > 0 and (not _four or not stairs.is_empty())
			and _main._runtime.outcome() == Runtime.Outcome.ACTIVE and not manifested,
			"quiet run exercises each ordinary actor, shared occupancy and four-person stair use without a haunting")
	print("Quiet %d: overlap tick %d; stairs %s; %s" % [ids.size(), overlap_tick, stairs, _state()])


func _capture_upper_fronts() -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	# The normal street-side view looks at the backs of the two cases.
	var camera := root.get_camera_3d()
	var saved_pose := camera.transform
	var saved_size := camera.size
	var target := Vector3(2, 3.3, 2.2)
	camera.position = target + Vector3(0, 9, -6)
	camera.look_at(target)
	camera.size = 5.2
	await _screenshot("upper-use-sides")
	camera.transform = saved_pose
	camera.size = saved_size


func _disturbed() -> void:
	_press(BRIEFING + "Continue")
	for room: StringName in FLOOR_POINTS:
		var effects := [&"thermostat", &"floorboards", &"bulb"]
		if room == PARLOR:
			effects.append(&"phone")
		for effect: StringName in effects:
			_main._set_fixture_targeting(effect)
			_main._prepare_targeted_site(Main.SkirmishPreparations.site_in_room(effect, room))
	_press("PreparationControls/StartPaused")
	# Exercise the same quick outcome in both casts without tuning the shipping run.
	_main._runtime._emergence._check_interval = 1
	_main._runtime._emergence._anchor_threshold = 24
	for order: Array in [[PARLOR, &"hot"], [STUDY, &"hot"], [PARLOR, &"ring"],
			[PARLOR, &"pop_bulb"], [STUDY, &"pop_bulb"]]:
		_main._select_target(order[0], &"room", FLOOR_POINTS[order[0]])
		_main._confirm_action(order[1])
	_main._dismiss_context()
	_check(_main._pending_orders.size() == 5 and _main._clock.current_tick() == 0,
			"five legal orders are pending before resume")
	_hud.get_node("TimeControls/Pause").button_pressed = false
	var first_manifest := 0
	var first_history := 0
	var ward_gestures := 0
	for tick in range(1, 161):
		_main._process(STEP)
		if tick == 1:
			_check(_main._runtime.bulb_status(STUDY) == Runtime.Bulb.SPENT
					and _main._runtime.thermostat_setting(PARLOR) == Runtime.Temperature.HOT
					and "Sharp pop" in _hud.get_node("Caption").text,
					"producer orders execute on resume with a local effect caption")
			await _screenshot("disturbance")
		if first_manifest == 0 and _main._runtime._emergence._can_manifest():
			first_manifest = tick
		if first_history == 0 and not _main._runtime.attended_speech_history().is_empty():
			first_history = tick
		for person: Dictionary in _main._runtime.camera_snapshot().contestants:
			ward_gestures += int(person.get("gesture") == &"raises_hands")
		if _main._runtime.outcome() == Runtime.Outcome.VICTORY:
			break
	var history := _main._runtime.attended_speech_history()
	var words: Array[String] = []
	for conversation: Dictionary in history:
		for line: Dictionary in conversation.lines:
			_check(line.source == Projector.HOUSE_AUDIO and line.location.room_id == STUDY
					and line.keys().size() == 4, "only attended Study dialogue appears in history")
			words.append(line.text)
	_check(words == ["I heard a phone ring.", "It was in the Parlor. I'd rather leave it alone.",
			"Could it just be a fault with the phone?"],
			"both casts preserve the full grounded Study exchange without unrelated speech")
	print("Disturbed %d: first manifestation %d; first attended speech %d; ward gestures %d; %s" %
			[_names.size(), first_manifest, first_history, ward_gestures, _state()])
	_check(first_manifest == 10 and first_history == 9,
			"disturbed replay has the same autonomous emergence and attended opener for both casts")
	_hud.get_node("TimeControls/History").button_pressed = true
	await _screenshot("history")
	if not _check(_main._runtime.outcome() == Runtime.Outcome.VICTORY,
			"same legal orders reach permanent residency with this cast"):
		await _abandon()
		return
	_check(_main._clock.current_tick() == 34 and _main._runtime.has_established_haunting()
			and _main._runtime.queue_telephone_ring() == 0,
			"only residency latches victory and intervention stops at once")
	_hud.get_node("TimeControls/History").button_pressed = false
	await _screenshot("victory")
	_press("TimeControls/Results")
	_check(_hud.get_node(RESULTS + "Outcome").text == "Victory", "results show definitive victory")
	await _screenshot("results")


func _abandon_and_restart() -> void:
	await _abandon()
	await _restart()


func _abandon() -> void:
	_press("TimeControls/Abandon")
	_hud.get_node("AbandonConfirmation").get_ok_button().pressed.emit()
	_check(_main._runtime.outcome() == Runtime.Outcome.ABANDONED and
			_hud.get_node(RESULTS + "Outcome").text == "Skirmish abandoned",
			"abandonment is an explicit and distinct result")
	await _screenshot("abandoned")


func _restart() -> void:
	_press(RESULTS + "NewSkirmish")
	await scene_changed
	_bind()
	_check(_main._runtime == null and _main._clock == null and _main._selected_room == &""
			and _main._pending_orders.is_empty() and _main._preparations.runtime_setup() == EMPTY_SETUP
			and _main._dossiers.size() == _names.size() and _main._scenario_seed == 21
			and _hud.get_node("Briefing").visible and not _hud.get_node("HistoryPanel").visible,
			"clean restart preserves only the selected fixture and pinned launch seed")
	await _screenshot("restart")


func _departure() -> void:
	_press(BRIEFING + "Continue")
	_press("PreparationControls/StartPaused")
	var id := C if _four else A
	var runtime := _main._runtime
	# A privileged witnessed staging cue isolates normal voluntary exit choice.
	# The replay above uses only permitted producer controls for victory.
	var cell: Vector3i = runtime._actors[id].cell
	var exit_route := House.route_to_exit(cell, &"front")
	runtime._actors[id].stay_motivation = 1
	runtime.perceive_event(cell, Runtime.Cue.STAGING_EVIDENCE, [id])
	_hud.get_node("TimeControls/Pause").button_pressed = false
	for step in exit_route:
		_main._process(STEP)
		var actor: Dictionary = runtime._actors.get(id, runtime._departed.get(id, {}))
		_check(actor.get("cell") == step, "departure walks the legal route one edge at a time")
		if step == exit_route[-2]:
			await _screenshot("approaching-exit")
	_check(runtime._actors.size() == _names.size() - 1 and runtime._departed.has(id)
			and not _main.get_node("Dollhouse")._contestant_markers.has(id)
			and runtime.outcome() == Runtime.Outcome.ACTIVE,
			"exit removes one camera target and does not end the season")
	await _screenshot("after-exit")
	print("Exit %d: %s" % [_names.size(), runtime._departed.get(id, {}).get("departure")])


func _test_parallel() -> void:
	var clock := Scheduler.new(21, 100, 2, 4)
	var runtime := _contact_fixture(clock, {A: [B], C: [D]}, true)
	runtime.focus_room(PARLOR)
	_offer(runtime, A, Runtime.Cue.TELEPHONE_RING)
	_offer(runtime, C, Runtime.Cue.ANOMALOUS_EVIDENCE)
	clock.advance(100)
	var heard := runtime.attended_speech_history()
	_check(heard.size() == 1 and heard[0].lines.size() == 1
			and heard[0].lines[0].text == "I heard a phone ring.",
			"two simultaneous disjoint pairs do not mask each other through walls")
	runtime.focus_room(STUDY)
	_check(runtime.attended_speech_history() == heard, "switching rooms cannot recover the missed opener")
	clock.advance(100)
	heard = runtime.attended_speech_history()
	_check(heard.size() == 2 and heard[1].lines.size() == 1
			and heard[1].lines[0].text == "I couldn't explain it."
			and _reporters(runtime, B) == [A] and _reporters(runtime, D) == [C]
			and _reporters(runtime, A).is_empty() and _reporters(runtime, C).is_empty()
			and runtime._actors[D].supernatural_belief > 0
			and runtime._actors[A].supernatural_belief == 0 and runtime._actors[B].supernatural_belief == 0,
			"focus captures only the new local fragment; both listeners receive only their own claim")


func _test_overlap() -> void:
	for contacts: Dictionary in [{A: [B], B: [A]}, {A: [B], C: [B]}]:
		var clock := Scheduler.new(21, 100, 2, 4)
		var runtime := _contact_fixture(clock, contacts)
		runtime.focus_room(PARLOR)
		for speaker: StringName in contacts:
			_offer(runtime, speaker, Runtime.Cue.TELEPHONE_RING if speaker == A
					else Runtime.Cue.ANOMALOUS_EVIDENCE)
		clock.advance(100)
		var sounds := runtime.take_audible_events()
		_check(sounds.size() == 1 and sounds[0].kind == &"indistinct_speech" and not sounds[0].has("text"),
				"reciprocal or same-listener contact masks both speakers on the local mic")
		clock.advance(200)
		_check(runtime.attended_speech_history().is_empty() and runtime._speech_actions.is_empty(),
				"overlap creates no words, replies, or repeated offers")
		for id: StringName in [A, B, C, D]:
			_check(_reporters(runtime, id).is_empty(), "neither recipients nor bystanders gain masked claims")

	var clock := Scheduler.new(21, 100, 2, 4)
	var runtime := _contact_fixture(clock, {A: [B]})
	runtime.focus_room(PARLOR)
	var listener: Dictionary = runtime._actors[B]
	listener.cell = Vector3i(-3, 0, 0)
	listener.activity = &"rest"
	listener.ordinary = {"target": listener.cell, "phase": Runtime.OrdinaryPhase.SUSTAIN,
		"remaining": 12, "holds_book": false}
	_offer(runtime, A, Runtime.Cue.TELEPHONE_RING)
	clock.advance(100)
	var partial := runtime.attended_speech_history()
	# The listener starts a real exit route while the opener is in progress.
	runtime._actors[B].stay_motivation = 1
	runtime.perceive_event(runtime._actors[B].cell, Runtime.Cue.STAGING_EVIDENCE, [B])
	clock.advance(100)
	_check(partial.size() == 1 and partial[0].lines.size() == 1
			and runtime.attended_speech_history() == partial and runtime._speech_actions.is_empty()
			and runtime._actors[B].activity == &"leave",
			"departing contact interrupts delivery without erasing the already attended fragment")
	clock.advance(2000)
	_check(runtime._departed.has(B) and not runtime._departed[B].memory.any(
			func(entry: Dictionary) -> bool: return entry.has("reported_by"))
			and _reporters(runtime, C).is_empty() and _reporters(runtime, D).is_empty(),
			"departure and nearby bystanders do not recover a truncated report")


func _test_bystanders() -> void:
	var clock := Scheduler.new(21, 100, 2, 4)
	var runtime := _contact_fixture(clock, {A: [B]})
	runtime.focus_room(PARLOR)
	_offer(runtime, A, Runtime.Cue.ANOMALOUS_EVIDENCE)
	clock.advance(200)
	var heard := runtime.attended_speech_history()
	_check(heard.size() == 1 and heard[0].lines.size() == 2
			and _reporters(runtime, B) == [A] and runtime._actors[B].supernatural_belief > 0
			and _reporters(runtime, C).is_empty() and _reporters(runtime, D).is_empty()
			and runtime._actors[C].supernatural_belief == 0 and runtime._actors[D].supernatural_belief == 0,
			"unmasked speech is captured by the mic but only its addressee appraises the claim")


func _contact_fixture(clock: Scheduler, contacts: Dictionary, split := false) -> Runtime:
	var cast: Dictionary[StringName, Dictionary] = {}
	for id: StringName in [A, B, C, D]:
		var cell := Vector3i(1, 0, 1) if split and id in [C, D] else Vector3i(-3, 0, 2)
		cast[id] = {"start_cell": cell}
	return Runtime.new(cast, clock, {}, contacts, {}, &"front", {},
			Projector.new([PARLOR, STUDY], [PARLOR, STUDY]))


func _offer(runtime: Runtime, speaker: StringName, cue: Runtime.Cue) -> void:
	runtime.perceive_event(runtime._actors[speaker].cell, cue, [speaker])
	# Hold the shared-cell opportunity after the initial physical reaction.
	runtime._actors[speaker].pending_cue = null


func _reporters(runtime: Runtime, id: StringName) -> Array:
	var reporters := []
	for entry: Dictionary in runtime._actors[id].memory:
		if entry.has("reported_by"):
			reporters.append(entry.reported_by)
	return reporters


func _test_counterplay() -> void:
	var wards := []
	var suppressed := []
	# With the Reading Room break, seed 22 gives Daniel both a lone attempt
	# and a later chance to ward with company in the four-person fixture.
	var seed := 22 if _four else 67
	var clock := Scheduler.new(seed, 100, 2, 4, func(entry: Dictionary) -> void:
		if entry.kind == &"ward_attempt":
			wards.append([entry.tick, entry.details.contestant_id, entry.details.reason])
		if entry.kind == &"entity_wait" and entry.details.reason == &"ward_active":
			suppressed.append(entry.tick)
	)
	var scenario := _main._scenario
	var runtime := Runtime.new(scenario.cast, clock, scenario.motives, scenario.trusted_contacts,
			{}, &"front", {"thermostat_rooms": [PARLOR]})
	# Hold the original first-knock opportunity for the paired ward assertions.
	runtime._emergence._check_interval = 1
	_check(runtime.queue_temperature(PARLOR, Runtime.Temperature.HOT) > 0, "heat order accepted")
	var success_tick := 87 if _four else 59
	for tick in range(success_tick + 8):
		clock.advance(100)
	_check(wards.has([success_tick, B, &"territorial_entity_suppressed"])
			and suppressed == range(success_tick + 1, success_tick + 9)
			and runtime._ward_until_tick == success_tick + 9,
			"local company allows eight quiet opportunities after a successful ward")
	_check(wards.has([16, B, &"alone"]),
			"an investigator cannot ward while alone")
	print("Counterplay %d seed %d Parlor heat at tick %d: wards %s; suppressions %s" %
			[_names.size(), seed, clock.current_tick(), wards, suppressed])


func _cells() -> Dictionary:
	var cells := {}
	for id: StringName in _main._runtime._actors:
		cells[id] = _main._runtime._actors[id].cell
	return cells


func _state() -> Dictionary:
	var conditions := {}
	for id: StringName in _main._runtime._actors:
		var actor: Dictionary = _main._runtime._actors[id]
		conditions[id] = {"stress": actor.stress, "belief": actor.supernatural_belief}
	return {"tick": _main._clock.current_tick(),
		"outcome": Runtime.Outcome.keys()[_main._runtime.outcome()], "conditions": conditions}


func _pick_person(id: StringName) -> void:
	var focus := _main._selected_room
	_main._dismiss_context()
	await physics_frame
	await physics_frame
	var world := _main.get_node("Dollhouse")
	var marker: Node3D = world._contestant_markers[id]
	var shape: CollisionShape3D = marker.get_node("PickBody/Shape")
	var point: Vector2 = world.screen_anchor(shape.global_position)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		event.position = point
		root.push_input(event, true)
	await physics_frame
	await physics_frame
	_check(_main._selected_contestant == id and _main._selected_room == focus,
			"visible target selects %s at %s without retuning (picked %s with focus %s)" % [
				id, marker.get_meta(&"cell"), _main._selected_contestant, _main._selected_room])
	_press("Interventions/Dossier")
	_check(_hud.get_node("DossierPanel").visible and
			_hud.get_node("DossierPanel/Scroll/Card/Name").text == _main._dossiers[id].name,
			"contextual dossier matches the selected participant: " + id)
	_press("DossierPanel/Scroll/Card/Close")


func _press(path: NodePath) -> void:
	_hud.get_node(path).pressed.emit()


func _screenshot(label: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await process_frame
	RenderingServer.force_draw(false)
	var path := "res://.godot/issue-168-%d-%s.png" % [_names.size(), label]
	_check(root.get_texture().get_image().save_png(path) == OK, "save " + path)


func _check(passed: bool, description: String) -> bool:
	if not passed:
		_failures += 1
		push_error("FAIL: " + description)
	return passed
