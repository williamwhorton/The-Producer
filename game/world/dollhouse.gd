extends Node3D

signal target_selected(room_id: StringName, target: StringName, anchor: Vector3, contestant_id: StringName)
signal selection_dismissed

const NO_ROOM := &""
const SELECTION_COLOR := Color("#887c61")
const STATIONARY_COLOR := Color("#dce8ee")
const MOVING_COLOR := Color("#ffe297")
const SOUND_DISPLAY_SECONDS := 1.0
const FLASH_SECONDS := 0.16
const DIMMED_FLOOR_FACTOR := 0.45

var _floors: Dictionary[StringName, MeshInstance3D] = {}
var _room_materials: Dictionary[StringName, Dictionary] = {}
var _dimmed_rooms: Array[StringName] = []
var _contestant_markers: Dictionary[StringName, Node3D] = {}
var _selection_material := StandardMaterial3D.new()
var _selected := NO_ROOM
var _pending_click := false
var _click_position := Vector2.ZERO
var _sound_time_left: Dictionary[StringName, float] = {}
var _flash_time_left := 0.0
var _interactive: Array[MeshInstance3D] = []
var _highlight_all := false
var _highlight_material := StandardMaterial3D.new()

@onready var _camera: Camera3D = $Camera3D
@onready var _initial_camera_size: float = _camera.size
@onready var _sound_labels := {
	&"telephone_ring": $RingCue, &"bulb_pop": $PopCue,
}


func _ready() -> void:
	_camera.look_at(Vector3(0, 0.25, 0))
	_selection_material.albedo_color = SELECTION_COLOR
	_highlight_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_highlight_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_highlight_material.albedo_color = Color(1.0, 0.83, 0.50, 0.32)
	$PopAudio.stream = _preview_pop_sound()


func show_plan(plan: Dictionary) -> void:
	var rim := Color("#252c3a")
	var room_colors := {
		&"parlor": Color("#697d77"), &"study": Color("#867268"),
		&"bedroom": Color("#77728a"), &"bathroom": Color("#567987"),
	}
	for room_id: StringName in plan.rooms:
		var bounds: Rect2i = plan.rooms[room_id]
		_box(_rect_center(bounds) + Vector3.DOWN * 0.31,
				Vector3(bounds.size.x + 0.35, 0.42, bounds.size.y + 0.35), rim)
		_box(_rect_center(bounds) + Vector3.DOWN * 0.1,
				Vector3(bounds.size.x, 0.20, bounds.size.y), room_colors.get(room_id, rim), room_id, true)
	for edge: Array in plan.walls:
		var outward: Vector3i = edge[1] - edge[0]
		# The near walls and interior partition are cut down for floor visibility.
		var tall := outward.x < 0 or outward.z < 0
		var height := 1.6 if tall else 0.2
		var center := _cell_center(edge[0]).lerp(_cell_center(edge[1]), 0.5)
		var size := Vector3(1, height, 0.15) if outward.x == 0 else Vector3(0.15, height, 1)
		_box(center + Vector3.UP * height / 2, size, Color("#566176") if tall else rim)
	for edge: Array in plan.exits:
		_draw_exit(edge[0], edge[1])
	_furnish(plan.obstacles)
	if not plan.example_route.is_empty():
		_draw_route(plan.example_route)


func show_prepared_fixture(target: StringName, room: StringName, cell: Vector3i) -> void:
	var details := {
		&"phone": [Vector3(0.42, 0.25, 0.34), Color("#9a4846"), 0.125],
		&"thermostat": [Vector3(0.26, 0.32, 0.16), Color("#8ba9b7"), 0.36],
		&"bulb": [Vector3(0.28, 0.25, 0.28), Color("#ded0a0"), 0.96],
	}
	var fixture: Array = details[target]
	var body := _box(_cell_center(cell) + Vector3.UP * fixture[2], fixture[0], fixture[1], room)
	body.set_meta(&"room_id", room)
	body.set_meta(&"target", target)
	_interactive.append(body.get_child(1))


