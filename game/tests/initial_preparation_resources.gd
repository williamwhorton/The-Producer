extends SceneTree
## Replay the authored prep UI at both supported desktop sizes and in headless CI.

const Main = preload("res://main.gd")
const House = preload("res://simulation/house_layout.gd")
const Ledger = preload("res://simulation/intervention_ledger.gd")
const Controls = preload("res://tests/fixtures/gameplay_controls.gd")
const BULB := Vector3i(-3, 0, 1)
const PARLOR := &"parlor"
const ITEM_PATH := "Inventory/Items/%s/Controls/%s"

var _main: Main
var _hud: CanvasLayer
var _world: Node3D
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://main.tscn")
	await scene_changed
	await _enter_setup()
	await _install_heavy()
	_main._new_skirmish()
	await scene_changed
	await _enter_setup()
	await _retain_heavy()
	if _failures == 0:
		print("PASS: installed and retained allocations, conservation, invalid drops and refunds, paused start, committed resources and clean restart")
	quit(int(_failures > 0))


func _enter_setup() -> void:
	_main = current_scene
	_main.set_process(false)
	_hud = _main.get_node("HouseHUD")
	_world = _main.get_node("Dollhouse")
	await _click("Briefing/Center/Card/Content/Continue")
	_check_resources(23, 0, 0)
	_check(_snapshot().kit_capacity == 4, "Rowan House has four units of kit space")
	_check(_main._runtime == null and _main._equipment_entries().is_empty(), "fresh setup has no run or installed controls")


func _install_heavy() -> void:
	var bulb_position: Vector3 = _world._bulb_position(BULB)
	Controls.begin_drag(_hud, &"bulb")
	await _capture("targeting")
	await Controls.drop(_hud, Vector2(18, root.size.y * 0.5))
	_check_resources(23, 0, 0)
	Controls.begin_drag(_hud, &"bulb")
	_main._cancel_spatial_selection()
	await Controls.drop(_hud, _world.screen_anchor(bulb_position))
	_check_resources(23, 0, 0)
	await _drop_bulb(bulb_position)
	_check_resources(21, 0, 1)
	var first_units: Dictionary = _snapshot().units
	await _drop_bulb(bulb_position)
	_check_resources(23, 0, 0)
	await _drop_bulb(bulb_position)
	_check_resources(21, 0, 1)
	_check(not _snapshot().units.has(first_units.keys()[0]), "refund cannot duplicate or recycle a unit")

	# Four boards plus the remote devices use exactly 23 points.
	for cell: Vector3i in House.PREPARABLE_BOARDS.slice(0, 4):
		_check(_main._preparations.set_prepared_at(&"floorboards", cell, true), "eligible timber accepts preparation")
	_check(_main._preparations.set_prepared(&"thermostat", PARLOR, true), "Parlor thermostat fits alongside its board and bulb")
	_check(_main._preparations.set_prepared(&"bulb", &"study", true), "the Study can have a separate bulb")
	_main._set_fixture_targeting(&"phone")
	_main._prepare_targeted_site(House.PHONE_CELL)
	_check_resources(0, 0, 8)
	_check(not _main._preparations.set_prepared(&"bulb", &"dining", true), "reject additional installations at zero points")
	_check(_hud.get_node(ITEM_PATH % ["doll", "Retain"]).disabled, "unaffordable doll purchase is disabled")
	await _capture("installed")

	var study_bulb: Vector3i = _main._preparations.site_in_room(&"bulb", &"study")
	_main._set_fixture_targeting(&"bulb")
	_main._prepare_targeted_site(study_bulb)
	await _click(ITEM_PATH % ["doll", "Retain"])
	_check_resources(0, 2, 8)
	_check(_main._equipment_entries().size() == 3, "retaining the doll trades away the Study bulb control")
	await _click(ITEM_PATH % ["doll", "Refund"])
	_main._set_fixture_targeting(&"bulb")
	_main._prepare_targeted_site(study_bulb)
	_check_resources(0, 0, 8)

	_main._scenario.timing.nightly_checkpoint_second = 8 * 3600 + 96
	await _click("PreparationControls/StartPaused")
	var runtime := _main._runtime
	var installed := _snapshot()
	_main._start_skirmish()
	_main._change_kit(&"doll", true)
	_check(_main._runtime == runtime and _snapshot() == installed, "repeat start and post-start acquisition cannot change the loadout")
	_check(_main._equipment_entries().size() == 4, "only the four installed remote controls are offered")
	_check(Controls.issue_order(_hud, PARLOR, &"pop_bulb"), "prepared bulb has a live control")
	await _capture("paused")
	_main._process(1.0)
	_check(_snapshot() == installed and _main._clock.current_tick() == 0, "queued bulb does not spend while paused")
	var ticket: int = _main._pending_orders.keys()[0]
	_main._cancel_order(ticket)
	_check(_snapshot() == installed, "cancelling the queued order does not refund or spend stock")
	_check(Controls.issue_order(_hud, PARLOR, &"pop_bulb"), "cancelled order can be issued again")
	_hud.set_paused(false)
	_main._process(1.0)
	var bulb_id := _main._preparations.installed_unit(&"bulb", PARLOR)
	_check(_snapshot().units[bulb_id].state == Ledger.State.SPENT, "actual pop spends exactly the installed bulb")
	_check_resources(0, 0, 8)
	_main._open_nightly_preparation()
	_check(_hud.get_node(ITEM_PATH % ["doll", "Item"]).disabled, "empty kit cannot stage a free doll")
	_main._confirm_nightly_preparation(&"skip")
	_main._new_skirmish()
	_check(current_scene == _main, "New Skirmish is gated until results")
	_main._abandon_skirmish()


