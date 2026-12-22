extends SceneTree
## Provisional 02:00 fixtures using the configured main scene.

const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const House = preload("res://simulation/house_layout.gd")
const CHECKPOINT := 7_200
const CALENDAR := "TimeControls/Calendar"
const PANEL := "RoundCheckpoint/Center/Card/Content/"

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := preload("res://main.tscn")
	_check_speeds(scene)
	await _check_queues_and_next_day(scene)
	await _check_minor_change(scene)
	await _check_attended_dialogue(scene)
	await _check_occupation_continuity(scene)
	if _failures == 0:
		print("PASS: exact nightly pause, zero or one persistent change, ordinary window ticks, retained orders and focus, consecutive rounds and attended-only history")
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
			"continue enters a separate preparation view without initial setup or live controls")
	main._process(86_400.0)
	await _click(hud.get_node(PANEL + "Resume"))
	_check(main._clock.current_tick() == 0 and main._clock.tick_progress() == progress
			and hud.get_node(CALENDAR).text == "Day 1 · 02:00" and not pause.button_pressed
			and hud.get_node("Heading/Subtitle").text.contains("0 OF 1")
			and runtime.can_stage_doll()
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
	_check(main._clock.current_tick() == 75 and is_equal_approx(main._clock.tick_progress(), progress)
			and hud.get_node(CALENDAR).text == "Day 1 · 03:00" and not pause.button_pressed
			and hud.get_node("Heading/Subtitle").text.ends_with("LIVE CAMERAS"),
			"75 ordinary ticks resolve the off-grid one-hour interval without a new pause")
	await _screenshot("hour-end")
	main._process(600.0)
	_check(main._clock.current_tick() == 1800 and is_equal_approx(main._clock.tick_progress(), progress)
			and hud.get_node(PANEL + "Date").text == "Day 2 · 02:00"
			and hud.get_node(PANEL + "Title").text == "Round 2 complete",
			"Fast stops at the next calendar day (tick %d, %s, outcome %d)" % [
				main._clock.current_tick(), hud.get_node(CALENDAR).text, runtime.outcome()])
	await _screenshot("next-day")
	main.free()


func _check_minor_change(scene: PackedScene) -> void:
	var main := _start(scene, CHECKPOINT - 10)
	var hud := main.get_node("HouseHUD")
	var world := main.get_node("Dollhouse")
	var runtime := main._runtime
	var pause: Button = hud.get_node("TimeControls/Pause")
	runtime._actors[&"test_a"].cell = House.DOLL_TABLE_CELL + Vector3i.BACK
	main._select_target(&"parlor", &"room", Vector3.ZERO)
	main._confirm_action(&"ring")
	main._confirm_nightly_preparation(&"doll")
	pause.button_pressed = false
	main._process(1.0)
	main._confirm_nightly_preparation(&"doll")
	_check(runtime.can_stage_doll(), "neither live play nor the round-end card can stage a doll")
	await _click(hud.get_node(PANEL + "Continue"))
	var doll: CheckBox = hud.get_node(PANEL + "Doll")
	_check(doll.visible and not doll.button_pressed and doll.tooltip_text.contains("Mara Ellis")
			and hud.get_node(PANEL + "Allowance").text.ends_with("1 minor change"),
			"only the dossier-supported placement is offered at a cost of one")
	main._confirm_nightly_preparation(&"thermostat")
	await _click(doll)
	main._process(3_600.0)
	_check(doll.button_pressed and hud.get_node(PANEL + "Date").text == "Day 1 · 02:00"
			and main._clock.current_tick() == 0 and runtime.can_stage_doll()
			and main._pending_orders.size() == 1,
			"invalid action and unconfirmed selection leave time, allowance, world and queue intact")
	await _screenshot("preparation")
	await _click(hud.get_node(PANEL + "Resume"))
	main._confirm_nightly_preparation(&"doll")
	var model := world.get_node_or_null("Floor0/StagedDoll")
	_check(model != null and not runtime.can_stage_doll() and main._pending_orders.size() == 1
			and hud.get_node("Heading/Subtitle").text.contains("1 OF 1")
			and runtime._actors[&"test_a"].memory.is_empty(),
			"confirmation stages one physical prop without witnessing the act or changing live orders")
	await _screenshot("doll-staged")
	await _click(pause)
	main._process(20.0)
	_check(main._clock.current_tick() == 0 and main._pending_orders.size() == 1,
			"manual pause works inside the hour")
	await _click(pause)
	main._process(0.4)
	var mara: Dictionary = runtime._actors[&"test_a"]
	_check(main._clock.current_tick() == 1 and main._pending_orders.is_empty()
			and "Ring" in hud.get_node("Caption").text
			and mara.memory.any(func(entry: Dictionary) -> bool: return entry.cue == Runtime.Cue.DOLL_SEEN)
			and not runtime._actors[&"test_b"].get("has_seen_doll", false)
			and runtime.attended_speech_history().is_empty(),
			"an awake participant can perceive the prop and the pending disturbance on the first ordinary tick")
	hud.get_node("TimeControls/Speed").get_popup().index_pressed.emit(3)
	main._process(300.0)
	main._process(300.0)
	_check(model == world.get_node_or_null("Floor0/StagedDoll") and not runtime.can_stage_doll()
			and hud.get_node(PANEL + "Date").text == "Day 2 · 02:00",
			"the same prop survives through the next checkpoint at Very Fast")
	await _click(hud.get_node(PANEL + "Continue"))
	main._confirm_nightly_preparation(&"doll")
	_check(hud.get_node("RoundCheckpoint").visible and not doll.visible
			and hud.get_node(PANEL + "Allowance").text.contains("already on the Parlor table")
			and main._clock.current_tick() == 1800,
			"an unavailable repeat is rejected without consuming the new night's allowance")
	await _screenshot("unavailable")
	await _click(hud.get_node(PANEL + "Resume"))
	_check(hud.get_node("Heading/Subtitle").text.contains("0 OF 1"),
			"the unavailable choice leaves zero changes used when the player skips")
	main.free()


func _check_attended_dialogue(scene: PackedScene) -> void:
	var main := _start(scene, CHECKPOINT - 10 * 48)
	var hud := main.get_node("HouseHUD")
	main._select_target(&"parlor", &"room", Vector3.ZERO)
	main._confirm_action(&"ring")
	hud.get_node("TimeControls/Pause").button_pressed = false
	main._process(4.5)
	_check(main._runtime.attended_speech_history().is_empty(),
			"Parlor hears the ring but misses the first spoken fragment in Study")
	main._select_target(&"study", &"room", Vector3.ZERO)
	main._process(3.0)
	_check(hud.get_node("RoundCheckpoint").visible and main._clock.current_tick() == 10,
			"the checkpoint includes authorized observations from its final tick")
	await _screenshot("round-end")
	await _click(hud.get_node(PANEL + "History"))
	var records: RichTextLabel = hud.get_node(PANEL + "Records")
	_check(records.visible and records.text == (
		"Day 1 · 02:00 · Room mic\nStudy: It was in the Parlor. I'd rather leave it alone."),
			"only the attended fragment appears, without the missed words, ring log or hidden cause")
	await _screenshot("attended-dialogue")
	main.free()


func _check_occupation_continuity(scene: PackedScene) -> void:
	var main := _start(scene, CHECKPOINT - 54 * 48)
	var hud := main.get_node("HouseHUD")
	var runtime := main._runtime
	var mara: Dictionary = runtime._actors[&"test_a"]
	# Darkness alone does not force rest at the first decision.
	hud.get_node("TimeControls/Pause").button_pressed = false
	main._process(0.5)
	_check(not mara.ordinary.get("night_rest", false), "a fresh participant follows an ordinary routine after dark")
	for tick in range(2, 54):
		main._process(0.5)
	var remaining: int = mara.ordinary.get("remaining", 0)
	_check(mara.ordinary.get("night_rest", false) and mara.get("action_tick") == 53 and remaining > 1,
			"quiet, tired Mara is visibly resting before the nightly checkpoint")
	await _screenshot("rest-before-checkpoint", "183")
	runtime.perceive_event(mara.cell, Runtime.Cue.FLOORBOARD_CREAK, [&"test_a"])
	main._process(10.0)
	_check(main._clock.current_tick() == 54 and hud.get_node("RoundCheckpoint").visible
			and mara.ordinary.get("remaining") == remaining - 1 and mara.get("action_tick") == 54,
			"an ambient creak does not interrupt rest on the boundary tick")
	var frozen := runtime._actors.duplicate(true)
	main._process(400.0)
	await _click(hud.get_node(PANEL + "Continue"))
	main._process(400.0)
	_check(runtime._actors == frozen and main._clock.current_tick() == 54,
			"deliberation and selecting nighttime preparation preserve the entire in-progress routine")
	await _click(hud.get_node(PANEL + "Resume"))
	main._process(0.5)
	_check(mara.ordinary.get("remaining") == remaining - 2 and mara.get("action_tick") == 55,
			"rest continues from exactly the same progress after the checkpoint")
	await _screenshot("rest-after-checkpoint", "183")
	main._select_target(&"parlor", &"room", Vector3.ZERO)
	main._confirm_action(&"ring")
	main._process(0.5)
	_check(mara.activity == &"avoid" and mara.ordinary.is_empty() and mara.get("action_tick") == 55,
			"a witnessed ring after resumption supersedes rest at the next decision")
	main._process(0.5)
	await _screenshot("rest-interrupted", "183")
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


func _screenshot(label: String, issue := "184") -> void:
	if "--screenshots" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := "res://.godot/issue-%s-%s.png" % [issue, label]
		_check(root.get_texture().get_image().save_png(path) == OK, "saved " + path)


func _check(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + message)
