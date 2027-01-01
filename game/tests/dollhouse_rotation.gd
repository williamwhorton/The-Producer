extends SceneTree
## Exercise the playable HUD, camera and physics picking together.

const Main = preload("res://main.gd")
const Dollhouse = preload("res://world/dollhouse.gd")
const Controls = preload("res://tests/fixtures/gameplay_controls.gd")
const FLOOR_HEIGHT := Dollhouse.FLOOR_HEIGHT
const PARLOR_BULB := Vector3(-2.5, Dollhouse.BULB_HEIGHT, 1)
const DOLL_CELLS := [Vector3i(-2, 0, 2), Vector3i(1, 1, 1)]
const NIGHTLY := "NightlyPreparation/Content/"

var _main: Main
var _world: Dollhouse
var _hud: CanvasLayer
var _camera: Camera3D
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_main = preload("res://main.tscn").instantiate()
	root.add_child(_main)
	_world = _main.get_node("Dollhouse")
	_hud = _main.get_node("HouseHUD")
	_camera = root.get_camera_3d()
	_main._scenario.timing.start_second = 7190 # Ten in-game seconds before the checkpoint.
	await process_frame
	_check(not _hud.get_node("Rotation").visible, "rotation controls stay behind the briefing")
	await _click_control("Briefing/Center/Card/Content/Continue")
	await _check_preparation()
	await _check_live_and_nightly()
	_main.free()
	if _failures == 0:
		print("PASS: four reversible views on both floors, cutaway picking, targeting, paused focus and spatial placement")
	quit(0 if _failures == 0 else 1)


func _check_preparation() -> void:
	var original := _camera.transform
	var overview_size := _camera.size
	await _click_control("Rotation/Left")
	await _click_control("Rotation/Right")
	_check(_camera.transform.is_equal_approx(original), "left and right undo one another")
	var drag := InputEventMouseMotion.new()
	drag.position = _world._house_view().get_center()
	drag.relative = Vector2(24, -16)
	drag.button_mask = MOUSE_BUTTON_MASK_RIGHT
	root.push_input(drag, true)
	_mouse(drag.position, true, MOUSE_BUTTON_WHEEL_UP)
	var panned := _camera.transform
	var zoomed := _camera.size
	_check(not panned.origin.is_equal_approx(original.origin) and zoomed < overview_size,
			"pan and zoom use the viewport input path")

	for turn in 4:
		_check(_camera.basis.z.is_equal_approx(original.basis.z.rotated(Vector3.UP, turn * PI / 2)),
				"angle %d is a quarter-turn at the original pitch" % turn)
		_check(is_equal_approx(_camera.size, zoomed), "rotation preserves zoom")
		# A queued release must not install at a screen coordinate from an old view.
		Controls.begin_drag(_hud, &"bulb")
		_mouse(_world.screen_anchor(PARLOR_BULB), false)
		_hud.get_node("Rotation/Right").pressed.emit()
		await _settle()
		_check(_main._preparations.runtime_setup().bulb_cells.is_empty() and not _world.is_placement_dragging(),
				"rotation discards the stale release")
		Controls.begin_drag(_hud, &"bulb")
		await _settle()
		var hit := _world._pick(_world.screen_anchor(PARLOR_BULB))
		var fixture: StaticBody3D = hit.get("collider")
		_check(fixture != null and fixture.get_meta(&"target", &"") == &"bulb"
				and fixture.position.is_equal_approx(PARLOR_BULB)
				and fixture.get_child(1).material_overlay != null,
				"the same Parlor bulb picks and highlights at each orientation")
		await Controls.drop(_hud, _world.screen_anchor(PARLOR_BULB))
		_check(_main._preparations.runtime_setup().bulb_cells == [Vector3i(-3, 0, 1)],
				"drag and drop prepares the actual bulb")
		await _capture("ground-%d" % ((turn + 1) % 4))
		Controls.begin_drag(_hud, &"bulb")
		await Controls.drop(_hud, _world.screen_anchor(PARLOR_BULB))
		# The counter blocks this kitchen cell from one angle. Rotating lets
		# the same world point be picked without going through the counter.
		if turn in [0, 1]:
			var kitchen := Vector3(0.5, 0, -6)
			hit = _world._pick(_world.screen_anchor(kitchen))
			var kitchen_visible := kitchen.distance_to(hit.get("position", Vector3.INF)) < 0.08
			_check(kitchen_visible == (turn == 1), "rotation exposes Kitchen floor behind the counter")

		_main._show_floor(1)
		await _settle()
		_check(not _world.get_node("Floor0").visible and _world.get_node("Floor1").visible,
				"the upper cutaway never displays the ground floor")
		var upper := Vector3(1.5, FLOOR_HEIGHT, 1)
		hit = _world._pick(_world.screen_anchor(upper))
		_check(upper.distance_to(hit.get("position", Vector3.INF)) < 0.05
				and hit.collider.get_meta(&"room_id", &"") == &"reading_room",
				"upper floor ray hits the projected world position")
		var chair := _world._pick(_world.screen_anchor(Vector3(3.5, FLOOR_HEIGHT + 0.46, 3)))
		_check(chair.collider.get_meta(&"target", &"") == &"reading_chair",
				"Reading Room chair keeps its furniture target from all four views")
		var bath := Vector3(4.5, FLOOR_HEIGHT, -6)
		hit = _world._pick(_world.screen_anchor(bath))
		var bath_visible := bath.distance_to(hit.get("position", Vector3.INF)) < 0.08
		_check(bath_visible == (turn >= 2), "rotation exposes floor between the upstairs bath fixtures")
		await _capture("upper-%d" % ((turn + 1) % 4))
		_main._show_floor(0)
		await _settle()
	_check(_camera.transform.is_equal_approx(panned), "four turns and paired floor changes restore the panned transform")


