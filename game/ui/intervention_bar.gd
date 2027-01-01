extends HBoxContainer
## Producer-owned equipment only. The room selector filters controls, not cameras.

signal order_requested(room: StringName, action: StringName)

var _equipment: Array[Dictionary]
var _room: StringName
var _grouped := false
var _room_menu := OptionButton.new()
var _scroll := ScrollContainer.new()
var _controls := HBoxContainer.new()
var _empty := Label.new()


func _ready() -> void:
	_room_menu.tooltip_text = "Filter intervention controls by room. Does not move the view or microphone."
	_room_menu.item_selected.connect(_select_room)
	add_child(_room_menu)
	_scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.follow_focus = true
	add_child(_scroll)
	_scroll.add_child(_controls)
	_empty.text = "No remotely controllable interventions installed"
	_controls.add_child(_empty)
	resized.connect(_fit_controls)
	_room_menu.hide()


func show_equipment(equipment: Array[Dictionary]) -> void:
	if equipment == _equipment:
		return
	_equipment = equipment
	_room_menu.clear()
	var rooms := {}
	for entry: Dictionary in equipment:
		if not rooms.has(entry.room):
			rooms[entry.room] = true
			_room_menu.add_item(entry.site)
			var index := _room_menu.item_count - 1
			_room_menu.set_item_metadata(index, entry.room)
			if entry.room == _room:
				_room_menu.select(index)
	if _room_menu.item_count > 0:
		_room = _room_menu.get_selected_metadata()
	_rebuild()
	_fit_controls()


func _select_room(index: int) -> void:
	_room = _room_menu.get_item_metadata(index)
	_scroll.scroll_horizontal = 0
	_rebuild()


func _fit_controls() -> void:
	if size.x <= 0:
		return
	var needed := 0.0
	var font := get_theme_default_font()
	var font_size := get_theme_default_font_size()
	for entry: Dictionary in _equipment:
		needed += font.get_string_size(_title(entry), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x + 42.0
	var grouped := needed > size.x and _room_menu.item_count > 1
	if grouped != _grouped:
		_grouped = grouped
		_room_menu.visible = grouped
		_scroll.scroll_horizontal = 0
		_rebuild()


func _title(entry: Dictionary) -> String:
	return "%s · %s [%s]" % [entry.site, entry.function, entry.state]


func _rebuild() -> void:
	for child: Node in _controls.get_children():
		if child != _empty:
			_controls.remove_child(child)
			child.queue_free()
	_empty.visible = _equipment.is_empty()
	_room_menu.visible = _grouped and not _equipment.is_empty()
	for entry: Dictionary in _equipment:
		if _grouped and entry.room != _room:
			continue
		var control: BaseButton
		if entry.actions.size() == 1:
			var button := Button.new()
			button.pressed.connect(order_requested.emit.bind(entry.room, entry.actions.keys()[0]))
			control = button
		else:
			var menu := MenuButton.new()
			var popup := menu.get_popup()
			for action: StringName in entry.actions:
				popup.add_item(entry.actions[action])
			popup.index_pressed.connect(_choose_setting.bind(entry))
			control = menu
		control.text = _title(entry)
		control.disabled = not entry.enabled
		control.add_theme_color_override("font_disabled_color", Color("#a0aab7"))
		control.set_meta(&"room", entry.room)
		control.set_meta(&"effect", entry.effect)
		_controls.add_child(control)


func _choose_setting(index: int, entry: Dictionary) -> void:
	order_requested.emit(entry.room, entry.actions.keys()[index])
