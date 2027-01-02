extends "res://tests/strategic_pacing_trace.gd"
## #283: paired economy playtests using unmodified Rowan House fixtures.
## Diagnostic JSON is development-only. Run once per cast.

const Catalogue = preload("res://simulation/intervention_catalogue.gd")
const Ledger = preload("res://simulation/intervention_ledger.gd")
const Preparations = preload("res://simulation/skirmish_preparations.gd")
const Controls = preload("res://tests/fixtures/gameplay_controls.gd")

const LOADOUTS := ["quiet", "silent", "kit_near", "kit_spread", "installed_near", "installed_spread"]
const PARLOR := &"parlor"
const PARLOR_DOLL := Vector3(-2.72, 0.445, -0.75)
const STUDY_DOLL := Vector3(0.5, 0, 1)

var _hud: CanvasLayer
var _result := {}


func _run() -> void:
	if not OS.has_feature("editor"):
		quit(1)
		return
	if DisplayServer.get_name() != "headless":
		if "--gui-pace" in OS.get_cmdline_user_args():
			await _measure_gui_pace()
			return
		printerr("Run the matrix headlessly or use --gui-pace for a rendered Normal-speed sample.")
		quit(1)
		return
	var seeds := SEEDS.duplicate()
	for argument: String in OS.get_cmdline_user_args():
		if argument.begins_with("--seed="):
			var value := argument.trim_prefix("--seed=")
			if not value.is_valid_int() or value.to_int() not in SEEDS:
				printerr("Choose --seed=21, --seed=22 or --seed=47.")
				quit(1)
				return
			seeds = [value.to_int()]
	var adapted := {}
	for seed_value: int in seeds:
		var quiet := {}
		for loadout: String in LOADOUTS:
			if not _replay(seed_value, loadout, "baseline"):
				quit(1)
				return
			if loadout == "quiet":
				quiet = _result
			elif loadout == "silent" and not _require(
					_result.behavior == quiet.behavior and _result.haunting == quiet.haunting,
					"dormant remote installations alone must not affect behavior or haunting"):
				quit(1)
				return
			if loadout == "kit_spread":
				adapted = _result
	# Repeat one complete adapted scenario in a fresh scene and compare all
	# measured behavior, observations, inventory transitions and outcomes.
	if not _replay(seeds.back(), "kit_spread", "baseline") or not _require(
			_result == adapted, "same seed and plan must reproduce the measured run"):
		quit(1)
		return
	print("PASS: paired economy matrix and deterministic replay (%d participants)" % _result.cast_size)
	quit()


func _measure_gui_pace() -> void:
	_main = Scene.instantiate()
	root.add_child(_main)
	_main._scenario_seed = 21
	_main._start_skirmish(true)
	var hud := _main.get_node("HouseHUD")
	var clock := _main._clock
	await RenderingServer.frame_post_draw
	var started := Time.get_ticks_msec()
	hud.set_paused(false)
	while clock.current_tick() < 60 and Time.get_ticks_msec() - started < 45_000:
		await process_frame
	hud.set_paused(true)
	var live_ms := Time.get_ticks_msec() - started
	var tick := clock.current_tick()
	var calendar := _main._calendar.label_at_tick(tick)
	started = Time.get_ticks_msec()
	await create_timer(5.0, true, false, true).timeout
	print(JSON.stringify({"cast_size": _main._scenario.cast.size(), "tick": tick,
		"normal_wall_ms": live_ms, "calendar": calendar,
		"paused_wall_ms": Time.get_ticks_msec() - started, "paused_tick": clock.current_tick()}))
	quit(0 if _require(tick >= 60 and clock.current_tick() == tick,
			"rendered Normal-speed progression and real-time pause") else 1)


