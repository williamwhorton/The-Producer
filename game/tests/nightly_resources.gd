extends SceneTree
## Shipped Rowan House controls; shortened first day only. Subsequent boundaries
## and the preparation hour are reached through the ordinary scheduler.

const Main = preload("res://main.gd")
const Runtime = preload("res://simulation/contestant_runtime.gd")
const Ledger = preload("res://simulation/intervention_ledger.gd")
const Controls = preload("res://tests/fixtures/gameplay_controls.gd")
const NIGHT := "NightlyPreparation/Content/"
const ALLOWANCE := NIGHT + "Allowance"
const SELECTION := "Inventory/DollControls/Selection"
const PARLOR := &"parlor"
const BULB := Vector3i(-3, 0, 1)
const TABLE := Vector3(-2.72, 0.445, -0.75)
const SAME_CELL_TABLE := Vector3(-2.55, 0.445, -0.63)
const CLEAR_TABLE := Vector3(-2.62, 0.445, -0.98)
const FLOOR := Vector3(-2.5, 0, 1)
const OTHER_FLOOR := Vector3(-1.5, 0, 2)
const STUDY_FLOOR := Vector3(0.5, 0, 1)

var _main: Main
var _hud: CanvasLayer
var _world: Node3D
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://main.tscn")
	await scene_changed
	await _bind_setup()
	await _dolls()
	_main._abandon_skirmish()
	await _restart()
	var skipped := await _bulb(true)
	await _restart()
	var baseline := await _bulb(false)
	_check(skipped == baseline, "same seed, allocation and queued order produce the same window after cancel/skip and restart")
	if _failures == 0:
		print("PASS: finite nightly stock, atomic plans, relocation and recovery, spent-bulb reset, abort/restart and deterministic ordinary windows")
	quit(int(_failures > 0))


func _bind_setup() -> void:
	_main = current_scene
	_main.set_process(false)
	_main._scenario_seed = 21
	_main._scenario.timing.nightly_checkpoint_second = 8 * 3600 + 96
	_hud = _main.get_node("HouseHUD")
	_world = _main.get_node("Dollhouse")
	await _click("Briefing/Center/Card/Content/Continue")
	_check(_stock().units.is_empty() and _stock().points_left == 23,
			"new scenario has a fresh allocation")


func _restart() -> void:
	await _click("Results/Card/Content/NewSkirmish")
	if current_scene == _main:
		await scene_changed
	await _bind_setup()