func show_contestants(observed: Array[Dictionary]) -> void:
	var missing := _contestant_markers.keys()
	var cell_counts: Dictionary[Vector3i, int] = {}
	for entry: Dictionary in observed:
		var id: StringName = entry.contestant_id
		var cell: Vector3i = entry.location.cell
		var marker := _contestant_markers.get(id) as Node3D
		if marker == null:
			marker = _add_contestant_marker(id)
			_contestant_markers[id] = marker
		missing.erase(id)
		marker.position = _cell_center(cell)
		marker.get_node("PickBody").set_meta(&"room_id", entry.location.room_id)

		# Contestant routes can cross or share a cell. Stack the labels
		# without displacing the projected positions. Reserve space for a gesture
		# below each name when several contestants share a cell.
		var label: Label3D = marker.get_node("Identity")
		var rank: int = cell_counts.get(cell, 0)
		label.offset.y = rank * 100.0
		cell_counts[cell] = rank + 1
		label.modulate = MOVING_COLOR if entry.activity == &"moving" else STATIONARY_COLOR
		var gesture: Label3D = marker.get_node("Gesture")
		gesture.offset.y = label.offset.y - 42.0
		match entry.get("gesture"):
			&"fans_self":
				gesture.text = "Fans self"
			&"rubs_arms":
				gesture.text = "Rubs arms"
			&"turns_toward_sound":
				gesture.text = "Turns toward sound"
			&"raises_hands":
				gesture.text = "Raises hands"
			&"picks_up_book":
				gesture.text = "Picks up a book"
			_:
				match entry.activity:
					&"reading":
						gesture.text = "Reading"
					&"resting":
						gesture.text = "Resting"
					_:
						gesture.text = ""

	for id: StringName in missing:
		var marker: Node3D = _contestant_markers[id]
		_interactive.erase(marker.get_node("PickBody").get_child(1))
		$Contestants.remove_child(marker)
		marker.queue_free()
		_contestant_markers.erase(id)


func update_sound_cues(delta: float, events: Array[Dictionary]) -> void:
	for kind: StringName in _sound_labels:
		_sound_time_left[kind] = maxf(0.0, _sound_time_left.get(kind, 0.0) - delta)
	# The latest captured event of each kind restarts its cue at the observed
	# cell, even if several ticks elapsed before this rendered frame.
	for event: Dictionary in events:
		var label: Label3D = _sound_labels.get(event.kind)
		if label != null and event.get("location", {}).has("cell"):
			var source := _cell_center(event.location.cell) + Vector3.UP * 1.55
			label.position = source
			_sound_time_left[event.kind] = SOUND_DISPLAY_SECONDS
			if event.kind == &"bulb_pop":
				label.position.y += 0.35
		if event.kind in [&"bulb_pop", &"sharp_pop"]:
			$PopAudio.play()
	for kind: StringName in _sound_labels:
		_sound_labels[kind].visible = _sound_time_left[kind] > 0.0


func clear_sound_cues() -> void:
	_sound_time_left.clear()
	update_sound_cues(0.0, [])
	$PopAudio.stop()


func show_room_lighting(observed: Array[Dictionary]) -> void:
	var dimmed_rooms: Array[StringName] = []
	for entry: Dictionary in observed:
		dimmed_rooms.append(entry.room_id)
	if dimmed_rooms == _dimmed_rooms:
		return
	_dimmed_rooms = dimmed_rooms
	for room: StringName in _room_materials:
		for material: StandardMaterial3D in _room_materials[room]:
			material.albedo_color = _room_lit_color(room, _room_materials[room][material])
	_selection_material.albedo_color = _room_lit_color(_selected, SELECTION_COLOR)


func update_bulb_flash(delta: float, events: Array[Dictionary]) -> void:
	_flash_time_left = maxf(0.0, _flash_time_left - delta)
	# Use captured events rather than only the latest tick; fast-forwarding
	# several ticks in one frame must not swallow a flash.
	if not events.is_empty():
		$BulbFlash.position = _cell_center(events.back().location.cell) + Vector3.UP * 1.35
		_flash_time_left = FLASH_SECONDS
	$BulbFlash.visible = _flash_time_left > 0.0


func _room_lit_color(room: StringName, color: Color) -> Color:
	return color.darkened(1.0 - DIMMED_FLOOR_FACTOR) if room in _dimmed_rooms else color


