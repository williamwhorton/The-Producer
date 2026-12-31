extends "res://tests/nightly_checkpoint.gd"
## Play the authored calendar and cast without moving actors or injecting events.

const FIRST_NIGHT := 1_350
const SECOND_NIGHT := 3_150
const WINDOW_TICKS := 75
const VERY_FAST_STEP := 0.125
const MAX_WAIT_FOR_PARLOR_REST := 450
const PARLOR := &"parlor"
const PARLOR_FLOOR := Vector3(-0.55, 0, 1.4)
const TABLETOP := Vector3(-2.72, 0.445, -0.75)
const BULB := Vector3(-2.5, preload("res://world/dollhouse.gd").BULB_HEIGHT, 1.0)
const RESULTS := "Results/Card/Content/"
const CAMERA_FIELDS := ["contestant_id", "source", "tick", "location", "activity", "facing", "gesture", "seat"]

var _main: Main
var _hud: CanvasLayer
var _cast_size := 2


func _run() -> void:
	if "--rowan-house-four" in OS.get_cmdline_user_args():
		_cast_size = 4
	change_scene_to_file("res://main.tscn")
	await scene_changed
	_bind()
	if await _play_multi_day():
		await _abandon_and_restart()
	if _failures == 0:
		print("PASS: Rowan House %d-person seed 21 multi-day continuity" % _cast_size)
	quit(int(_failures > 0))


func _bind() -> void:
	_main = current_scene
	_main.set_process(false)
	_main._scenario_seed = 21
	_hud = _main.get_node("HouseHUD")


func _play_multi_day() -> bool:
	await _click(_hud.get_node("Briefing/Center/Card/Content/Continue"))
	await _click(_hud.get_node("PreparationControls/Bulb"))
	var point := root.get_camera_3d().unproject_position(BULB)
	_mouse(point, true)
	_mouse(point, false)
	await physics_frame
	await physics_frame
	await _click(_hud.get_node("PreparationControls/StartPaused"))
	var runtime := _main._runtime
	if not _require(runtime != null, "Start paused creates the authored runtime"):
		return false
	var opening := runtime.camera_snapshot()
	_set_rate(0) # Slow: one second per tick.
	_main._process(10.0)
	_check(_main._clock.current_tick() == 0 and opening.contestants.size() == _cast_size
			and runtime.camera_snapshot() == opening and runtime.bulb_status(PARLOR) == Runtime.Bulb.READY
			and _hud.get_node(CALENDAR).text == "Day 1 · 08:00", "paused opening preserves cast and prepared bulb")
	var pause: Button = _hud.get_node("TimeControls/Pause")
	await _click(pause)
	_main._process(0.5)
	_check(_main._clock.current_tick() == 0 and is_equal_approx(_main._clock.tick_progress(), 0.5),
			"Slow resume advances exactly half a tick")
	_set_rate(2) # Fast: a quarter second per tick.
	_main._process(400.0)
	if not _checkpoint(FIRST_NIGHT, "Day 2 · 02:00", "Round 1 complete"):
		return false
	await _capture("first-checkpoint")
	var frozen := runtime.camera_snapshot()
	await _click(_hud.get_node(PANEL + "Continue"))
	await _start_drag(_hud.get_node(PREP + "Doll"))
	await _drop_at(TABLETOP)
	var placement: Dictionary = _main._doll_proposal.duplicate()
	_main._process(400.0)
	if not _require(placement.get("cell") == House.furniture_center_cell(&"table")
			and placement.get("on_furniture") and runtime.can_stage_doll()
			and _main._clock.current_tick() == FIRST_NIGHT and runtime.camera_snapshot() == frozen,
			"the valid Parlor tabletop proposal leaves the paused world untouched"):
		return false
	await _capture("tabletop-proposal")
	await _click(_hud.get_node(PREP + "Resume"))
	var world := _main.get_node("Dollhouse")
	var doll: Node3D = world.get_node_or_null("Floor0/StagedDoll")
	if not _require(doll != null and doll.position.is_equal_approx(placement.position)
			and not runtime.can_stage_doll() and _hud.get_node("Heading/Subtitle").text.contains("1 OF 1"),
			"one confirmation commits the prop into the visible world and spends the slot"):
		return false
	_set_rate(3) # Very Fast: one eighth of a second per tick.
	_main._process(400.0)
	_check(_main._clock.current_tick() == FIRST_NIGHT + WINDOW_TICKS
			and _hud.get_node(CALENDAR).text == "Day 2 · 03:00"
			and not _hud.get_node("RoundCheckpoint").visible, "the hour resolves through ordinary ticks")
	await _capture("after-window")
	await _observe_daytime_rest()
	if not _checkpoint(SECOND_NIGHT, "Day 3 · 02:00", "Round 2 complete"):
		return false
	_check(world.get_node_or_null("Floor0/StagedDoll") == doll
			and doll.position.is_equal_approx(placement.position)
			and runtime._doll_placement == placement
			and runtime._actors[&"test_a"].get("has_seen_doll", false)
			and runtime.bulb_status(PARLOR) == Runtime.Bulb.READY,
			"the same runtime prop and mesh persist, Mara encounters it, and the bulb is still ready")
	await _capture("second-checkpoint")
	await _click(_hud.get_node(PANEL + "History"))
	_check(runtime.attended_speech_history().is_empty()
			and _hud.get_node(PANEL + "Records").text == "No attended dialogue yet.",
			"unfocused play yields no recoverable dialogue or automatically generated event recap")
	await _click(_hud.get_node(PANEL + "Continue"))
	_check(not _hud.get_node(PREP + "Doll").visible, "the second night cannot place a duplicate doll")
	await _click(_hud.get_node(PREP + "Resume"))
	_check(_hud.get_node("Heading/Subtitle").text.contains("0 OF 1"), "second night skips with its slot unused")
	_main._process(400.0)
	_check(_main._clock.current_tick() == SECOND_NIGHT + WINDOW_TICKS
			and _hud.get_node(CALENDAR).text == "Day 3 · 03:00", "second one-hour window ends normally")
	await _use_retained_bulb()
	return true


