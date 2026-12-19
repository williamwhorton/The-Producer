extends SceneTree

const Main = preload("res://main.gd")
const Loader = preload("res://simulation/scenario_loader.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	var main: Main = scene.instantiate()
	root.add_child(main)
	main.set_process(false)
	main._scenario_seed = 21
	var hud := main.get_node("HouseHUD")
	var date: Label = hud.get_node("TimeControls/Calendar")
	var pause: Button = hud.get_node("TimeControls/Pause")
	var speed: OptionButton = hud.get_node("TimeControls/Speed")
	var light: DirectionalLight3D = main.get_node("Dollhouse/KeyLight")
	_check(not date.is_visible_in_tree() and main._clock == null, "the briefing has no running calendar")
	hud.get_node("Briefing/Center/Card/Content/Continue").pressed.emit()
	hud.get_node("PreparationControls/StartPaused").pressed.emit()
	var camera := main._runtime.camera_snapshot()
	var day_color := light.light_color
	main._process(100.0)
	_check(date.text == "Day 1 · 08:00" and pause.text == "Resume" and main._clock.current_tick() == 0
			and main._runtime.camera_snapshot() == camera, "starting paused freezes the calendar and participants")
	await _screenshot("day")

	# The normal authored calendar turns midnight after 1,200 ticks from 08:00.
	# Advance in one-second samples; the scheduler receives elapsed time, not tick overrides.
	pause.button_pressed = false
	speed.get_popup().index_pressed.emit(0)
	main._process(0.5)
	_check(main._clock.current_tick() == 0 and main._clock.tick_progress() == 0.5,
			"the Slow menu item takes twice as long for the first tick")
	main._process(0.5)
	_check(main._clock.current_tick() == 1, "Slow resolves the first tick after one second")
	speed.get_popup().index_pressed.emit(1)
	for second in 374:
		main._process(1.0)
	main._process(0.5)
	_check(date.text == "Day 1 · 18:00" and light.light_color == day_color, "750 ticks reach sunset")
	main._process(19.0)
	_check(date.text == "Day 1 · 18:30" and light.light_energy < 1.1 and light.light_energy > 0.48,
			"sunset fades rather than switching the light abruptly")
	speed.get_popup().index_pressed.emit(3)
	main._process(51.375)
	_check(main._clock.current_tick() == 1199 and date.text == "Day 1 · 23:59"
			and light.light_energy < 0.5 and light.light_color != day_color,
			"Very Fast reaches the final evening minute while keeping fill light")
	pause.button_pressed = true
	camera = main._runtime.camera_snapshot()
	main._process(80.0)
	_check(date.text == "Day 1 · 23:59" and main._runtime.camera_snapshot() == camera,
			"pause near midnight does not roll over or change the camera snapshot")
	await _screenshot("night")
	pause.button_pressed = false
	main._process(0.125)
	_check(date.text == "Day 2 · 00:00" and main._clock.current_tick() == 1200,
			"one resumed tick rolls the calendar to the next day with no catch-up")
	main._process(18.75)
	_check(date.text == "Day 2 · 02:00" and main._checkpoint_open,
			"the default nightly checkpoint falls after midnight")
	main._open_nightly_preparation()
	main._confirm_nightly_preparation(&"skip")
	main._process(9.375)
	_check(date.text == "Day 2 · 03:00", "Very Fast runs the configured nightly hour")
	main._process(37.5)
	_check(date.text == "Day 2 · 07:00" and light.light_color == day_color, "daylight returns the next morning")
	main._process(9.375)
	_check(date.text == "Day 2 · 08:00" and main._clock.current_tick() == 1800,
			"the experimental 15-minute Normal day spans 1,800 ticks")
	main.free()

	_check_calibration(scene)
	if _failures == 0:
		print("PASS: calendar rollover, paused start and resume, day/night lighting and one-hour Normal calibration")
	quit(0 if _failures == 0 else 1)


func _check_calibration(scene: PackedScene) -> void:
	var source: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Loader.DEFAULT_PATH))
	source.timing = {"calendar_seconds_per_tick": 12}
	var result := Loader.parse(JSON.stringify(source))
	_check(result.error.is_empty(), "a scenario can author a different compression and inherit speed defaults")
	if not result.error.is_empty():
		return
	var main: Main = scene.instantiate()
	root.add_child(main)
	main.set_process(false)
	main._scenario_seed = 21
	main._scenario.timing = result.scenario.timing
	main._start_skirmish()
	for second in 3600:
		main._process(1.0)
		if main._checkpoint_open:
			main._open_nightly_preparation()
			main._confirm_nightly_preparation(&"skip")
	_check(main._clock.current_tick() == 7200
			and main.get_node("HouseHUD/TimeControls/Calendar").text == "Day 2 · 08:00"
			and main._runtime.outcome() == Runtime.Outcome.ACTIVE,
			"one full day can span 3,600 seconds of simulated wall input on Normal without a timed end")
	main.free()

	for malformed: Variant in [null, {"start_second": 86400}, {"nightly_checkpoint_second": -1},
			{"nightly_checkpoint_second": 86400}, {"normal_tick_usec": 0},
			{"nightly_preparation_seconds": 0}, {"nightly_preparation_seconds": 86400},
			{"calendar_seconds_per_tick": 0.5}, {"slow_divisor": 1},
			{"fast_multiplier": 4, "very_fast_multiplier": 4}, {"unknown": 1}]:
		source.timing = malformed
		_check(Loader.parse(JSON.stringify(source)).error.begins_with("timing"), "invalid timing is rejected")


func _screenshot(label: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args() or DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := "res://.godot/issue-178-%s.png" % label
	_check(root.get_texture().get_image().save_png(path) == OK, "saved " + path)


func _check(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + message)
