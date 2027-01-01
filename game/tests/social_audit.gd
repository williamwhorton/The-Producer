extends SceneTree
## #179: compare actual speech, attributed delivery and attended capture in Rowan House.

const House = preload("res://simulation/house_layout.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Preparations = preload("res://simulation/skirmish_preparations.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const MARA := &"test_a"
const DANIEL := &"test_b"


class RecordingProjector extends "res://observation/observation_projector.gd":
	var emitted: Array[Dictionary] = []

	func _capture_speech(events: Array[Dictionary], tick: int) -> void:
		# Observe source fragments even when the production projector cannot hear them.
		emitted.append_array(events.duplicate(true))
		super._capture_speech(events, tick)


var _failed := false


func _initialize() -> void:
	if not OS.has_feature("editor") or DisplayServer.get_name() != "headless":
		printerr("Run social_audit.gd headlessly from the Godot development project.")
		quit(1)
		return
	var loaded := Loader.load_file(Loader.DEFAULT_PATH)
	if not loaded.error.is_empty():
		printerr(loaded.error)
		quit(1)
		return
	var scenario := loaded.scenario as Dictionary
	for seed_value: int in [21, 22, 47]:
		_measure(scenario, seed_value, "quiet", 120)
		_measure(scenario, seed_value, "ring_after_4", 120)
	_measure(scenario, 21, "ring_at_start", 120)
	_measure(scenario, 21, "quiet", 37)
	_measure(scenario, 21, "five_orders", 37)
	if not _failed:
		print("PASS: Rowan House social audit, legal queued inputs and focus-independent simulation")
	quit(1 if _failed else 0)


func _measure(scenario: Dictionary, seed_value: int, input: String, ticks: int) -> void:
	var control := _play(scenario, seed_value, input, ticks, &"")
	var reports := {}
	for room: StringName in House.ROOMS:
		var focused := _play(scenario, seed_value, input, ticks, room)
		_check(control.trace == focused.trace and control.emitted == focused.emitted
			and control.outcome == focused.outcome, "room focus cannot change simulation or source speech")
		var lines: Array[Dictionary] = []
		for record: Dictionary in focused.history:
			lines.append_array(record.lines)
		var source_fragments: Array[Dictionary] = control.emitted
		var local_fragments := source_fragments.filter(func(event: Dictionary) -> bool:
			return House.room_at(event.cell) == room)
		# The measured Rowan House runs have no simultaneous local fragments.
		# Projection of synthetic overlaps is covered separately in live_observations.gd.
		var expected_lines: Array[Dictionary] = []
		for fragment: Dictionary in local_fragments:
			expected_lines.append({"tick": fragment.tick, "text": fragment.text,
				"location": {"room_id": room}, "source": RecordingProjector.HOUSE_AUDIO})
		_check(lines == expected_lines, "history contains exactly the captured ordinary words")
		if not focused.history.is_empty():
			reports[room] = focused.history
	for speed: Scheduler.Speed in Scheduler.Speed.values():
		var replay := _play(scenario, seed_value, input, ticks, &"study", speed, true)
		_check(control.trace == replay.trace and control.emitted == replay.emitted
			and control.outcome == replay.outcome and replay.history == reports.get(&"study", []),
			"equivalent ticks preserve decisions, speech and attended history at all speeds and across pauses")
	_check(control.history.is_empty(), "no focus means no attended words")

	var co_room_ticks := 0
	var ring_contact_break_ticks: Array[int] = []
	var last_ring_memory_tick := 0
	var orders := 0
	var events: Array[Dictionary] = []
	var deliveries: Array[Dictionary] = []
	var cue_counts := {}
	for event: Dictionary in control.trace:
		var details: Dictionary = event.details
		match event.kind:
			&"contestant_state":
				var mara: Dictionary = details.active.get(MARA, {})
				var daniel: Dictionary = details.active.get(DANIEL, {})
				if event.tick > 0 and not mara.is_empty() and not daniel.is_empty():
					var room := House.room_at(mara.cell)
					var same_room := room != &"" and room == House.room_at(daniel.cell)
					co_room_ticks += int(same_room)
					for entry: Dictionary in mara.memory:
						if entry.cue == Runtime.Cue.TELEPHONE_RING and not entry.has("reported_by"):
							last_ring_memory_tick = event.tick
							if (same_room and mara.route.is_empty() and mara.pending_cue == null
									and DANIEL not in entry.get("shared_with", [])):
								ring_contact_break_ticks.append(event.tick)
							break
				for delivery: Dictionary in deliveries:
					var listener: Dictionary = details.active[delivery.listener]
					delivery["listener_memory"] = listener.memory.back()
					delivery["listener_belief"] = listener.supernatural_belief
					delivery["listener_suspicion"] = listener.staging_suspicion
				deliveries.clear()
			&"live_trigger":
				orders += int(details.accepted)
			&"perception":
				cue_counts[details.cue] = cue_counts.get(details.cue, 0) + 1
				if details.cue == "TELEPHONE_RING":
					events.append(event)
			&"decision":
				if details.reason != &"ordinary_routine":
					events.append({"tick": event.tick, "kind": event.kind, "details": {
						"contestant_id": details.contestant_id, "reason": details.reason,
						"cue": "" if details.cue == null else Runtime.Cue.keys()[details.cue.kind]}})
			&"shared_evidence":
				events.append(event)
				deliveries.append(details)
	_check(orders == {"quiet": 0, "ring_after_4": 1, "ring_at_start": 1, "five_orders": 5}[input],
		"all expected live orders were accepted")
	_check((control.outcome == Runtime.Outcome.VICTORY) == (input == "five_orders"),
		"#49 replay reaches victory; quieter samples stay active")
	var emitted: Array[Dictionary] = []
	for fragment: Dictionary in control.emitted:
		emitted.append({"tick": fragment.tick, "room": House.room_at(fragment.cell), "text": fragment.text})
	print(JSON.stringify({"seed": seed_value, "input": input, "ticks": ticks,
		"outcome": Runtime.Outcome.keys()[control.outcome], "accepted_orders": orders,
		"co_room_ticks": co_room_ticks, "last_ring_memory_tick": last_ring_memory_tick,
		"ring_contact_break_ticks": ring_contact_break_ticks, "perception_events": cue_counts, "events": events,
		"source_fragments": emitted, "attended_by_mic_room": reports}))


func _play(scenario: Dictionary, seed_value: int, input: String, ticks: int, mic: StringName,
		speed := Scheduler.Speed.NORMAL, insert_pauses := false) -> Dictionary:
	var trace: Array[Dictionary] = []
	var timing: Dictionary = scenario.timing
	var clock := Scheduler.new(seed_value, timing.normal_tick_usec, timing.fast_multiplier,
		timing.very_fast_multiplier, Callable.create(trace, &"append"), timing.slow_divisor)
	clock.set_speed(speed)
	var elapsed: int = [timing.normal_tick_usec, timing.normal_tick_usec / timing.fast_multiplier,
		timing.normal_tick_usec / timing.very_fast_multiplier, timing.normal_tick_usec * timing.slow_divisor][speed]
	var preparations := Preparations.new()
	if input != "quiet":
		preparations.set_prepared(&"phone", &"parlor", true)
	if input == "five_orders":
		for room: StringName in [&"parlor", &"study"]:
			for effect: StringName in [&"thermostat", &"floorboards", &"bulb"]:
				preparations.set_prepared(effect, room, true)
	var projector := RecordingProjector.new(scenario.surveillance.camera_rooms, House.ROOMS.keys())
	var runtime := Runtime.new(scenario.cast, clock, scenario.motives, scenario.trusted_contacts, {},
		scenario.parameters.required_exit_id, preparations.runtime_setup(), projector,
		scenario.parameters.additional_reading_spots)
	runtime.focus_room(mic)
	if input == "five_orders":
		# Preserve the short #49 outcome for the controlled speech comparison.
		runtime._emergence._check_interval = 1
		runtime._emergence._anchor_threshold = 24
		runtime.queue_temperature(&"parlor", Runtime.Temperature.HOT)
		runtime.queue_temperature(&"study", Runtime.Temperature.HOT)
		runtime.queue_telephone_ring()
		runtime.queue_bulb_pop(&"parlor")
		runtime.queue_bulb_pop(&"study")
	for tick in ticks:
		if (input == "ring_at_start" and tick == 0) or (input == "ring_after_4" and tick == 4):
			runtime.queue_telephone_ring()
		if insert_pauses and tick in [4, 9, 11, 15, 60, 82]:
			var history := runtime.attended_speech_history()
			clock.set_paused(true)
			clock.advance(elapsed * 10)
			_check(clock.current_tick() == tick and history == runtime.attended_speech_history(),
				"paused playback never delivers words or advances the clock")
			clock.set_paused(false)
		clock.advance(elapsed)
		runtime.take_audible_events()
	return {"trace": trace, "emitted": projector.emitted, "history": runtime.attended_speech_history(),
		"outcome": runtime.outcome()}


func _check(passed: bool, description: String) -> void:
	if not passed:
		_failed = true
		push_error("FAIL: " + description)
