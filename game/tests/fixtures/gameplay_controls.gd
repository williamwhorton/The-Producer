extends RefCounted
## Drive the shipped UI with viewport-local input in integration replays.


static func mouse(view: Viewport, point: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = point
	event.pressed = pressed
	view.push_input(event, true)


static func begin_drag(hud: CanvasLayer, effect: StringName) -> void:
	var item: Button = hud.get_node("Inventory/Items/%s/Controls/Item" % effect)
	mouse(hud.get_viewport(), item.get_global_rect().get_center(), true)


static func drop(hud: CanvasLayer, point: Vector2) -> void:
	var view := hud.get_viewport()
	var motion := InputEventMouseMotion.new()
	motion.position = point
	motion.button_mask = MOUSE_BUTTON_MASK_LEFT
	view.push_input(motion, true)
	mouse(view, point, false)
	await view.get_tree().physics_frame
	await view.get_tree().physics_frame
	await view.get_tree().process_frame


static func intervention(hud: CanvasLayer, room: StringName, effect: StringName) -> BaseButton:
	for node: Node in hud.get_node("Equipment")._controls.get_children():
		if node.get_meta(&"room", &"") == room and node.get_meta(&"effect", &"") == effect:
			return node
	return null


static func filter_equipment(hud: CanvasLayer, room: StringName) -> void:
	var filter: OptionButton = hud.get_node("Equipment")._room_menu
	if filter.visible:
		for index in filter.item_count:
			if filter.get_item_metadata(index) == room:
				filter.get_popup().index_pressed.emit(index)
				return


static func issue_order(hud: CanvasLayer, room: StringName, action: StringName) -> bool:
	filter_equipment(hud, room)
	var effect := &"phone" if action == &"ring" else (&"bulb" if action == &"pop_bulb" else &"thermostat")
	var control := intervention(hud, room, effect)
	if control == null or control.disabled:
		return false
	if control is MenuButton:
		var index := [&"hot", &"cold", &"comfortable"].find(action)
		if index == -1:
			return false
		control.get_popup().index_pressed.emit(index)
	else:
		control.pressed.emit()
	return true
