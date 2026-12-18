extends "res://tests/skirmish_outcome.gd"
## Reuse the skirmish fixture's setup sequence, then let the main scene run in real time.

const WALL_LIMIT_USEC := 90_000_000
const FIVE_ORDERS := [
	"Parlor: Set hot", "Study: Set hot", "Parlor: Ring phone", "Parlor: Pop bulb", "Study: Pop bulb",
]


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
	if _failures != 0 or not _check_start(full, seed_value):
		printerr("Rendered setup failed; no timing or screenshots from this run.")
		quit(1)
		return
	print("Setup verified: seed %d, tick 0, %d pending orders, Study mic, Normal" % [
		seed_value, _main._pending_orders.size()])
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
			if not _check(full and tick == 11, "only the five-order run knocks, at tick 11"):
				quit(1)
				return
			first_knock = true
			print("First caption: tick %d, %.3f wall seconds" % [tick, _seconds(start)])
			await _screenshot("first-knock", 172)
	var expected := Runtime.Outcome.VICTORY if full else Runtime.Outcome.ACTIVE
	if not _check(_main._clock.current_tick() == final_tick and first_knock == full
			and _main._runtime.outcome() == expected, "rendered run reaches the expected final milestone"):
		quit(1)
		return
	print("Normal: seed %d, tick %d, %.3f wall seconds, knock %s, outcome %s" % [
		seed_value, _main._clock.current_tick(), _seconds(start), first_knock,
		Runtime.Outcome.keys()[_main._runtime.outcome()]])
	await _screenshot("real-victory" if full else "real-untouched", 172)
	quit(0 if _failures == 0 else 1)


func _check_start(full: bool, seed_value: int) -> bool:
	if not _check(_main._runtime != null and _main._clock.current_tick() == 0
			and _main._clock._initial_seed() == seed_value and not _main._paused
			and _main._clock._speed == Main.Scheduler.Speed.NORMAL
			and _main._runtime.outcome() == Runtime.Outcome.ACTIVE,
			"the live skirmish starts at tick zero, active and ready to run at Normal"):
		return false
	var orders_match := _check(_main._pending_orders.values() == (FIVE_ORDERS if full else []),
			"the expected orders are pending in sequence")
	var boards_match := _check(_main._preparations.is_prepared(&"floorboards", &"parlor") == full
			and _main._preparations.is_prepared(&"floorboards", &"study") == full,
			"both rooms have the expected floorboard preparation")
	var mic_matches := _check(_main._runtime._observations._listening_focus == &"study"
			and _hud.get_node("Footer/Room").text == "Mic · Study",
			"the Study microphone is active and shown in the HUD")
	return orders_match and boards_match and mic_matches


# Drive the normal UI handlers without depending on synthetic pointer events in a real window.
func _pick_room(room: StringName) -> void:
	_main.get_node("Dollhouse").target_selected.emit(room, &"room", FLOOR_POINTS[room], &"")


func _click_control(path: NodePath) -> void:
	var button: Button = _hud.get_node(path)
	if not _check(button.is_visible_in_tree() and not button.disabled, "available control: %s" % path):
		return
	if button.toggle_mode:
		button.button_pressed = not button.button_pressed
	else:
		button.pressed.emit()


func _choose_action(action: StringName) -> void:
	var choices: OptionButton = _hud.get_node("Interventions/Action")
	for index in choices.item_count:
		if choices.get_item_metadata(index) == action:
			choices.select(index)
			await _click_control("Interventions/Confirm")
			return
	_check(false, "missing action: " + action)


func _screenshot(label: String, issue := 51) -> void:
	# The inherited fixture requests a partial-queue capture during setup.
	if issue == 172:
		await super._screenshot(label, issue)


func _seconds(start: int) -> float:
	return (Time.get_ticks_usec() - start) / 1_000_000.0