func _check_live_and_nightly() -> void:
	await _click_control("Inventory/Items/doll/Controls/Retain")
	await _click_control("PreparationControls/StartPaused")
	await _click(_world.screen_anchor(Vector3(-1.5, 0, 2)))
	_check(_hud.get_node("Footer/Room").text == "Mic · Parlor", "room click focuses the Parlor")
	var observed := _main._runtime.camera_snapshot()
	await _click_control("Rotation/Left")
	await _capture("paused-live")
	_main._show_floor(1)
	await _settle()
	await _click_control("Rotation/Left")
	_check(_main._clock.current_tick() == 0 and _main._clock.tick_progress() == 0.0
			and _main._paused and _main._pending_orders.is_empty()
			and _main._runtime.camera_snapshot() == observed
			and _hud.get_node("Footer/Room").text == "Mic · Parlor",
			"paused rotation preserves the clock, orders, camera snapshot and off-floor microphone")
	for marker: Node3D in _world._contestant_markers.values():
		_check(not marker.visible and marker.get_node("PickBody").collision_layer == 0,
				"ground-floor participants are neither visible nor pickable upstairs")

	_main.set_process(false)
	_hud.get_node("TimeControls/Pause").button_pressed = false
	_main._process(1.0)
	await _click_control("RoundCheckpoint/Center/Card/Content/Continue")
	var floor_index := 0
	for cell: Vector3i in DOLL_CELLS:
		_main._show_floor(floor_index)
		for turn in 4:
			await _click_control("Rotation/Right")
			var position := Vector3(cell.x + 0.5, cell.y * FLOOR_HEIGHT, cell.z)
			var point := _world.screen_anchor(position)
			Controls.begin_drag(_hud, &"doll")
			var motion := InputEventMouseMotion.new()
			motion.position = point
			motion.button_mask = MOUSE_BUTTON_MASK_LEFT
			root.push_input(motion, true)
			await _settle()
			var preview := _world._portable_preview
			_check(preview != null and preview.visible and preview.position.is_equal_approx(position),
					"floor %d turn %d previews the same world cell" % [floor_index, turn])
			if turn == 3:
				await _capture("preview-floor-%d" % floor_index)
			_mouse(point, false)
			await _settle()
			_check(_main._doll_proposal.get("cell") == cell and _main._runtime.can_stage_doll(),
					"drop proposes the same world cell without spending the allowance")
		floor_index += 1
	var position: Vector3 = _main._doll_proposal.get("position", Vector3.INF)
	await _click_control(NIGHTLY + "Resume")
	var doll := _world.get_node_or_null("Floor1/StagedDoll") as Node3D
	await _click_control("Rotation/Right")
	_check(doll != null and doll.position.is_equal_approx(position) and not _main._runtime.can_stage_doll(),
			"staged doll stays on its committed anchor after rotation")
	await _capture("upper-staged")


func _click_control(path: String) -> void:
	await _click(_hud.get_node(path).get_global_rect().get_center())


func _click(position: Vector2) -> void:
	_mouse(position, true)
	_mouse(position, false)
	await _settle()


func _mouse(position: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = position
	event.button_index = button
	event.pressed = pressed
	root.push_input(event, true)


func _settle() -> void:
	await physics_frame
	await physics_frame
	await process_frame


func _capture(label: String) -> void:
	if "--screenshots" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
		RenderingServer.force_draw(false)
		_check(root.get_texture().get_image().save_png("res://.godot/issue-250-%s.png" % label) == OK,
				"saved " + label)


func _check(passed: bool, message: String) -> void:
	if not passed:
		_failures += 1
		push_error("FAIL: " + message)
