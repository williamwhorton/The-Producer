extends "res://tests/skirmish_outcome.gd"
## Real elapsed Normal playback on the current production scene; no private trace.

const WALL_LIMIT_USEC := 90_000_000
const FIVE_ORDERS := [
	"Parlor: Set hot", "Study: Set hot", "Parlor: Ring phone", "Parlor: Pop bulb", "Study: Pop bulb",
]

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if (not OS.has_feature("editor") or DisplayServer.get_name() == "headless"
			or (args.size() != 2 and args.size() != 3)
			or args[0] != "--scenario-seed=21" or args[1] not in ["quiet", "low", "concentrated"]
			or (args.size() == 3 and args[2] != "--screenshots")):
		printerr("Use a rendered editor launch: -- --scenario-seed=21 quiet|low|concentrated [--screenshots]")
		quit(1)
		return
	var mode := args[1]
	var concentrated := mode == "concentrated"
	change_scene_to_file("res://main.tscn")
	await scene_changed
	_bind_scene()
	if concentrated:
		await _prepare_and_start()
	else:
		await _enter_preparation()
		if mode == "low":
			await _pick_room(&"parlor")
			await _choose_action(&"phone")
		await _click_control("PreparationControls/Start")
		await _pick_room(&"study")
		_main._dismiss_context()
	if _failures != 0 or not _check(_main._clock.current_tick() == 0
			and _main._clock._initial_seed() == 21 and not _main._paused
			and _main._clock._speed == Main.Scheduler.Speed.NORMAL
			and _main._pending_orders.values() == (FIVE_ORDERS if concentrated else [])
			and _hud.get_node("Footer/Room").text == "Mic · Study", "exact Normal-speed opening setup"):
		quit(1)
		return

	var start := Time.get_ticks_usec()
	_main.set_process(true)
	var target_tick := VICTORY_TICK if concentrated else 120
	var issued_ring := false
	while _main._clock.current_tick() < target_tick:
		await process_frame
		if Time.get_ticks_usec() - start > WALL_LIMIT_USEC:
			printerr("Rendered playback did not reach its target within 90 wall seconds.")
			quit(1)
			return
		if mode == "low" and not issued_ring and _main._clock.current_tick() >= 24:
			_main._select_target(&"parlor", &"room", FLOOR_POINTS.parlor)
			_main._confirm_action(&"ring")
			issued_ring = _check(_main._clock.current_tick() == 24
					and _main._pending_orders.values() == ["Parlor: Ring phone"],
					"exactly one phone order is pending for tick 25")
			if not issued_ring:
				quit(1)
				return
	var seconds := (Time.get_ticks_usec() - start) / 1_000_000.0
	var expected := Runtime.Outcome.VICTORY if concentrated else Runtime.Outcome.ACTIVE
	_check(_main._clock.current_tick() == target_tick and _main._runtime.outcome() == expected
			and (mode != "low" or issued_ring), "expected live rehearsal milestone")
	print("Rendered Normal: seed 21, %s, tick %d, %.3f wall seconds, %s" % [
		mode, _main._clock.current_tick(), seconds, Runtime.Outcome.keys()[_main._runtime.outcome()]])
	await _screenshot(mode, 213)
	quit(0 if _failures == 0 else 1)