func _preview_pop_sound() -> AudioStreamWAV:
	# Short placeholder transient, generated without touching simulation RNG.
	const SAMPLE_RATE := 22050
	const SAMPLE_COUNT := 1764
	var rng := RandomNumberGenerator.new()
	rng.seed = 122
	var pcm := PackedByteArray()
	pcm.resize(SAMPLE_COUNT * 2)
	for index in SAMPLE_COUNT:
		var decay := exp(-9.0 * index / SAMPLE_COUNT)
		pcm.encode_s16(index * 2, roundi(rng.randf_range(-1.0, 1.0) * decay * 19000))
	var sound := AudioStreamWAV.new()
	sound.format = AudioStreamWAV.FORMAT_16_BITS
	sound.mix_rate = SAMPLE_RATE
	sound.data = pcm
	return sound


func _add_contestant_marker(id: StringName) -> Node3D:
	var marker := Node3D.new()
	$Contestants.add_child(marker)
	var body := _box(Vector3(0, 0.25, 0), Vector3(0.26, 0.5, 0.26),
			STATIONARY_COLOR, NO_ROOM, false, marker)
	body.name = "PickBody"
	body.set_meta(&"target", &"contestant")
	body.set_meta(&"contestant_id", id)
	_interactive.append(body.get_child(1))
	var label := Label3D.new()
	label.name = "Identity"
	label.text = String(id)
	label.position.y = 0.73
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 48
	label.pixel_size = 0.007
	# This label represents the composite camera feed, even behind a prop.
	label.no_depth_test = true
	marker.add_child(label)
	var gesture := label.duplicate() as Label3D
	gesture.name = "Gesture"
	gesture.text = ""
	gesture.font_size = 36
	marker.add_child(gesture)
	return marker


func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode == KEY_ALT:
		_highlight_all = event.pressed


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_highlight_all = false


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		selection_dismissed.emit()
		return
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		var units_per_pixel := _camera.size / get_viewport().get_visible_rect().size.y
		var axes := _camera.transform.basis
		_camera.position += (axes.y * event.relative.y - axes.x * event.relative.x) * units_per_pixel
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				_click_position = event.position
				_pending_click = true
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				var factor := 1.1 if event.button_index == MOUSE_BUTTON_WHEEL_UP else 1.0 / 1.1
				_camera.size = clampf(_camera.size / factor,
						_initial_camera_size / 1.8, _initial_camera_size / 0.55)
			_:
				return
		get_viewport().set_input_as_handled()


func _physics_process(_delta: float) -> void:
	var hovered := _pick(get_viewport().get_mouse_position()) \
			if get_viewport().gui_get_hovered_control() == null else {}
	for mesh: MeshInstance3D in _interactive:
		var highlighted: bool = hovered.get("collider") == mesh.get_parent() or _highlight_all
		mesh.material_overlay = _highlight_material if highlighted else null
	if not _pending_click:
		return
	_pending_click = false
	var hit := _pick(_click_position)
	if hit.is_empty() or not hit.collider.has_meta(&"room_id"):
		selection_dismissed.emit()
		return
	var room_id: StringName = hit.collider.get_meta(&"room_id")
	_select_room(room_id)
	target_selected.emit(room_id, hit.collider.get_meta(&"target", &"room"), hit.position,
			hit.collider.get_meta(&"contestant_id", &""))


func _pick(point: Vector2) -> Dictionary:
	var origin := _camera.project_ray_origin(point)
	var direction := _camera.project_ray_normal(point)
	var ray := PhysicsRayQueryParameters3D.create(origin, origin + direction * _camera.far)
	return get_world_3d().direct_space_state.intersect_ray(ray)


func screen_anchor(point: Vector3) -> Vector2:
	return _camera.unproject_position(point)


func _select_room(room_id: StringName) -> void:
	if room_id == _selected:
		return
	if _floors.has(_selected):
		_floors[_selected].material_override = null
	_selected = room_id
	if _floors.has(_selected):
		_selection_material.albedo_color = _room_lit_color(_selected, SELECTION_COLOR)
		_floors[_selected].material_override = _selection_material