func _dolls() -> void:
	await _click("Inventory/Items/doll/Controls/Retain")
	await _click("Inventory/Items/doll/Controls/Retain")
	await _click("PreparationControls/Start")
	_main._process(2.0)
	await _open_night()
	var before := _stock()
	var ids: Array = before.units.keys()
	await _drag(&"doll", TABLE)
	var first := _main._night_operations.duplicate(true)
	await _drag(&"doll", SAME_CELL_TABLE)
	_check(_remaining(2) and _main._night_operations == first,
			"overlapping footprints at different positions preserve the first placement")
	await _drag(&"doll", CLEAR_TABLE)
	var pair := _main._night_operations.duplicate(true)
	_check(_remaining(1) and pair.size() == 2 and pair[0].cell == pair[1].cell
			and pair[0].on_furniture and pair[1].on_furniture
			and pair[1].position.distance_to(CLEAR_TABLE) < 0.01,
			"two clear tabletop positions in one cell each cost one action: %s" % [pair])
	await _drag(&"doll", SAME_CELL_TABLE)
	_check(_remaining(1) and _main._night_operations == pair,
			"an overlapping revision preserves both clear placements")
	await _capture("same-cell-draft")
	_main._process(600.0)
	_check(_stock().units == before.units and _world._staged_dolls.is_empty()
			and _main._clock.current_tick() == 2, "drafts do not install anything or advance time")
	await _click(NIGHT + "Resume")
	_main._confirm_nightly_preparation(&"commit")
	_check(_stock().kit_used == 0 and _world._staged_dolls.size() == 2
			and _world._staged_dolls[ids[0]].position.distance_to(TABLE) < 0.01
			and _world._staged_dolls[ids[1]].position.distance_to(CLEAR_TABLE) < 0.01,
			"both dolls commit once at their precise positions")
	await _capture("same-cell-committed")
	await _next_night()
	_check(_remaining(3), "the unused action does not carry over")
	_select_doll(ids[1])
	await _drag(&"doll", SAME_CELL_TABLE)
	_check(_remaining(3) and _main._night_operations.is_empty(),
			"an installed doll still blocks an overlapping relocation the following night")
	await _click("Inventory/DollControls/Recover")
	await _click(NIGHT + "Resume")
	_check(_stock().kit_used == 2 and _world._staged_dolls.size() == 1,
			"one recovery leaves the other same-cell doll installed")
	await _next_night()
	await _drag(&"doll", FLOOR)
	_select_doll(ids[0])
	await _drag(&"doll", OTHER_FLOOR)
	_check(_remaining(0) and _stock().kit_used == 2
			and _main._runtime.prepared_dolls()[ids[0]].on_furniture, "place plus relocate costs 1 + 2; old doll stays until commit")
	await _capture("multi-action")
	await _click(NIGHT + "DraftButtons/Undo")
	_check(_remaining(2), "undo last preserves the other placement")
	await _drag(&"doll", STUDY_FLOOR)
	_check(_remaining(0), "a revised relocation can use a different room")
	var revised_plan := _main._night_operations.duplicate(true)
	await _drag(&"doll", FLOOR)
	_check(_main._night_operations == revised_plan and _remaining(0),
			"moving onto the other doll's drafted position preserves the valid plan")
	var original: Dictionary = _main._runtime.prepared_dolls()[ids[0]]
	await _drag(&"doll", SAME_CELL_TABLE)
	var relocation: Dictionary = _main._night_operations.back()
	_check(_remaining(0) and relocation.cell == original.cell and relocation.on_furniture
			and relocation.position.distance_to(SAME_CELL_TABLE) < 0.01
			and _main._runtime.prepared_dolls()[ids[0]] == original,
			"a precise same-cell tabletop relocation replaces the draft without moving the committed doll")
	await _click(NIGHT + "Resume")
	_check(_main._runtime.prepared_dolls().size() == 2 and _stock().kit_used == 0,
			"both changes publish together, with no stock increase")
	_check(_main._runtime.prepared_dolls()[ids[0]].position.distance_to(SAME_CELL_TABLE) < 0.01
			and _world._staged_dolls[ids[0]].position.distance_to(SAME_CELL_TABLE) < 0.01,
			"commit moves the original doll to the new tabletop position")
	await _next_night()
	_select_doll(ids[0])
	await _click("Inventory/DollControls/Recover")
	_select_doll(ids[1])
	await _click("Inventory/DollControls/Recover")
	_check(_remaining(1) and _stock().kit_used == 0, "two recoveries draft without depositing stock")
	await _click(NIGHT + "Resume")
	_check(_stock().kit_used == 4 and _world._staged_dolls.is_empty()
			and _stock().units[ids[0]].state == Ledger.State.RECOVERED
			and _stock().units[ids[1]].state == Ledger.State.RECOVERED, "recovery returns both original units")