func _drive(seed_value: int, loadout: String, _profile: String) -> bool:
	var started := Time.get_ticks_msec()
	_main._scenario_seed = seed_value
	_hud = _main.get_node("HouseHUD")
	var kit_heavy := loadout.begins_with("kit")
	var disturbed := kit_heavy or loadout.begins_with("installed")
	var spread := loadout.ends_with("spread")
	var second_zone := &"landing" if spread else &"study"
	var extra_bulbs := [&"dining", &"reading_room"] if spread else [&"dining", &"kitchen"]
	var preparations := _main._preparations
	if loadout != "quiet":
		if not (_install(&"phone", PARLOR) and _install(&"thermostat", PARLOR)
				and _install(&"thermostat", second_zone) and _install(&"bulb", PARLOR)
				and _install(&"bulb", second_zone)):
			return false
	if disturbed:
		var board := House.STAIR_CREAK_CELL if spread else Vector3i(-2, 0, 0)
		if not _require(preparations.set_prepared_at(&"floorboards", board, true), "prepared board"):
			return false
		if kit_heavy:
			_main._change_kit(&"doll", true)
			_main._change_kit(&"bulb", true)
		else:
			for room: StringName in extra_bulbs:
				if not _install(&"bulb", room):
					return false
	var initial := preparations.ledger.snapshot()
	if disturbed and not _require(initial.points_left == 1 and initial.kit_used == (3 if kit_heavy else 0),
			"matched 22-point loadouts must differ in retained vs installed equipment"):
		return false

	_main._start_skirmish(true)
	_main._select_target(&"study", &"room", Vector3.ZERO)
	var runtime := _main._runtime
	var clock := _main._clock
	var emergence := runtime._emergence
	clock._trace_sink = _observe
	runtime._trace_state()
	if not _require(emergence._entity.is_empty() and emergence._room_energy.is_empty(),
			"Rowan House begins unhaunted"):
		return false
	var victory: Array[int] = []
	runtime.haunting_established.connect(func() -> void: victory.append(clock.current_tick()))
	_main._process(10.0)
	if not _require(clock.current_tick() == 0, "paused start must preserve the clock"):
		return false
	_hud.set_paused(false)

	# The same intervention timings apply to both positions; extra purchased
	# bulbs can only be used by the installed-heavy plan.
	var orders := {
		24: [[PARLOR, &"ring"]],
		120: [[PARLOR, &"pop_bulb"], [second_zone, &"pop_bulb"]],
		600: [[PARLOR, &"hot"], [second_zone, &"hot"]],
		616: [[PARLOR, &"comfortable"], [second_zone, &"comfortable"]],
		1450: [[PARLOR if kit_heavy else extra_bulbs[0], &"pop_bulb"], [PARLOR, &"ring"]],
	}
	if not kit_heavy:
		orders[3250] = [[extra_bulbs[1], &"pop_bulb"]]
	var expected_orders := 0
	var active_usec := 0
	var peak_energy := 0
	var peak_anchor := 0
	var nights: Array[Dictionary] = []
	var tick_usec: int = _main._scenario.timing.normal_tick_usec
	while active_usec < HORIZON_USEC and runtime.outcome() == Runtime.Outcome.ACTIVE:
		var before := clock.current_tick()
		if disturbed:
			for order: Array in orders.get(before, []):
				if not _require(Controls.issue_order(_hud, order[0], order[1]), "unavailable order %s" % [order]):
					return false
				expected_orders += 1
		_main._process(tick_usec / 1_000_000.0)
		active_usec += tick_usec
		var energy := 0
		for value: int in emergence._room_energy.values():
			energy += value
		peak_energy = maxi(peak_energy, energy)
		peak_anchor = maxi(peak_anchor, emergence._entity.get("anchoring", 0))
		if not nights.is_empty() and clock.current_tick() == nights.back().window_end_tick:
			if not _require(_main._preparation_end_second == 0 or runtime.has_established_haunting(),
					"the nightly window must finish through ordinary ticks"):
				return false
		if _main._checkpoint_open:
			var night := _night(nights.size(), kit_heavy, spread)
			if night.is_empty():
				return false
			nights.append(night)

	var tick := clock.current_tick()
	var final_stock := preparations.ledger.snapshot()
	if not _require(tick * tick_usec == active_usec and _counts.get("accepted_order", 0) == expected_orders
			and _conserved(initial, final_stock), "clock, orders and fixed stock must reconcile"):
		return false
	if not _require((victory == [tick] and _hud.get_node("TimeControls/Results").visible)
			if emergence._has_resident() else victory.is_empty(), "same-tick residency and victory"):
		return false
	_result = {"seed": seed_value, "loadout": loadout, "cast_size": _main._scenario.cast.size(),
		"tick": tick, "calendar": _main._calendar.label_at_tick(tick),
		"normal_active_seconds": active_usec / 1_000_000.0,
		"initial": _stock_counts(initial), "final": _stock_counts(final_stock), "nights": nights,
		"behavior": {"counts": _counts, "first": _first, "actors": _actors},
		"haunting": {"peak_energy": peak_energy, "peak_anchor": peak_anchor,
			"outcome": Runtime.Outcome.keys()[runtime.outcome()], "victory": victory}}
	print(JSON.stringify(_result.merged({"headless_elapsed_ms": Time.get_ticks_msec() - started})))
	return true