func _retain_heavy() -> void:
	for effect: StringName in [&"floorboards", &"thermostat", &"phone"]:
		_check(not _hud.has_node(ITEM_PATH % [effect, "Retain"]), "%s is install-only in setup" % effect)
		_main._change_kit(effect, true)
	_check_resources(23, 0, 0)
	var doll_for: StringName = _main._scenario.nightly_doll_for
	_main._scenario.nightly_doll_for = &""
	_main._refresh_preparation_inventory()
	_check(not _hud.get_node(ITEM_PATH % ["doll", "Retain"]).disabled,
			"doll availability does not require a named participant hook")
	_main._scenario.nightly_doll_for = doll_for
	_main._refresh_preparation_inventory()
	await _click(ITEM_PATH % ["doll", "Retain"])
	_check_resources(21, 2, 1)
	_main._change_kit(&"doll", true)
	_check_resources(19, 4, 2)
	_check(_hud.get_node(ITEM_PATH % ["bulb", "Retain"]).disabled, "a full kit cannot acquire a spare")
	_main._change_kit(&"bulb", true)
	_check_resources(19, 4, 2)
	await _click(ITEM_PATH % ["doll", "Refund"])
	_check_resources(21, 2, 1)
	await _click(ITEM_PATH % ["doll", "Refund"])
	_check_resources(23, 0, 0)
	await _click(ITEM_PATH % ["doll", "Retain"])
	var doll_id: int = _snapshot().units.keys()[0]
	_check_resources(21, 2, 1)
	await _capture("retained")
	_main._scenario.timing.nightly_checkpoint_second = 8 * 3600 + 48
	await _click("PreparationControls/Start")
	_check(_main._equipment_entries().is_empty(), "kit-only loadout starts with no installed controls")
	_main._process(0.5)
	await _click("RoundCheckpoint/Center/Card/Content/Continue")
	var before := _snapshot()
	var tabletop := Vector3(-2.72, 0.445, -0.75)
	Controls.begin_drag(_hud, &"doll")
	await Controls.drop(_hud, _world.screen_anchor(tabletop))
	_check(not _main._doll_proposal.is_empty(), "retained doll enables a valid nightly proposal")
	await _capture("nightly")
	await _click("NightlyPreparation/Content/DraftButtons/Cancel")
	_check(_snapshot() == before and _main._doll_proposal.is_empty(), "cleared proposal preserves the committed inventory")
	Controls.begin_drag(_hud, &"doll")
	await Controls.drop(_hud, _world.screen_anchor(tabletop))
	await _click("NightlyPreparation/Content/Resume")
	_main._confirm_nightly_preparation(&"doll")
	_check_resources(21, 0, 1)
	_check(_world.has_node("Floor0/StagedDoll") and _snapshot().open_night == 0
			and _snapshot().units[doll_id].state == Ledger.State.INSTALLED and not _main._can_stage_doll(),
			"one committed placement moves the same unit out of the kit")


func _drop_bulb(position: Vector3) -> void:
	Controls.begin_drag(_hud, &"bulb")
	await Controls.drop(_hud, _world.screen_anchor(position))


func _snapshot() -> Dictionary:
	return _main._preparations.ledger.snapshot()


func _check_resources(points: int, bulk: int, count: int) -> void:
	var snapshot := _snapshot()
	_check(snapshot.points_left == points and snapshot.kit_used == bulk and snapshot.units.size() == count,
			"expected %d points, %d bulk and %d units; got %s" % [points, bulk, count, snapshot])


func _click(path: String) -> void:
	var control: Control = _hud.get_node(path)
	var point := control.get_global_rect().get_center()
	Controls.mouse(root, point, true)
	Controls.mouse(root, point, false)
	await process_frame


func _capture(label: String) -> void:
	var arguments := OS.get_cmdline_user_args()
	if "--screenshots" not in arguments or DisplayServer.get_name() == "headless":
		return
	await physics_frame
	await process_frame
	RenderingServer.force_draw(false)
	var directory := "res://.godot"
	if "--record-evidence" in arguments:
		var evidence := {
			Vector2i(1248, 768): ["installed", "retained", "targeting", "nightly"],
			Vector2i(1600, 900): ["installed", "retained", "paused"],
		}
		if label in evidence.get(root.size, []):
			directory = "res://../docs/issue-281"
	var path := "%s/issue-281-%dx%d-%s.png" % [directory, root.size.x, root.size.y, label]
	_check(root.get_texture().get_image().save_png(path) == OK, "saved screenshot " + path)


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error("FAIL: " + message)