func _bulb(exercise_reset: bool) -> Dictionary:
	await _click("Inventory/Items/bulb/Controls/Retain")
	await _click("Inventory/Items/doll/Controls/Retain")
	var bulb_position: Vector3 = _world._bulb_position(BULB)
	await _drag(&"bulb", bulb_position)
	_check(_main._preparations.set_prepared(&"phone", PARLOR, true), "phone fixture prepared")
	await _click("PreparationControls/StartPaused")
	_check(Controls.issue_order(_hud, PARLOR, &"pop_bulb"), "pop goes through the existing live control")
	_hud.set_paused(false)
	_main._process(2.0)
	await _open_night()
	var original := _main._preparations.installed_unit(&"bulb", PARLOR)
	_check(_stock().units[original].state == Ledger.State.SPENT and _stock().kit_used == 3,
			"one executed pop spends the installed unit, not the retained spare")
	if exercise_reset:
		await _drag(&"doll", TABLE)
		await _drag(&"bulb", bulb_position)
		_check(_remaining(2) and _main._night_operations.size() == 1, "a three-action reset cannot borrow against an existing draft")
		await _click(NIGHT + "DraftButtons/Cancel")
		_check(_remaining(3) and _stock().kit_used == 3, "clear restores both allowance and unassigned stock")
		await _drag(&"bulb", _world._bulb_position(Vector3i(1, 0, 0)))
		_check(_remaining(3), "an incompatible or unprepared fixture does not draft a reset")
	await _click(NIGHT + "Resume")
	_main._process(400.0)
	_check(_main._clock.current_tick() == 77, "empty commit advances the fixed window in 75 ordinary ticks")
	var after := {"camera": _main._runtime.camera_snapshot(), "inventory": _stock(), "tick": _main._clock.current_tick()}
	if not exercise_reset:
		return after
	_main._process(1_200.0)
	await _open_night()
	Controls.begin_drag(_hud, &"bulb")
	if "--screenshots" in OS.get_cmdline_user_args():
		var motion := InputEventMouseMotion.new()
		motion.position = _world.screen_anchor(bulb_position)
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		root.push_input(motion, true)
		await physics_frame
		await physics_frame
	await _capture("reset-targeting")
	await Controls.drop(_hud, _world.screen_anchor(bulb_position))
	_check(_remaining(0) and _main._runtime.bulb_status(PARLOR) == Runtime.Bulb.SPENT,
			"the cost-three draft leaves the fixture spent")
	await _capture("reset-draft")
	_check(_main._runtime.replace_spent_bulb(PARLOR)
			and _main._runtime.bulb_status(PARLOR) == Runtime.Bulb.REPLACED,
			"ordinary replacement does not rearm the effect or invalidate its reset")
	await _click(NIGHT + "Resume")
	var spare := _main._preparations.installed_unit(&"bulb", PARLOR)
	_check(spare != original and _stock().units[original].cell == null
			and _stock().units[spare].state == Ledger.State.INSTALLED
			and _main._runtime.bulb_status(PARLOR) == Runtime.Bulb.READY, "only a distinct spare rearms that fixture")
	_hud.set_paused(true)
	_check(Controls.issue_order(_hud, PARLOR, &"pop_bulb")
			and Controls.issue_order(_hud, PARLOR, &"ring"), "reset bulb and repeatable phone enter the ordinary live queue")
	_main._process(10.0)
	_check(_main._pending_orders.size() == 2 and _stock().units[spare].state == Ledger.State.INSTALLED,
			"paused orders do not spend stock")
	_hud.set_paused(false)
	await _next_night()
	_check(_remaining(3) and _stock().units[spare].state == Ledger.State.SPENT
			and _hud.get_node("Inventory/Items/bulb/Controls/Item").disabled,
			"the second pop spends the spare; neither bulb refills on the new night")
	await _drag(&"doll", TABLE)
	var old_ledger := _main._preparations.ledger
	var saved: Dictionary = _stock().units
	await _click("NightAbandon")
	var dialog: ConfirmationDialog = _hud.get_node("AbandonConfirmation")
	_check(dialog.visible and _remaining(2), "abandon prompts while the planned placement is still uncommitted")
	dialog.hide()
	dialog.confirmed.emit()
	_check(old_ledger.snapshot().units == saved and old_ledger.snapshot().open_night == 0
			and _world._staged_dolls.is_empty(), "abandon discards the draft with no partial application")
	return after


func _open_night() -> void:
	_check(_main._checkpoint_open and _main._paused, "ordinary clock reached a paused checkpoint")
	await _click("RoundCheckpoint/Center/Card/Content/Continue")


func _next_night() -> void:
	_main._process(600.0)
	_main._process(1_200.0)
	await _open_night()


func _select_doll(id: int) -> void:
	var select: OptionButton = _hud.get_node(SELECTION)
	select.get_popup().index_pressed.emit(select.get_item_index(id))


func _remaining(count: int) -> bool:
	return _hud.get_node(ALLOWANCE).text == "%d / 3 actions remaining" % count


func _stock() -> Dictionary:
	return _main._preparations.ledger.snapshot()


func _drag(effect: StringName, target: Vector3) -> void:
	Controls.begin_drag(_hud, effect)
	await Controls.drop(_hud, _world.screen_anchor(target))


func _click(path: String) -> void:
	await process_frame
	var point: Vector2 = _hud.get_node(path).get_global_rect().get_center()
	Controls.mouse(root, point, true)
	Controls.mouse(root, point, false)
	await process_frame


func _capture(state: String) -> void:
	if "--screenshots" not in OS.get_cmdline_user_args():
		return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	var directory := "res://.godot"
	var record := "multi-action"
	if root.size.x == 1248:
		record = "reset-targeting"
	elif root.size.x == 1600:
		record = "reset-draft"
	if "--record-evidence" in OS.get_cmdline_user_args() and state in ["multi-action", record]:
		directory = "res://../docs/issue-282"
	var path := "%s/issue-282-%dx%d-%s.png" % [directory, root.size.x, root.size.y, state]
	_check(image != null and image.save_png(path) == OK, "saved capture %s" % path)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
