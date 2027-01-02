extends SceneTree
## #213/#255: drive the shipping scene with deterministic Normal-speed frame budgets.
## Private trace and projection samples are available only in the headless editor.

const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const House = preload("res://simulation/house_layout.gd")
const Scene = preload("res://main.tscn")

const SEEDS := [21, 22, 47]
const OPENINGS := ["quiet", "low", "concentrated"]
const CASES := OPENINGS + ["heat_on", "heat_off", "spaced"]
const PROFILES := ["baseline", "half_calendar", "long_anchor", "pre_255", "per_tick"]
const HISTORICAL_PROFILES := ["half_calendar", "long_anchor"]
const ROOMS := [&"parlor", &"study"]
const HORIZON_USEC := 3_600_000_000
const RING_AFTER_TICK := 24
const DOLL_CELL := Vector3i(-3, 0, 1)
const COOL_AFTER_TICK := 60
const SPACED_ORDERS := {
	24: [[&"parlor", &"ring"]],
	1425: [[&"parlor", &"hot"], [&"study", &"hot"]],
	1605: [[&"parlor", &"comfortable"], [&"study", &"comfortable"]],
	3225: [[&"parlor", &"hot"], [&"study", &"hot"], [&"parlor", &"ring"]],
	3345: [[&"parlor", &"pop_bulb"]],
	3465: [[&"study", &"pop_bulb"], [&"parlor", &"ring"]],
	6825: [[&"parlor", &"comfortable"], [&"study", &"comfortable"]],
}

var _main: Main
var _verbose := false
var _facts := {}
var _actors := {}
var _first := {}
var _counts := {}
var _roll_ticks: Array[int] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	if not OS.has_feature("editor") or DisplayServer.get_name() != "headless":
		printerr("Run this trace in the headless Godot development editor.")
		quit(1)
		return
	var args := OS.get_cmdline_user_args()
	args.erase("--rowan-house-four")
	if not args.is_empty() and args[0] == "--matrix" and args.size() <= 3 \
			and (args.size() < 2 or args[1] in PROFILES) \
			and (args.size() < 3 or args[2] in CASES):
		var profile := "baseline" if args.size() == 1 else args[1]
		var cases := CASES if args.size() < 3 else [args[2]]
		for seed_value: int in SEEDS:
			for case_name: String in cases:
				if not _replay(seed_value, case_name, profile):
					quit(1)
					return
		quit()
		return
	if not args.is_empty():
		if (args.size() != 4 or args[0] != "--trace" or not args[1].is_valid_int()
				or args[2] not in CASES or args[3] not in PROFILES):
			printerr("Usage: -- --matrix [PROFILE [CASE]] OR --trace SEED CASE PROFILE (optional --rowan-house-four)")
			quit(1)
			return
		_verbose = true
		quit(0 if _replay(args[1].to_int(), args[2], args[3]) else 1)
		return
	for seed_value: int in SEEDS:
		for case_name: String in OPENINGS:
			if not _replay(seed_value, case_name, "baseline"):
				quit(1)
				return
		for profile: String in HISTORICAL_PROFILES:
			if not _replay(seed_value, "concentrated", profile):
				quit(1)
				return
		if not _replay(seed_value, "low", "half_calendar"):
			quit(1)
			return
	quit()


func _replay(seed_value: int, case_name: String, profile: String) -> bool:
	_actors = {}
	_first = {}
	_counts = {}
	_roll_ticks.clear()
	_facts = {"seed": seed_value, "case": case_name, "profile": profile}
	_main = Scene.instantiate()
	root.add_child(_main)
	_main.set_process(false)
	var result := _drive(seed_value, case_name, profile)
	_main._clock._trace_sink = Callable()
	_main._clock.close_live_triggers()
	_main._clock._events.clear()
	_main.free()
	return result