func _observe_daytime_rest() -> void:
	var runtime := _main._runtime
	var bout := {}
	var camera_only := true
	for tick in range(FIRST_NIGHT + WINDOW_TICKS + 1, SECOND_NIGHT + 1):
		_main._process(VERY_FAST_STEP)
		for entry: Dictionary in runtime.camera_snapshot().contestants:
			camera_only = camera_only and _camera_evidence(entry, tick)
			# Both casts naturally use the upstairs reading chair after night one.
			if entry.get("seat") != &"reading_chair" or entry.activity != &"resting":
				continue
			var id: StringName = entry.contestant_id
			var previous: Vector2i = bout.get(id, Vector2i.ZERO)
			var length := previous.y + 1 if previous.x == tick - 1 else 1
			bout[id] = Vector2i(tick, length)
			var seat := House.furniture_center_cell(&"reading_chair")
			camera_only = camera_only and entry.location.cell == seat \
					and entry.location.room_id == &"reading_room"
			if length == 8:
				_hud.get_node("Floor").item_selected.emit(House.UPPER)
				var marker: Node3D = _main.get_node("Dollhouse")._contestant_markers[id]
				_check(marker.is_visible_in_tree() and marker.get_meta(&"cell") == seat
						and marker.get_node("PickBody/Figure").pose == &"seated_rest"
						and runtime._actors[id].cell == House.seat_approach(&"reading_chair"),
						"camera and furniture agree while the runtime keeps the walkable approach")
				print("Day 2 seated rest: %s, ticks %d–%d (8 consecutive samples)" % [id, tick - 7, tick])
				await _capture("seated-rest")
				_hud.get_node("Floor").item_selected.emit(House.GROUND)
				_check(camera_only, "camera conveys physical evidence without private state")
				# Continue with catch-up once a sustained bout has been verified.
				_main._process(400.0)
				return
	_check(false, "no sustained upstairs chair rest observed between the two nights")


