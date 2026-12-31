extends SceneTree
## #172: replay the authored opening with production inputs and an opt-in trace.

const Main = preload("res://main.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Scheduler = preload("res://simulation/event_scheduler.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const House = preload("res://simulation/house_layout.gd")
const Preparations = preload("res://simulation/skirmish_preparations.gd")
const Projector = preload("res://observation/observation_projector.gd")

const SEEDS := [0, 1, 21, 22, 42, 20261217]
const CASES := ["untouched", "installed_idle", "ring_only", "five_orders"]
const ROOMS := [&"parlor", &"study"]
const TICKS := 240


func _initialize() -> void:
	if not OS.has_feature("editor") or DisplayServer.get_name() != "headless":
		printerr("Run this investigation in the headless Godot development editor.")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	if not args.is_empty() and (args.size() != 3 or args[0] != "--trace"
			or not args[1].is_valid_int() or args[2] not in CASES):
		printerr("Usage: -- --trace SEED CASE (untouched, installed_idle, ring_only, five_orders)")
		quit(1)
		return
	var loaded := Loader.load_file(Loader.DEFAULT_PATH)
	if not loaded.error.is_empty():
		printerr(loaded.error)
		quit(1)
		return

	var seeds := SEEDS if args.is_empty() else [args[1].to_int()]
	var cases := CASES if args.is_empty() else [args[2]]
	for seed_value: int in seeds:
		for case_name: String in cases:
			if not _replay(loaded.scenario, seed_value, case_name, not args.is_empty()):
				quit(1)
				return
	quit()


func _replay(scenario: Dictionary, seed_value: int, case_name: String, verbose: bool) -> bool:
	var setup := Preparations.new()
	for effect: StringName in Preparations.SITES:
		if case_name == "untouched" or (case_name == "ring_only" and effect != &"phone"):
			continue
		# Preserve the historical Parlor/Study loadout for trace comparison.
		for room: StringName in ([&"parlor"] if effect == &"phone" else [&"parlor", &"study"]):
			if not setup.set_prepared(effect, room, true):
				printerr("Invalid preparation site: %s/%s" % [effect, room])
				return false

	# Match main.gd's start inputs, adding only the #43 sink and read-only probes.
	var trace: Array[Dictionary] = []
	var clock := Scheduler.new(seed_value, Main.TICK_USEC, Main.FAST_RATE,
			Main.VERY_FAST_RATE, trace.append)
	var mic := Projector.new(scenario.surveillance.camera_rooms, House.ROOMS.keys())
	var runtime := Runtime.new(scenario.cast, clock, scenario.motives, scenario.trusted_contacts,
			{}, scenario.parameters.required_exit_id, setup.runtime_setup(), mic,
			scenario.parameters.additional_reading_spots)
	var victory_ticks: Array[int] = []
	runtime.haunting_established.connect(func() -> void: victory_ticks.append(clock.current_tick()))
	var initial := _psychic_state(runtime)
	# Study focus samples authorized evidence. It is not a simulation input.
	mic.focus_room(&"study")
	if not _queue_orders(runtime, clock, case_name):
		printerr("Could not queue the requested intervention.")
		return false

	var heard: Array[Dictionary] = []
	var state_by_tick: Array[Dictionary] = []
	var peak_energy := 0
	var wall_start := Time.get_ticks_usec()
	for tick in range(1, TICKS + 1):
		clock.advance(Main.TICK_USEC)
		heard.append_array(runtime.take_audible_events())
		var state := _psychic_state(runtime)
		peak_energy = maxi(peak_energy, state.energy)
		if verbose:
			state["room_energy"] = runtime._emergence._room_energy.duplicate()
			state_by_tick.append({"tick": tick, "kind": "psychic_state", "details": state})
	var wall_ms := (Time.get_ticks_usec() - wall_start) / 1000.0

	var summary := {
		"case": case_name, "seed": seed_value, "initial": initial,
		"ticks": clock.current_tick(), "sim_seconds": TICKS * Main.TICK_USEC / 1_000_000.0,
		"normal_wall_seconds_nominal": TICKS * Main.TICK_USEC / 1_000_000.0,
		"headless_replay_ms_measured": wall_ms,
		"accepted_orders": trace.filter(func(entry: Dictionary) -> bool:
			return entry.kind == &"live_trigger" and entry.details.accepted).size(),
		"first_check": _first(trace, &"emergence_check"),
		"first_emergence": _first(trace, &"entity_emerged"),
		"first_knock": _first(trace, &"entity_action"),
		"first_anchor": _first(trace, &"entity_anchoring"),
		"victory_tick": victory_ticks.front() if not victory_ticks.is_empty() else null,
		"end_outcome": Runtime.Outcome.keys()[runtime.outcome()],
		"peak_energy": peak_energy, "end": _psychic_state(runtime),
		"peak_stress": _peak_condition(trace, &"stress"), "peak_fear": _peak_condition(trace, &"fear"),
		"first_book": _first(trace, &"book_retrieved").get("tick"),
		"study_mic_first_tick_by_sound": {},
	}
	for event: Dictionary in heard:
		summary.study_mic_first_tick_by_sound.get_or_add(event.kind, event.tick)
	print(JSON.stringify(summary))
	if verbose:
		for entry: Dictionary in trace:
			print(JSON.stringify(entry))
		for entry: Dictionary in state_by_tick:
			print(JSON.stringify(entry))
		for event: Dictionary in heard:
			print(JSON.stringify({"tick": event.tick, "kind": "audible", "details": event}))
	return true


func _queue_orders(runtime: Runtime, clock: Scheduler, case_name: String) -> bool:
	if case_name not in ["ring_only", "five_orders"]:
		return true
	clock.set_paused(true)
	var orders: Array[int] = []
	if case_name == "five_orders":
		for room: StringName in ROOMS:
			orders.append(runtime.queue_temperature(room, Runtime.Temperature.HOT))
	orders.append(runtime.queue_telephone_ring())
	if case_name == "five_orders":
		for room: StringName in ROOMS:
			orders.append(runtime.queue_bulb_pop(room))
	clock.set_paused(false)
	return 0 not in orders


func _psychic_state(runtime: Runtime) -> Dictionary:
	var emergence := runtime._emergence
	var total := 0
	for energy: int in emergence._room_energy.values():
		total += energy
	return {
		"energy": total, "entity": not emergence._entity.is_empty(),
		"anchoring": emergence._entity.get("anchoring"), "resident": emergence._has_resident(),
	}


func _first(trace: Array[Dictionary], kind: StringName) -> Dictionary:
	for entry: Dictionary in trace:
		if entry.kind == kind:
			return entry
	return {}


func _peak_condition(trace: Array[Dictionary], field: StringName) -> int:
	var peak := 0
	for entry: Dictionary in trace:
		if entry.kind == &"contestant_state":
			for actor: Dictionary in entry.details.active.values():
				peak = maxi(peak, actor[field])
	return peak