func _furnish(obstacles: Dictionary) -> void:
	var oak := Color("#795c46")
	var pine := Color("#bb9670")
	var velvet := Color("#68374a")

	var sofa := _rect_center(obstacles.sofa)
	_box(sofa + Vector3(0, 0.24, 0), Vector3(2.25, 0.48, 0.73), velvet, &"parlor")
	_box(sofa + Vector3(0, 0.50, -0.26), Vector3(2.25, 0.55, 0.17), velvet, &"parlor")
	var table := _rect_center(obstacles.table)
	_box(table + Vector3(0, 0.18, 0), Vector3(0.74, 0.36, 0.31), oak, &"parlor")
	_box(table + Vector3(0, 0.39, 0), Vector3(1.28, 0.11, 0.64), pine, &"parlor")

	var shelf := _rect_center(obstacles.bookshelf)
	_box(shelf + Vector3(0, 0.55, -0.24), Vector3(1.88, 1.10, 0.28), oak, &"study")
	_box(shelf + Vector3(0, 1.12, -0.18), Vector3(1.98, 0.12, 0.43), pine, &"study")
	for i in range(6):
		var cloth := velvet if i % 2 == 0 else Color("#b58952")
		_box(shelf + Vector3(-0.62 + 0.22 * i, 0.76, -0.04), Vector3(0.17, 0.37, 0.16), cloth, &"study")
	var desk := _rect_center(obstacles.desk)
	_box(desk + Vector3(0, 0.31, 0), Vector3(1.31, 0.62, 0.61), oak, &"study")
	_box(desk + Vector3(0, 0.66, 0), Vector3(1.55, 0.12, 0.83), pine, &"study")


func _draw_exit(inside: Vector3i, outside: Vector3i) -> void:
	var center := _cell_center(inside).lerp(_cell_center(outside), 0.5)
	var size := Vector3(0.9, 0.04, 0.24) if inside.x == outside.x else Vector3(0.24, 0.04, 0.9)
	_mesh_box(self, center, size, Color("#d4a563"))
	var signpost := Label3D.new()
	signpost.text = "EXIT"
	signpost.font_size = 25
	signpost.pixel_size = 0.009
	signpost.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	signpost.modulate = Color("#f7cc8f")
	signpost.position = center + Vector3(outside - inside) * 0.48 + Vector3.UP * 0.12
	add_child(signpost)


func _draw_route(cells: Array[Vector3i]) -> void:
	var overlay := Node3D.new()
	overlay.name = "NavigationPreview"
	add_child(overlay)
	var color := Color("#77e8ec")
	for index in cells.size():
		var center := _cell_center(cells[index]) + Vector3.UP * 0.025
		_mesh_box(overlay, center, Vector3(0.23, 0.02, 0.23), color, true)
		if index > 0:
			var previous := _cell_center(cells[index - 1]) + Vector3.UP * 0.025
			var size := (center - previous).abs() + Vector3(0.08, 0.01, 0.08)
			_mesh_box(overlay, center.lerp(previous, 0.5), size, color, true)


func _cell_center(cell: Vector3i) -> Vector3:
	return Vector3(cell.x + 0.5, 0, cell.z)


func _rect_center(bounds: Rect2i) -> Vector3:
	var center := Vector2(bounds.position) + Vector2(bounds.size) / 2
	return Vector3(center.x, 0, center.y - 0.5)


func _box(center: Vector3, size: Vector3, color: Color, room_id := NO_ROOM,
		is_floor := false, parent: Node3D = null) -> StaticBody3D:
	# The pick collider matches the mesh, so walls and furniture block floor picks.
	var body := StaticBody3D.new()
	body.position = center
	(parent if parent != null else self).add_child(body)

	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)

	var visual := _mesh_box(body, Vector3.ZERO, size, color, parent != null)
	if room_id != NO_ROOM:
		var materials: Dictionary = _room_materials.get_or_add(room_id, {})
		materials[visual.mesh.material] = color
	if is_floor:
		body.set_meta(&"room_id", room_id)
		_floors[room_id] = visual
		_interactive.append(visual)
	return body


func _mesh_box(
	parent: Node3D, center: Vector3, size: Vector3, color: Color, unshaded := false
) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	if unshaded:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.material = material
	var visual := MeshInstance3D.new()
	visual.mesh = mesh
	visual.position = center
	if unshaded:
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(visual)
	return visual