func _use_retained_bulb() -> void:
	var runtime := _main._runtime
	var observed := {}
	# Use camera evidence to choose when to act. Give the authored cast at
	# most six in-world hours after the second preparation window.
	for waited in range(MAX_WAIT_FOR_PARLOR_REST + 1):
		for entry: Dictionary in runtime.camera_snapshot().contestants:
			if entry.location.room_id == PARLOR and entry.activity == &"resting":
				observed = entry
				break
		if not observed.is_empty():
			break
		if waited < MAX_WAIT_FOR_PARLOR_REST:
			_main._process(VERY_FAST_STEP)
	if not _require(not observed.is_empty(), "observe a Parlor rest before the later intervention"):
		return
	var before := _main._clock.current_tick()
	_check(_camera_evidence(observed, before), "the intervention is timed from current camera evidence")
	await _click(_hud.get_node("TimeControls/Pause"))
	var point := root.get_camera_3d().unproject_position(PARLOR_FLOOR)
	_mouse(point, true)
	_mouse(point, false)
	await physics_frame
	await physics_frame
	var choices: OptionButton = _hud.get_node("Interventions/Action")
	var pop := -1
	for index in choices.item_count:
		if choices.get_item_metadata(index) == &"pop_bulb":
			pop = index
	if not _require(pop >= 0 and choices.is_visible_in_tree()
			and _hud.get_node("Footer/Room").text == "Mic · Parlor",
			"the player can focus Parlor and select its still-available prepared bulb"):
		return
	choices.select(pop)
	await _click(_hud.get_node("Interventions/Confirm"))
	_main._process(5.0)
	_check(_main._clock.current_tick() == before and runtime.bulb_status(PARLOR) == Runtime.Bulb.READY
			and _hud.get_node("TimeControls/Orders").text == "Orders (1)",
			"the live order waits while paused after the second night")
	_set_rate(1) # Normal.
	await _click(_hud.get_node("TimeControls/Pause"))
	_main._process(0.5)
	var witness: Dictionary = runtime._actors[observed.contestant_id]
	var bulb_cell: Vector3i = Main.SkirmishPreparations.SITES.bulb[PARLOR]
	_check(witness.memory.any(func(entry: Dictionary) -> bool:
		return (entry.cue == Runtime.Cue.BULB_POP and entry.tick == before + 1
				and entry.cell == bulb_cell and not entry.has("reported_by"))),
			"the observed resting participant receives firsthand evidence from the actual fixture")
	var pop_cue: Label3D = _main.get_node("Dollhouse/PopCue")
	var flash: MeshInstance3D = _main.get_node("Dollhouse/BulbFlash")
	_check(_main._clock.current_tick() == before + 1 and runtime.bulb_status(PARLOR) == Runtime.Bulb.SPENT
			and runtime.dimmed_room_observations() == [
				{"source": &"house_cameras", "tick": before + 1, "room_id": PARLOR}]
			and pop_cue.is_visible_in_tree() and flash.is_visible_in_tree()
			and "Sharp pop" in _hud.get_node("Caption").text
			and not _hud.get_node("TimeControls/Orders").visible
			and runtime.attended_speech_history().is_empty(),
			"the next Normal tick spends the bulb and exposes only authorized light and sound evidence")
	print("Day 3 prepared Parlor bulb: tick %d, observed %s resting at tick %d" % [
		_main._clock.current_tick(), observed.contestant_id, before])
	await _capture("bulb-pop")
	_main._process(2.0)
	_check(runtime.bulb_status(PARLOR) == Runtime.Bulb.SPENT
			and not pop_cue.visible and not flash.visible and not "Sharp pop" in _hud.get_node("Caption").text
			and runtime.dimmed_room_observations().size() == 1,
			"the transient cue expires while the one-use resource and dimming stay changed")


func _abandon_and_restart() -> void:
	await _click(_hud.get_node("TimeControls/Abandon"))
	var dialog: ConfirmationDialog = _hud.get_node("AbandonConfirmation")
	_check(dialog.visible and _main._runtime.outcome() == Runtime.Outcome.ACTIVE,
			"abandonment requires confirmation")
	dialog.get_ok_button().pressed.emit()
	if not _require(_main._runtime.outcome() == Runtime.Outcome.ABANDONED
			and _hud.get_node("Results").visible
			and _hud.get_node(RESULTS + "Outcome").text == "Skirmish abandoned",
			"confirmed abandonment ends this run"):
		return
	await _capture("abandoned")
	_hud.get_node(RESULTS + "NewSkirmish").pressed.emit()
	await scene_changed
	_bind()
	_check(_hud.get_node("Briefing").visible and _main._runtime == null
			and not _main.has_node("Dollhouse/Floor0/StagedDoll") and _main._pending_orders.is_empty(),
			"New Skirmish clears the previous world and pending orders")
	await _click(_hud.get_node("Briefing/Center/Card/Content/Continue"))
	await _click(_hud.get_node("PreparationControls/StartPaused"))
	var runtime := _main._runtime
	_check(_main._clock.current_tick() == 0 and _hud.get_node(CALENDAR).text == "Day 1 · 08:00"
			and runtime.camera_snapshot().contestants.size() == _cast_size
			and runtime.outcome() == Runtime.Outcome.ACTIVE and runtime.attended_speech_history().is_empty()
			and runtime.bulb_status(PARLOR) == Runtime.Bulb.UNPREPARED and runtime.can_stage_doll(),
			"the fresh run restores the authored clock, cast and availability without carrying prior resources")
	await _capture("restart")


func _checkpoint(tick: int, date: String, title: String) -> bool:
	return _require(_main._clock.current_tick() == tick
			and _hud.get_node("RoundCheckpoint").visible and _hud.get_node(PANEL + "Date").text == date
			and _hud.get_node(PANEL + "Title").text == title, "expected checkpoint at %s, tick %d" % [date, tick])


func _set_rate(index: int) -> void:
	_hud.get_node("TimeControls/Speed").get_popup().index_pressed.emit(index)


func _camera_evidence(entry: Dictionary, tick: int) -> bool:
	return entry.source == &"house_cameras" and entry.tick == tick \
			and entry.keys().all(func(key: String) -> bool: return key in CAMERA_FIELDS) \
			and entry.location.keys().size() == 2


func _capture(label: String) -> void:
	await _screenshot(label, "245-%d" % _cast_size)


func _require(passed: bool, message: String) -> bool:
	_check(passed, message)
	return passed