func _install(effect: StringName, room: StringName) -> bool:
	return _require(_main._preparations.set_prepared(effect, room, true),
			"cannot install %s in %s" % [effect, room])


func _night(index: int, kit_heavy: bool, spread: bool) -> Dictionary:
	var boundary := _main._clock.current_tick()
	var camera := _main._runtime.camera_snapshot()
	var ledger := _main._preparations.ledger
	_main._open_nightly_preparation()
	var before := ledger.snapshot()
	_main._process(300.0)
	if not _require(_main._clock.current_tick() == boundary and _main._runtime.camera_snapshot() == camera
			and before.nightly_allowance == 3 and before.draft_effort == 0,
			"checkpoint freezes the house and renews only nightly effort"):
		return {}
	if kit_heavy:
		match index:
			0:
				# Reset trades the full night's effort for one later pop.
				_main._begin_nightly_drag(&"bulb", Vector2.ZERO)
				_main._prepare_targeted_site(Preparations.site_in_room(&"bulb", PARLOR))
			1, 3:
				var position := STUDY_DOLL if spread else PARLOR_DOLL
				var cell := Vector3i(floori(position.x), 0, roundi(position.z))
				var placement := {"cell": cell, "position": position, "on_furniture": not spread}
				if not _require(_main._runtime.camera_snapshot().contestants.all(func(row: Dictionary) -> bool:
						return row.location.cell != cell), "scripted placement must be unoccupied"):
					return {}
				var stock := _main._kit_units(&"doll")
				if not _require(stock.size() == 1, "exactly one acquired doll must be available"):
					return {}
				var operation := placement.merged({"unit": stock[0], "kind": Catalogue.Operation.PLACE})
				if not _require(_main._revise_nightly_plan([operation]), "scripted doll placement must be accepted"):
					return {}
			2:
				var dolls := _main._runtime.prepared_dolls()
				if not _require(dolls.size() == 1, "exactly one acquired doll must be installed"):
					return {}
				_main._draft_recovery(dolls.keys()[0])
	var effort: int = ledger.snapshot().draft_effort
	var expected := [3, 1, 1, 1] if kit_heavy else [0, 0, 0, 0]
	if not _require(effort == expected[index] and ledger.snapshot().units == before.units,
			"only the draft changes before commit, at the expected effort"):
		return {}
	var window_end := int(_main._calendar.tick_at_second(_main._preparation_end_second))
	_main._confirm_nightly_preparation(&"commit")
	var after := ledger.snapshot()
	_main._confirm_nightly_preparation(&"commit")
	if not _require(not _main._checkpoint_open and ledger.snapshot() == after and _conserved(before, after)
			and _main._clock.current_tick() == boundary, "nightly plan publishes once without advancing or creating stock"):
		return {}
	return {"tick": boundary, "window_end_tick": window_end, "effort": effort,
		"before": _stock_counts(before), "after": _stock_counts(after)}


func _observe(entry: Dictionary) -> void:
	super._observe(entry)
	if entry.kind == &"contestant_state":
		for id: StringName in entry.details.active:
			_actors[id]["peak_suspicion"] = maxi(_actors[id].get("peak_suspicion", 0),
					entry.details.active[id].staging_suspicion)
	elif entry.kind == &"decision" and entry.details.reason == &"avoid_perceived_cue":
		_mark("avoid:" + entry.details.contestant_id, entry)


func _stock_counts(snapshot: Dictionary) -> Dictionary:
	var counts := {}
	for unit: Dictionary in snapshot.units.values():
		_count(counts, "%s:%s" % [unit.capability, Ledger.State.keys()[unit.state]])
	return {"points_left": snapshot.points_left, "kit_used": snapshot.kit_used, "stock": counts}


func _conserved(before: Dictionary, after: Dictionary) -> bool:
	if before.points_left != after.points_left or before.units.keys() != after.units.keys():
		return false
	for id: int in before.units:
		if before.units[id].capability != after.units[id].capability:
			return false
	return true