func _drive(seed_value: int, case_name: String, profile: String) -> bool:
	_main._scenario_seed = seed_value
	var timing: Dictionary = _main._scenario.timing
	_facts["cast_size"] = _main._scenario.cast.size()
	if profile == "half_calendar":
		timing.calendar_seconds_per_tick /= 2
	var tick_usec: int = timing.normal_tick_usec
	if case_name in ["low", "concentrated", "spaced"]:
		_main._preparations.set_prepared(&"phone", &"parlor", true)
	if case_name in ["concentrated", "spaced", "heat_on", "heat_off"]:
		for room: StringName in ROOMS:
			_main._preparations.set_prepared(&"thermostat", room, true)
			if case_name in ["concentrated", "spaced"]:
				for effect: StringName in [&"floorboards", &"bulb"]:
					_main._preparations.set_prepared(effect, room, true)
	if case_name in ["low", "spaced"]:
		_main._change_kit(&"doll", true)
	_main._start_skirmish(true)
	var runtime := _main._runtime
	var clock := _main._clock
	var emergence := runtime._emergence
	if profile == "long_anchor":
		emergence._anchor_threshold *= 4
	if profile in ["pre_255", "per_tick"]:
		emergence._check_interval = 1
	if profile == "pre_255":
		emergence._anchor_threshold = 24
	_facts.merge({"timing": timing, "anchor_threshold": emergence._anchor_threshold,
		"check_interval": emergence._check_interval, "boards": runtime._natural_creaky_cells.keys()})
	clock._trace_sink = _observe
	runtime._trace_state()
	if not _require(emergence._entity.is_empty() and emergence._room_energy.is_empty(),
			"opening must be unhaunted and have no stored energy"):
		return false

	var victory: Array[int] = []
	runtime.haunting_established.connect(func() -> void: victory.append(_main._clock.current_tick()))
	if case_name in ["concentrated", "heat_on", "heat_off"]:
		for room: StringName in ROOMS:
			_order(room, &"hot")
	if case_name == "concentrated":
		_order(&"parlor", &"ring")
		for room: StringName in ROOMS:
			_order(room, &"pop_bulb")
	_main._select_target(&"study", &"room", Vector3.ZERO)
	_main._process(10.0)
	if not _require(clock.current_tick() == 0, "paused opening must not execute orders"):
		return false
	_main.get_node("HouseHUD").set_paused(false)

	var active_usec := 0
	var peak_energy := 0
	var peak_anchor := 0
	var energy := 0
	var checkpoints: Array[Dictionary] = []
	var cpu_start := Time.get_ticks_usec()
	while active_usec < HORIZON_USEC and runtime.outcome() == Runtime.Outcome.ACTIVE:
		var before := clock.current_tick()
		if case_name == "low" and before == RING_AFTER_TICK:
			_order(&"parlor", &"ring")
		if case_name == "heat_off" and before == COOL_AFTER_TICK:
			for room: StringName in ROOMS:
				_order(room, &"comfortable")
		if case_name == "spaced":
			for order: Array in SPACED_ORDERS.get(before, []):
				_order(order[0], order[1])
		_main._process(tick_usec / 1_000_000.0)
		active_usec += tick_usec
		energy = 0
		for value: int in emergence._room_energy.values():
			energy += value
		peak_energy = maxi(peak_energy, energy)
		peak_anchor = maxi(peak_anchor, emergence._entity.get("anchoring", 0))
		if _verbose:
			print(JSON.stringify({"kind": "psychic_sample", "tick": clock.current_tick(),
				"calendar": _main._calendar.label_at_tick(clock.current_tick()),
				"room_energy": emergence._room_energy, "anchoring": emergence._entity.get("anchoring")}))
		if _main._checkpoint_open:
			var boundary := clock.current_tick()
			var snapshot := runtime.camera_snapshot()
			_main._open_nightly_preparation()
			_main._process(300.0)
			if not _require(clock.current_tick() == boundary and runtime.camera_snapshot() == snapshot,
					"nightly deliberation must preserve clock and world"):
				return false
			var stage := case_name in ["low", "spaced"] and checkpoints.is_empty()
			if stage:
				var occupied: bool = snapshot.contestants.any(func(row: Dictionary) -> bool:
					return row.location.cell == DOLL_CELL)
				if not _require(not occupied, "the scripted doll placement must be unoccupied"):
					return false
				_main._begin_preparation_drag(&"doll", Vector2.ZERO)
				_main._propose_doll({"cell": DOLL_CELL, "on_furniture": false,
					"position": _main.get_node("Dollhouse")._cell_center(DOLL_CELL)})
			_main._confirm_nightly_preparation(&"doll" if stage else &"skip")
			if not _require(not _main._checkpoint_open and (not stage or not runtime.can_stage_doll()),
					"nightly choice must commit once and resume"):
				return false
			checkpoints.append({"tick": boundary, "choice": "doll" if stage else "skip",
				"window_end_tick": _main._calendar.tick_at_second(_main._preparation_end_second)})
	var headless_ms := (Time.get_ticks_usec() - cpu_start) / 1000.0
	var tick := clock.current_tick()
	var expected_orders: int = {"quiet": 0, "low": 1, "concentrated": 5,
		"heat_on": 2, "heat_off": 4 if tick > COOL_AFTER_TICK else 2, "spaced": 0}[case_name]
	if case_name == "spaced":
		for queued_after: int in SPACED_ORDERS:
			if queued_after < tick:
				expected_orders += SPACED_ORDERS[queued_after].size()
	if not _require(tick * tick_usec == active_usec and _counts.get("accepted_order", 0) == expected_orders,
			"exact Normal-speed tick budget and all expected orders"):
		return false
	if not _require((victory == [tick] and _main.get_node("HouseHUD/TimeControls/Results").visible)
			if emergence._has_resident() else victory.is_empty(),
			"residency and player victory must resolve together"):
		return false

	var gaps := {}
	for index in range(1, _roll_ticks.size()):
		_count(gaps, str(_roll_ticks[index] - _roll_ticks[index - 1]))
	_facts.merge({"tick": tick, "calendar": _main._calendar.label_at_tick(tick),
		"calendar_elapsed_seconds": tick * timing.calendar_seconds_per_tick,
		"normal_active_seconds": active_usec / 1_000_000.0, "headless_elapsed_ms": headless_ms,
		"first": _first, "counts": _counts, "roll_gap_ticks": gaps, "actors": _actors,
		"peak_energy": peak_energy, "peak_anchor": peak_anchor, "checkpoints": checkpoints,
		"final_energy": energy,
		"outcome": Runtime.Outcome.keys()[runtime.outcome()],
		"victory_tick": victory.front() if not victory.is_empty() else null})
	print(JSON.stringify(_facts))
	return true


