extends SceneTree
## Provisional 02:00 fixtures using the configured main scene.

const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const CHECKPOINT := 7_200
const CALENDAR := "TimeControls/Calendar"
const PANEL := "RoundCheckpoint/Center/Card/Content/"

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := load(ProjectSettings.get_setting("application/run/main_scene")) as PackedScene
	_check_speeds(scene)
	await _check_queues_and_next_day(scene)
	await _check_attended_dialogue(scene)
	if _failures == 0:
		print("PASS: exact nightly pause at all speeds, retained orders and focus, consecutive rounds and attended-only history")
	quit(0 if _failures == 0 else 1)


func _start(scene: PackedScene, start_second: int) -> Main:
	var main: Main = scene.instantiate()
	root.add_child(main)
	main.set_process(false)
	main._scenario_seed = 21
	main._scenario.timing.start_second = start_second
	main._scenario.timing.nightly_checkpoint_second = CHECKPOINT
	var hud := main.get_node("HouseHUD")
	hud.get_node("Briefing/Center/Card/Content/Continue").pressed.emit()
	for effect: StringName in [&"phone", &"thermostat"]:
		main._preparations.set_prepared(effect, &"parlor", true)
	hud.get_node("PreparationControls/StartPaused").pressed.emit()
	return main


func _check_speeds(scene: PackedScene) -> void:
	for index in 4: # Slow, Normal, Fast, Very Fast.
		var main := _start(scene, CHECKPOINT - 48)
		var hud := main.get_node("HouseHUD")
		var pause: Button = hud.get_node("TimeControls/Pause")
		hud.get_node("TimeControls/Speed").get_popup().index_pressed.emit(index)
		pause.button_pressed = false
		var step: float = [1.0, 0.5, 0.25, 0.125][index]
		main._process(step - 0.001)
		_check(main._clock.current_tick() == 0 and not hud.get_node("RoundCheckpoint").visible,
				"speed menu item %d does not stop before the checkpoint" % index)
		main._process(step * 20)
		_check(main._clock.current_tick() == 1 and main._clock.tick_progress() == 0.0
				and hud.get_node("RoundCheckpoint").visible and hud.get_node(PANEL + "Date").text == "Day 1 · 02:00",
				"speed menu item %d discards even a multi-tick frame remainder" % index)
		main.free()


func _check_queues_and_next_day(scene: PackedScene) -> void:
	var main := _start(scene, CHECKPOINT - 10)
	var hud := main.get_node("HouseHUD")
	var pause: Button = hud.get_node("TimeControls/Pause")
	var runtime := main._runtime
	main._select_target(&"parlor", &"room", Vector3.ZERO)
	main._confirm_action(&"hot")
	main._confirm_action(&"cold")
	var pending: OptionButton = hud.get_node("OrdersPanel/List/Pending")
	pending.select(1)
	hud.get_node("OrdersPanel/List/Cancel").pressed.emit()
	main._process(200.0)
	_check(main._clock.current_tick() == 0 and main._pending_orders.size() == 1
			and hud.get_node(CALENDAR).text == "Day 1 · 01:59",
			"manual pause keeps the remaining order without accruing time")
	pause.button_pressed = false
	main._process(20.0)
	var progress := main._clock.tick_progress()
	_check(main._clock.current_tick() == 0 and is_equal_approx(progress, 10.0 / 48.0)
			and hud.get_node(CALENDAR).text == "Day 1 · 02:00"
			and hud.get_node(PANEL + "Title").text == "Round 1 complete",
			"an off-grid checkpoint lands at 02:00 without running the later world tick")
	var camera := runtime.camera_snapshot()
	main._process(86_400.0)
	_check(main._pending_orders.size() == 1 and runtime.camera_snapshot() == camera
			and runtime.thermostat_setting(&"parlor") == Runtime.Temperature.COMFORTABLE,
			"deliberation freezes work, including orders waiting for the next tick")
	await _click(hud.get_node(PANEL + "Continue"))
	_check(hud.get_node(PANEL + "Title").text == "Nightly preparation"
			and not hud.get_node("PreparationControls").visible and not hud.get_node("TimeControls").visible,
			"continue enters a separate preparation view without equipment or live controls")
	await _screenshot("preparation")
	main._process(86_400.0)
	await _click(hud.get_node(PANEL + "Resume"))
	_check(main._clock.current_tick() == 0 and main._clock.tick_progress() == progress
			and hud.get_node(CALENDAR).text == "Day 1 · 02:00" and not pause.button_pressed
			and main._runtime == runtime and hud.get_node("Footer/Room").text == "Mic · Parlor",
			"resume keeps exact time, runtime and focus")
	await _screenshot("resumed")
	main._process(0.39)
	_check(main._clock.current_tick() == 0 and main._pending_orders.size() == 1,
			"no backlog of paused wall time is applied")
	main._process(0.01)
	_check(main._clock.current_tick() == 1 and main._pending_orders.is_empty()
			and runtime.thermostat_setting(&"parlor") == Runtime.Temperature.HOT
			and not hud.get_node("RoundCheckpoint").visible,
			"the uncancelled order executes once on the first resumed tick; no repeat checkpoint")
	# Restore the initial setpoint before sustained exposure can establish a
	# haunting. This case must remain active for the next round.
	main._select_target(&"parlor", &"room", Vector3.ZERO)
	main._confirm_action(&"comfortable")
	hud.get_node("TimeControls/Speed").get_popup().index_pressed.emit(2)
	main._process(600.0)
	_check(main._clock.current_tick() == 1800 and is_equal_approx(main._clock.tick_progress(), progress)
			and hud.get_node(PANEL + "Date").text == "Day 2 · 02:00"
			and hud.get_node(PANEL + "Title").text == "Round 2 complete",
			"Fast stops at the next calendar day (tick %d, %s, outcome %d)" % [
				main._clock.current_tick(), hud.get_node(CALENDAR).text, runtime.outcome()])
	await _screenshot("next-day")
	main.free()


func _check_attended_dialogue(scene: PackedScene) -> void:
	var main := _start(scene, CHECKPOINT - 18 * 48)
	var hud := main.get_node("HouseHUD")
	main._select_target(&"parlor", &"room", Vector3.ZERO)
	main._confirm_action(&"ring")
	hud.get_node("TimeControls/Pause").button_pressed = false
	main._process(8.5)
	_check(main._runtime.attended_speech_history().is_empty(),
			"Parlor hears the ring but misses the first spoken fragment in Study")
	main._select_target(&"study", &"room", Vector3.ZERO)
	main._process(3.0)
	_check(hud.get_node("RoundCheckpoint").visible and main._clock.current_tick() == 18,
			"the checkpoint includes authorized observations from its final tick")
	await _screenshot("round-end")
	await _click(hud.get_node(PANEL + "History"))
	var records: RichTextLabel = hud.get_node(PANEL + "Records")
	_check(records.visible and records.text == "Day 1 · 02:00 · Room mic\nStudy: It was in the Parlor.",
			"only the attended fragment appears, without the missed words, ring log or hidden cause")
	await _screenshot("attended-dialogue")
	main.free()


func _click(button: Button) -> void:
	await process_frame
	var position := button.get_global_rect().get_center()
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.position = position
		event.button_index = MOUSE_BUTTON_LEFT
		event.pressed = pressed
		root.push_input(event, true)
	await process_frame


func _screenshot(label: String) -> void:
	if "--screenshots" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := "res://.godot/issue-180-%s.png" % label
		_check(root.get_texture().get_image().save_png(path) == OK, "saved " + path)


func _check(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + message)
