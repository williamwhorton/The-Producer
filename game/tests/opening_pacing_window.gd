extends "res://tests/skirmish_outcome.gd"
## Real-time companion to the fixed-tick skirmish fixture: reuse its input, then let the main scene run.

const WALL_LIMIT_USEC := 90_000_000


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("This measurement requires a rendered game window.")
		quit(1)
		return
	var seed_args := OS.get_cmdline_user_args()
	var full := "--scenario-seed=21" in seed_args
	for argument: String in seed_args:
		if argument not in ["--scenario-seed=21", "--screenshots"]:
			printerr("Usage: -- [--scenario-seed=21] [--screenshots]")
			quit(1)
			return
	change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
	await scene_changed
	_main = current_scene
	_main.set_process(false)
	_hud = _main.get_node("HouseHUD")
	var seed_value := _main._scenario_seed
	if full:
		await _prepare_and_start()
	else:
		await _enter_preparation()
		await _click_control("PreparationControls/Start")
		await _pick_room(&"study")
		_main._dismiss_context()
	var start := Time.get_ticks_usec()
	_main.set_process(true)
	var first_knock := false
	var final_tick := 37 if full else 120
	while _main._clock.current_tick() < final_tick:
		await process_frame
		if Time.get_ticks_usec() - start > WALL_LIMIT_USEC:
			printerr("The rendered run did not reach its final tick within 90 wall seconds.")
			quit(1)
			return
		var tick := _main._clock.current_tick()
		if not first_knock and "Knock" in _hud.get_node("Caption").text:
			first_knock = true
			print("First caption: tick %d, %.3f wall seconds" % [tick, _seconds(start)])
			await _screenshot("first-knock", 172)
	print("Normal: seed %d, tick %d, %.3f wall seconds, knock %s, outcome %s" % [
		seed_value, _main._clock.current_tick(), _seconds(start), first_knock,
		Runtime.Outcome.keys()[_main._runtime.outcome()]])
	await _screenshot("real-victory" if full else "real-untouched", 172)
	quit(0 if _failures == 0 else 1)


func _seconds(start: int) -> float:
	return (Time.get_ticks_usec() - start) / 1_000_000.0