func _order(room: StringName, action: StringName) -> void:
	_main._select_target(room, &"room", Vector3.ZERO)
	_main._confirm_action(action)


func _observe(entry: Dictionary) -> void:
	var data: Dictionary = entry.details
	var kind: StringName = entry.kind
	match kind:
		&"contestant_state":
			_sample_actors(entry.tick, data.active)
			# The production scene consumes the current projector batch after
			# the world tick. Read it without changing delivery or mic focus.
			for sound: Dictionary in _main._runtime._observations._pending_sounds:
				_mark("mic:" + sound.kind, {"tick": entry.tick, "details": sound})
			for flash: Dictionary in _main._runtime._observations._pending_flashes:
				_mark("camera:bulb_flash", {"tick": entry.tick, "details": flash})
		&"floorboard_creak":
			var source := "overlap" if data.natural and data.prepared else (
				"natural" if data.natural else "installed")
			_mark("creak:" + source, entry)
		&"perception":
			_mark("cue:" + data.cue, entry)
		&"decision":
			_mark("decision:" + data.reason, entry)
		&"ordinary_finished":
			_mark("ordinary:" + data.outcome, entry)
		&"live_trigger":
			if data.accepted:
				_mark("accepted_order", entry)
		&"emergence_check":
			_roll_ticks.append(entry.tick)
			_mark(kind, entry)
		&"entity_anchoring":
			_mark("anchor_increase" if data.score > _facts.get("last_anchor", 0) else "anchor_loss", entry)
			_facts["last_anchor"] = data.score
			if data.permanent:
				_mark("resident", entry)
		&"bulb_popped", &"entity_emerged", &"entity_action", &"ward_attempt", &"shared_evidence":
			_mark(kind, entry)
		&"entity_wait":
			_mark("entity_wait:" + data.reason, entry)
	if _verbose and kind not in [&"autonomous_event", &"random_draw", &"contestant_state"]:
		print(JSON.stringify(entry))


func _sample_actors(tick: int, active: Dictionary) -> void:
	var visible := {}
	for row: Dictionary in _main._runtime.camera_snapshot().contestants:
		visible[row.contestant_id] = row.activity
	for id: StringName in _main._scenario.cast:
		var actor: Dictionary = active.get(id, {})
		var sample: Dictionary = _actors.get_or_add(id, {"room": "", "dwell_run": 0,
			"room_ticks": {}, "longest_dwell_ticks": {}, "camera_ticks": {}, "peak_stress": 0,
			"peak_thermal_load": 0, "peak_fear": 0})
		var room := House.room_at(actor.cell) if not actor.is_empty() else &""
		if sample.room != room:
			sample.room = room
			sample.dwell_run = 0
		if tick > 0 and room != &"":
			sample.dwell_run += 1
			_count(sample.room_ticks, room)
			sample.longest_dwell_ticks[room] = maxi(
				sample.longest_dwell_ticks.get(room, 0), sample.dwell_run)
		if tick > 0 and visible.has(id):
			_count(sample.camera_ticks, visible[id])
		sample.peak_stress = maxi(sample.peak_stress, actor.get("stress", 0))
		sample.peak_thermal_load = maxi(sample.peak_thermal_load, actor.get("thermal_load", 0))
		sample.peak_fear = maxi(sample.peak_fear, actor.get("fear", 0))
		if _verbose:
			print(JSON.stringify({"tick": tick, "kind": "participant_sample", "id": id,
				"room": room, "activity": visible.get(id), "stress": actor.get("stress"),
				"thermal_load": actor.get("thermal_load"), "fear": actor.get("fear")}))


func _mark(kind: StringName, entry: Dictionary) -> void:
	_count(_counts, kind)
	_first.get_or_add(kind, entry)
	if _verbose and (kind.begins_with("mic:") or kind.begins_with("camera:")):
		print(JSON.stringify({"kind": kind, "tick": entry.tick, "details": entry.details}))


func _count(counts: Dictionary, kind: StringName) -> void:
	counts[kind] = counts.get(kind, 0) + 1


func _require(condition: bool, message: String) -> bool:
	if not condition:
		push_error("%s: %s" % [_facts, message])
	return condition
