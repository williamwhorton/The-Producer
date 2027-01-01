extends SceneTree
## Exercise the shipped bar with synthetic equipment, using the real Rowan House viewport.

const BANDS := ["Basement", "Ground", "Upper", "Attic"]
const FUNCTIONS := ["Ring phone", "Pop bulb", "Temperature", "Switch light"]
const Controls = preload("res://tests/fixtures/gameplay_controls.gd")

var _main: Node
var _bar: HBoxContainer
var _issued: Array[Array] = []
var _failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	change_scene_to_file("res://main.tscn")
	await scene_changed
	_main = current_scene
	_main.set_process(false)
	var hud := _main.get_node("HouseHUD")
	hud.enter_preparation()
	hud.show_live_controls()
	_bar = hud.get_node("Equipment")
	_bar.order_requested.connect(func(room: StringName, action: StringName) -> void:
		_issued.append([room, action]))
	await process_frame

	var distributed: Array[Dictionary] = []
	var concentrated: Array[Dictionary] = []
	for floor_index: int in BANDS.size():
		for room_index in 6 + floor_index % 3:
			distributed.append(_equipment(floor_index, room_index, room_index % 3))
			if room_index < (3 if floor_index < 2 else 2):
				for effect: int in FUNCTIONS.size():
					concentrated.append(_equipment(floor_index, room_index, effect))

	_bar.show_equipment(distributed.slice(0, 2))
	await process_frame
	_check(not _bar._room_menu.visible and _bar._controls.get_child_count() == 3,
			"two interventions remain directly accessible")
	await _exercise(distributed, 27, 1, "distributed")
	await _exercise(concentrated, 10, 4, "concentrated")
	if _failures == 0:
		print("PASS: 27 distributed fixtures and 40 concentrated fixtures across 4 floors; all room/action pairs reachable")
	quit(int(_failures > 0))


func _equipment(floor_index: int, room_index: int, effect: int) -> Dictionary:
	var actions := {StringName("action_%d" % effect): FUNCTIONS[effect]}
	if effect == 2:
		actions = {&"hot": "Hot", &"cold": "Cold", &"comfortable": "Normal"}
	return {
		"room": StringName("%d_%d" % [floor_index, room_index]),
		"site": "%s / Room %d" % [BANDS[floor_index], room_index + 1],
		"function": FUNCTIONS[effect], "effect": effect,
		"state": "available", "actions": actions, "enabled": true,
	}


func _exercise(entries: Array[Dictionary], room_count: int, per_room: int, label: String) -> void:
	_bar.show_equipment(entries)
	await process_frame
	var menu: OptionButton = _bar._room_menu
	var world := _main.get_node("Dollhouse")
	var camera := root.get_camera_3d().transform
	_check(menu.visible and menu.item_count == room_count, label + ": one filter entry per room")
	_check(_bar.get_global_rect().position.y >= world._house_view().end.y
			and root.get_visible_rect().encloses(_bar.get_global_rect()), label + ": bar stays below the house")
	for index in menu.item_count:
		menu.get_popup().index_pressed.emit(index)
		var room: StringName = menu.get_item_metadata(index)
		var site := menu.get_item_text(index)
		await process_frame
		var controls: Array[Node] = _bar._controls.get_children().slice(1)
		_check(controls.size() == per_room, label + ": correct equipment count at " + site)
		for control: BaseButton in controls:
			_check(control.text.begins_with(site) and control.get_meta(&"room") == room,
					label + ": correct floor-qualified target")
			_bar._scroll.ensure_control_visible(control)
			await process_frame
			var hit := control.get_global_rect().intersection(_bar._scroll.get_global_rect())
			_check(hit.has_area(), label + ": control reachable after scrolling")
			if control is MenuButton:
				control.get_popup().index_pressed.emit(2)
			else:
				Controls.mouse(root, hit.get_center(), true)
				Controls.mouse(root, hit.get_center(), false)
			var effect: int = control.get_meta(&"effect")
			var expected := &"comfortable" if effect == 2 else StringName("action_%d" % effect)
			_check(not _issued.is_empty() and _issued.pop_back() == [room, expected],
					label + ": sends the selected room and action")
		if index == 0 and "--screenshots" in OS.get_cmdline_user_args() and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			_check(root.get_texture().get_image().save_png("res://.godot/issue-257-%s.png" % label) == OK,
					label + ": capture saved")
	_check(root.get_camera_3d().transform == camera and _main._selected_room == &"",
			label + ": equipment filtering and orders do not steer the house")


func _check(condition: bool, message: String) -> void:
	if not condition:
		_failures += 1
		push_error(message)
