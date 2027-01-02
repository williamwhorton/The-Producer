extends SceneTree
## Provisional 02:00 fixtures using the configured main scene.

const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const House = preload("res://simulation/house_layout.gd")
const CHECKPOINT := 7_200
const CALENDAR := "TimeControls/Calendar"
const PANEL := "RoundCheckpoint/Center/Card/Content/"
const PREP := "NightlyPreparation/Content/"
const DOLL_ITEM := "Inventory/Items/doll/Controls/Item"

var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var scene := preload("res://main.tscn")
	_check_speeds(scene)
	await _check_queues_and_next_day(scene)
	await _check_minor_change(scene)
	await _check_upper_floor_discovery(scene)
	_check_seated_discovery(scene, Vector3i(-5, 0, 2), true)
	_check_seated_discovery(scene, Vector3i(-4, 0, 2), false)
	await _check_attended_dialogue(scene)
	await _check_occupation_continuity(scene)
	if _failures == 0:
		print("PASS: exact nightly pause, persistent placement, seated doll discovery, ordinary window ticks, retained orders and focus, consecutive rounds and attended-only history")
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
	hud.get_node("Inventory/Items/doll/Controls/Retain").pressed.emit()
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
	_check(hud.get_node(PREP + "Title").is_visible_in_tree()
			and not hud.get_node("PreparationControls").visible and not hud.get_node("TimeControls").visible,
			"continue enters a separate preparation view without initial setup or live controls")
	main._process(86_400.0)
	await _click(hud.get_node(PREP + "Resume"))
	_check(main._clock.current_tick() == 0 and main._clock.tick_progress() == progress
			and hud.get_node(CALENDAR).text == "Day 1 · 02:00" and not pause.button_pressed
			and hud.get_node("Heading/Subtitle").text.contains("0 OF 3")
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
	var table_cell := House.furniture_center_cell(&"table")
	runtime._actors[&"test_a"].cell = table_cell + Vector3i.BACK
	main._select_target(&"parlor", &"room", Vector3.ZERO)
	main._confirm_action(&"ring")
	main._confirm_nightly_preparation(&"doll")
	pause.button_pressed = false
	main._process(1.0)
	main._confirm_nightly_preparation(&"doll")
	_check(runtime.can_stage_doll(), "neither live play nor the round-end card can stage a doll")
	await _click(hud.get_node(PANEL + "Continue"))
	var doll: Button = hud.get_node(DOLL_ITEM)
	_check(doll.visible and not doll.disabled and not doll.tooltip_text.contains("Mara Ellis")
			and hud.get_node(PREP + "Allowance").text == "3 / 3 actions remaining",
			"retained placement is offered without targeting a participant")
	main._confirm_nightly_preparation(&"thermostat")
	await _click(doll)
	_check(main._doll_proposal.is_empty(), "clicking the doll choice alone does not place it")
	await _start_drag(doll)
	await _drop_at(Vector3(1.5, 0.3, 1)) # Daniel's occupied cell.
	_check(main._doll_proposal.is_empty(), "occupied position does not create a proposal")
	await _start_drag(doll)
	await _drop_at(Vector3(4, 0.11, 0), "invalid-wall") # Low foreground Study wall.
	_check(main._doll_proposal.is_empty(), "wall does not create a proposal")
	await _start_drag(doll)
	await _drop_at(Vector3(-2.5, 0, 1))
	_check(main._doll_proposal.get("cell") == Vector3i(-3, 0, 1), "Parlor floor supports a snapped drop")
	await _screenshot("parlor-floor", "218")
	await _start_drag(doll)
	await _drop_at(Vector3(-1.5, 0, 2))
	_check(main._doll_proposal.get("cell") == Vector3i(-2, 0, 2), "another open cell in the same room is selectable")
	await _start_drag(doll)
	await _drop_at(Vector3(-2.5, 0.48, -2))
	_check(main._doll_proposal.get("cell") == Vector3i(-2, 0, 2),
			"an unsupported furniture drop leaves the previous valid proposal intact")
	await _start_drag(doll)
	await _drop_at(Vector3(0.5, 0, 1))
	_check(main._doll_proposal.get("cell") == Vector3i(0, 0, 1), "redrag can move the proposal across rooms")
	await _screenshot("study-floor", "218")
	await _start_drag(doll)
	await _drop_at(Vector3(2.5, 0.93, -1))
	_check(main._doll_proposal.get("cell") == House.furniture_center_cell(&"desk")
			and main._doll_proposal.on_furniture, "the Study desk supports the same interaction")
	await _press_key(KEY_ESCAPE)
	_check(main._doll_proposal.is_empty() and not world._portable_preview.visible, "Escape clears the proposal")
	await _start_drag(doll)
	await _drop_at(Vector3(-2.72, 0.445, -0.75))
	main._process(3_600.0)
	_check(main._doll_proposal.get("cell") == table_cell and main._doll_proposal.on_furniture
			and hud.get_node(PREP + "Date").text.begins_with("Day 1 · 02:00")
			and main._clock.current_tick() == 0 and runtime.can_stage_doll()
			and main._pending_orders.size() == 1,
			"invalid action and unconfirmed selection leave time, allowance, world and queue intact")
	await _screenshot("preparation")
	await _click(hud.get_node(PREP + "Resume"))
	main._confirm_nightly_preparation(&"doll")
	var model := world.get_node_or_null("Floor0/StagedDoll")
	_check(model != null and not runtime.can_stage_doll() and main._pending_orders.size() == 1
			and hud.get_node("Heading/Subtitle").text.contains("1 OF 3")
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
			and mara.memory.any(func(entry: Dictionary) -> bool:
				return entry.cue == Runtime.Cue.DOLL_SEEN and entry.cell == table_cell)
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
	_check(hud.get_node("NightlyPreparation").visible and doll.disabled
			and hud.get_node("Inventory/DollControls").visible
			and main._clock.current_tick() == 1800,
			"an unavailable repeat is rejected without consuming the new night's allowance")
	await _screenshot("unavailable")
	await _click(hud.get_node(PREP + "Resume"))
	_check(hud.get_node("Heading/Subtitle").text.contains("0 OF 3"),
			"the unavailable choice leaves zero changes used when the player skips")
	main.free()


func _check_upper_floor_discovery(scene: PackedScene) -> void:
	var main := _start(scene, CHECKPOINT - 10)
	var hud := main.get_node("HouseHUD")
	var world := main.get_node("Dollhouse")
	hud.set_paused(false)
	main._process(1.0)
	await _click(hud.get_node(PANEL + "Continue"))
	var doll: Button = hud.get_node(DOLL_ITEM)
	await _start_drag(doll)
	await _press_key(KEY_2)
	var upper_site := Vector3(1.5, 3.3, 0)
	var upper_cell := Vector3i(1, 1, 0)
	await _drop_at(upper_site)
	_check(main._doll_proposal.get("cell") == upper_cell, "Overview supports a snapped drop upstairs")
	await _click(hud.get_node(PREP + "DraftButtons/Cancel"))
	await _start_drag(doll)
	var camera := root.get_camera_3d()
	var original_position := camera.position
	var original_size := camera.size
	var point := camera.unproject_position(upper_site)
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.relative = Vector2(28, 16)
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT | MOUSE_BUTTON_MASK_RIGHT
	root.push_input(motion, true)
	point = camera.unproject_position(upper_site)
	for notch in 20:
		_mouse(point, true, MOUSE_BUTTON_WHEEL_UP)
	await _drop_at(upper_site)
	_check(camera.position != original_position and camera.size < original_size / 2.0
			and world._displayed_floor == 1 and hud.get_node("Floor").selected == 1
			and main._doll_proposal.get("cell") == upper_cell,
			"an in-flight drag tracks the switched floor, panned camera and zoom (floor %s, position %s, zoom %s, proposal %s)" % [
				world._displayed_floor, camera.position, camera.size, main._doll_proposal])
	await _screenshot("upper-floor", "218")
	await _click(hud.get_node(PREP + "Resume"))
	var model: Node3D = world.get_node_or_null("Floor1/StagedDoll")
	_check(model != null and model.position.is_equal_approx(upper_site),
			"the committed mesh uses the snapped upstairs position")
	await _screenshot("upper-committed", "218")
	# Deterministic witness positions: the same X/Z downstairs cannot see
	# through the floor, but the same or neighboring upstairs cell can.
	var runtime := main._runtime
	var mara: Dictionary = runtime._actors[&"test_a"]
	mara.cell = Vector3i(1, 0, 0)
	main._process(0.4)
	_check(not mara.get("has_seen_doll", false), "no cross-floor discovery")
	mara.cell = Vector3i(4, 1, -1)
	mara.route.clear()
	main._process(0.5)
	_check(not mara.get("has_seen_doll", false), "same-room presence outside the encounter range is insufficient")
	mara.cell = upper_cell + Vector3i.RIGHT
	mara.route.clear()
	main._process(0.5)
	_check(mara.memory.any(func(entry: Dictionary) -> bool:
		return entry.cue == Runtime.Cue.DOLL_SEEN and entry.cell == upper_cell),
		"ordinary ticks record the actual upstairs source only after a nearby encounter")
	await _screenshot("upper-encounter", "218")
	main.free()


func _check_seated_discovery(scene: PackedScene, placement: Vector3i, should_notice: bool) -> void:
	var main := _start(scene, CHECKPOINT - 2 * 48)
	var hud := main.get_node("HouseHUD")
	var world := main.get_node("Dollhouse")
	var runtime := main._runtime
	var mara: Dictionary = runtime._actors[&"test_a"]
	var chair := &"parlor_chair"
	var approach := House.seat_approach(chair)
	mara.cell = approach
	mara.last_occupation = &"read"
	hud.set_paused(false)
	main._process(1.0)
	_check(hud.get_node("RoundCheckpoint").visible and mara.get("seated_at") == chair,
			"Mara starts seated in the real Parlor chair at the checkpoint")
	main._open_nightly_preparation()
	main._begin_preparation_drag(&"doll", Vector2.ZERO)
	main._propose_doll({"cell": placement, "on_furniture": false, "position": world._cell_center(placement)})
	main._confirm_nightly_preparation(&"doll")
	_check(not runtime.can_stage_doll() and not mara.get("has_seen_doll", false) and mara.fear == 0,
			"placing at %s stages the doll without discovery or appraisal" % placement)
	main._process(0.5)
	_check(main._clock.current_tick() == 3 and mara.get("seated_at") == chair and mara.cell == approach,
			"Mara stays seated on the first resumed tick and keeps the legal route origin")
	var noticed: bool = mara.memory.any(func(entry: Dictionary) -> bool:
		return entry.cue == Runtime.Cue.DOLL_SEEN and entry.cell == placement)
	_check(noticed == should_notice and mara.fear == int(should_notice),
			"at %s, firsthand discovery and unease match distance from the chair" % placement)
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
	await _click(hud.get_node(PREP + "Resume"))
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
		_mouse(position, pressed)
	await process_frame


func _start_drag(button: Button) -> void:
	await process_frame
	_mouse(button.get_global_rect().get_center(), true)


func _drop_at(world_position: Vector3, preview_capture := "") -> void:
	var point := root.get_camera_3d().unproject_position(world_position)
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(motion, true)
	await physics_frame
	await physics_frame
	if not preview_capture.is_empty():
		await _screenshot(preview_capture, "218")
	_mouse(point, false)
	await physics_frame
	await physics_frame
	await process_frame


func _mouse(position: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = position
	event.button_index = button
	event.pressed = pressed
	root.push_input(event, true)


func _press_key(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	root.push_input(event, true)
	await process_frame


func _screenshot(label: String, issue := "184") -> void:
	if "--screenshots" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		await process_frame
		RenderingServer.force_draw(false)
		var path := "res://.godot/issue-%s-%s.png" % [issue, label]
		_check(root.get_texture().get_image().save_png(path) == OK, "saved " + path)


func _check(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + message)
