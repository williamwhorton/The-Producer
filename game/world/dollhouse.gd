extends Node3D

signal target_selected(room_id: StringName, target: StringName, anchor: Vector3, contestant_id: StringName)
signal selection_dismissed
signal cancel_requested
signal fixture_targeted(cell: Variant)
signal portable_dropped(placement: Dictionary)
signal placement_floor_requested(floor: int)

const NO_ROOM := &""
const SELECTION_COLOR := Color("#887c61")
const PARTICIPANT_PICK_LAYER := 1 << 8
const PARTICIPANT_OCCUPANCY_LAYER := 1 << 9
const SHARED_CELL_SPACING := 0.68
const PASSING_LANE_OFFSET := 0.36
const IDENTITY_ROW_HEIGHT := 0.44
const SOUND_DISPLAY_SECONDS := 1.0
const FLASH_SECONDS := 0.16
const DIMMED_FLOOR_FACTOR := 0.45
const FLOOR_HEIGHT := 3.3
const INSPECTION_SIZE := 4.5
const ZOOM_STEP := 1.1
# Logical pixels reserved by the compact HouseHUD control strips.
const CONTROL_STRIP := 48.0
const NAVIGATION_AND_ACTION_STRIP := 88.0
const CAMERA_PIVOT := Vector3(0.5, 0.25, -1.8)
const WALL_CUT_HEIGHT := 0.24
const WALL_BACKDROP_HEIGHT := 1.65
const WALL_CUT_COLOR := Color("#252c3a")
const WALL_BACKDROP_COLOR := Color("#566176")
const ADULT_SCALE := Vector3(1.13, 2.07, 1.13)
const House = preload("res://simulation/house_layout.gd")
const STAIR_START := House.STAIR_START
const STAIR_END := House.STAIR_END
const STAIR_TREADS := House.STAIR_TREADS
const UPPER_VISIBLE_TREADS := 6
const UPPER_STAIR_START := STAIR_END - (STAIR_END - STAIR_START) * UPPER_VISIBLE_TREADS / STAIR_TREADS
const EffectSounds = preload("res://world/effect_sounds.gd")
const ParticipantFigure = preload("res://world/participant_figure.gd")
const BULB_HEIGHT := 2.48
const DOLL_PARTS := [
	[0.13, Vector3(0.27, 0.26, 0.20), Color("#8e4e64")],
	[0.36, Vector3(0.19, 0.20, 0.17), Color("#f0d8c4")],
]
const DOLL_CLEARANCE := Vector3(0.27, 0.46, 0.20)

var _floors: Dictionary[StringName, MeshInstance3D] = {}
var _floor_views: Dictionary[int, Node3D] = {}
var _exterior_walls: Dictionary[StaticBody3D, Vector3] = {}
var _displayed_floor := 0
var _overview_meshes: Dictionary[int, Array] = {}
var _overview_size: float
var _at_overview := true
var _dock_width := 0.0
var _participant_motion: Dictionary[Node3D, Dictionary] = {}
var _stairs: Array
var _room_materials: Dictionary[StringName, Dictionary] = {}
var _dimmed_rooms: Array[StringName] = []
var _contestant_markers: Dictionary[StringName, Node3D] = {}
var _selection_material := StandardMaterial3D.new()
var _selected := NO_ROOM
var _pending_click := false
var _click_position := Vector2.ZERO
var _sound_time_left: Dictionary[StringName, float] = {}
var _flash_time_left := 0.0
var _effect_audio_muted := false
var _flashes_reduced := false
var _apparitions: Array[MeshInstance3D] = []
var _interactive: Array[MeshInstance3D] = []
var _available_fixtures: Dictionary = {}
var _highlight_held := false
var _highlight_toggled := false
var _highlight_material := StandardMaterial3D.new()
var _fixture_highlight_material: StandardMaterial3D
var _fixture_target: StringName
var _fixture_rooms: Array[StringName] = []
var _portable_rooms: Array[StringName] = []
var _invalid_room_material := StandardMaterial3D.new()
var _valid_drop_material: StandardMaterial3D
var _installed_highlight_material: StandardMaterial3D
var _targeted_installed_sites: Array
var _targeted_valid_sites: Array
var _dragging_portable := false
var _drag_point: Vector2
var _release_point: Variant
var _portable_preview: Node3D
var _portable_preview_floor := -1
var _draft_doll_markers: Array[Node3D] = []
var _staged_dolls: Dictionary[int, Node3D] = {}
var _portable_drop_allowed: Callable
var _portable_shape := BoxShape3D.new()
var context_selection_enabled := true

@onready var _camera: Camera3D = $Camera3D
@onready var _sound_labels := {
	&"telephone_ring": $RingCue, &"bulb_pop": $PopCue,
}
@onready var _effect_players := {
	&"telephone_ring": $RingAudio, &"bulb_pop": $PopAudio,
	&"knock": $KnockAudio, &"floorboard_creak": $CreakAudio,
}


func _ready() -> void:
	_camera.look_at(Vector3(0.5, 0.25, -1.8))
	_overview_size = _camera.size
	get_viewport().size_changed.connect(_update_overview)
	_selection_material.albedo_color = SELECTION_COLOR
	_highlight_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_highlight_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_highlight_material.albedo_color = Color(1.0, 0.83, 0.50, 0.32)
	_fixture_highlight_material = _highlight_material.duplicate()
	_fixture_highlight_material.albedo_color = Color(0.36, 0.94, 0.81, 0.75)
	_installed_highlight_material = _highlight_material.duplicate()
	_installed_highlight_material.albedo_color = Color(1.0, 0.74, 0.35, 0.85)
	_invalid_room_material.albedo_color = Color("#47505b")
	_valid_drop_material = _fixture_highlight_material.duplicate()
	_valid_drop_material.albedo_color = Color(0.52, 1.0, 0.86, 1.0)
	_portable_shape.size = DOLL_CLEARANCE
	for kind: StringName in _effect_players:
		_effect_players[kind].stream = EffectSounds.create(kind)


func show_plan(plan: Dictionary) -> void:
	var rim := WALL_CUT_COLOR
	var room_colors := {
		&"parlor": Color("#697d77"), &"study": Color("#867268"),
		&"entry_hall": Color("#917d68"), &"stair_hall": Color("#917d68"),
		&"rear_hall": Color("#917d68"), &"landing": Color("#917d68"),
		&"kitchen": Color("#8c9d98"), &"dining": Color("#947468"),
		&"powder_room": Color("#6e9393"), &"en_suite": Color("#6e9393"),
		&"primary_bedroom": Color("#8b7378"), &"bedroom": Color("#77728a"),
		&"bathroom": Color("#567987"),
		&"reading_room": Color("#6e7b64"),
	}
	for room_id: StringName in plan.rooms:
		var room: Dictionary = plan.rooms[room_id]
		var floor: int = room.floor
		if not _floor_views.has(floor):
			var view := Node3D.new()
			view.name = "Floor%d" % floor
			add_child(view)
			_floor_views[floor] = view
		var bounds: Rect2i = room.bounds
		if _has_portable_support(bounds, floor):
			_portable_rooms.append(room_id)
		var center := _rect_center(bounds, floor)
		_box(center + Vector3.DOWN * 0.31,
				Vector3(bounds.size.x + 0.35, 0.42, bounds.size.y + 0.35), rim, NO_ROOM, false, floor)
		_box(center + Vector3.DOWN * 0.1,
				Vector3(bounds.size.x, 0.20, bounds.size.y), room_colors.get(room_id, rim),
				room_id, true, floor)
	for edge: Array in plan.walls:
		var outward: Vector3i = edge[1] - edge[0]
		var center := _cell_center(edge[0]).lerp(_cell_center(edge[1]), 0.5)
		var size := Vector3(1, WALL_CUT_HEIGHT, 0.10) if outward.x == 0 \
				else Vector3(0.10, WALL_CUT_HEIGHT, 1)
		var exterior := House.room_at(edge[1]) == NO_ROOM
		var bottom_offset := 0.0 if exterior else WALL_CUT_HEIGHT / 2
		var wall := _box(center + Vector3.UP * bottom_offset, size, rim,
				NO_ROOM, false, edge[0].y)
		if exterior:
			_exterior_walls[wall] = Vector3(outward)
	_update_wall_cutaway()
	for edge: Array in plan.exits:
		_draw_threshold(edge[0], edge[1], "EXIT")
	_draw_threshold(plan.back_door[0], plan.back_door[1], "BACK DOOR")
	for door: Array in House.DOORS:
		_draw_interior_casing(door[0], door[1])
	_stairs = plan.stairs
	for flight: Array in _stairs:
		_draw_stairs(flight, plan.rooms)
	_furnish(plan.obstacles, plan.rooms)
	if not plan.example_route.is_empty():
		_draw_route(plan.example_route)
	for level: int in _floor_views:
		_overview_meshes[level] = _floor_views[level].find_children("*", "MeshInstance3D", true, false)
	show_floor(_displayed_floor)


func _has_portable_support(bounds: Rect2i, floor: int) -> bool:
	# This is an architectural hint only. The drop ray checks the actual
	# surface and clearance; the hint never uses participants or their state.
	for x in range(bounds.position.x, bounds.end.x):
		for z in range(bounds.position.y, bounds.end.y):
			var cell := Vector3i(x, floor, z)
			if House.supports_portable(cell, false) or House.supports_portable(cell, true):
				return true
	return false


func rotate_view(quarter_turn: int) -> void:
	# A queued screen-space click belongs to the view it was made in. Keep the
	# selected room, fixture targeting mode and already-proposed placements.
	_pending_click = false
	if _release_point != null:
		cancel_requested.emit()
	var pivot := CAMERA_PIVOT + Vector3.UP * (_displayed_floor * FLOOR_HEIGHT)
	var turn := Basis(Vector3.UP, quarter_turn * PI / 2.0)
	var view := _camera.transform
	_camera.transform = Transform3D((turn * view.basis).orthonormalized(),
			pivot + turn * (view.origin - pivot))
	_update_wall_cutaway()
	_update_overview()


func _update_wall_cutaway() -> void:
	# Orthographic visibility depends on viewing direction, not the pan offset.
	# Keep the exterior backdrop opposite the camera and cut the near side.
	for wall: StaticBody3D in _exterior_walls:
		var tall := _exterior_walls[wall].dot(_camera.basis.z) < 0.0
		var height := WALL_BACKDROP_HEIGHT if tall else WALL_CUT_HEIGHT
		var collider: CollisionShape3D = wall.get_node("Shape")
		var visual: MeshInstance3D = wall.get_child(1)
		var size := Vector3(visual.mesh.size.x, height, visual.mesh.size.z)
		collider.shape.size = size
		collider.position.y = height / 2
		visual.mesh.size = size
		visual.position.y = height / 2
		visual.mesh.material.albedo_color = WALL_BACKDROP_COLOR if tall else WALL_CUT_COLOR


func show_floor(floor: int) -> void:
	if floor != _displayed_floor:
		_pending_click = false
		if _release_point != null:
			cancel_requested.emit()
		# Transient visual cues are not banked for a later camera visit.
		_sound_time_left.clear()
		_flash_time_left = 0.0
	_camera.position.y += (floor - _displayed_floor) * FLOOR_HEIGHT
	_displayed_floor = floor
	_update_overview()
	for level: int in _floor_views:
		_floor_views[level].visible = level == floor
	for marker: Node3D in _contestant_markers.values():
		_show_marker(marker)
	_show_effects_on_floor()
	if _portable_preview != null:
		_portable_preview.visible = _portable_preview_floor == floor


func reset_overview() -> void:
	_at_overview = true
	_update_overview()


func set_dock_width(width: float) -> void:
	if width == _dock_width:
		return
	_dock_width = width
	_update_overview()


func displayed_floor() -> int:
	return _displayed_floor


func _update_overview() -> void:
	var meshes: Array = _overview_meshes.get(_displayed_floor, [])
	if meshes.is_empty():
		return
	var viewport := get_viewport().get_visible_rect().size
	var fit := _house_view().grow_individual(-16.0, -8.0, -16.0, -8.0)
	if fit.size.x <= 0.0 or fit.size.y <= 0.0:
		return

	# Fit the authored cutaway in camera-plane units. Live markers, effects and
	# drag previews never get a vote in framing or change the view as they move.
	var axes := _camera.global_basis
	var low := Vector2(INF, INF)
	var high := -low
	for visual: MeshInstance3D in meshes:
		var box := visual.get_aabb()
		for corner in 8:
			var point := visual.global_transform * box.get_endpoint(corner)
			var projected := Vector2(axes.x.dot(point), -axes.y.dot(point))
			low = low.min(projected)
			high = high.max(projected)
	var bounds := Rect2(low, high - low)
	_overview_size = maxf(bounds.size.x / fit.size.x, bounds.size.y / fit.size.y) * viewport.y
	if _at_overview:
		_camera.size = _overview_size
		var current := Vector2(axes.x.dot(_camera.global_position), -axes.y.dot(_camera.global_position))
		var shift := bounds.get_center() - current \
				- (fit.get_center() - viewport / 2.0) * _overview_size / viewport.y
		_camera.global_position += axes.x * shift.x - axes.y * shift.y


func _house_view() -> Rect2:
	return get_viewport().get_visible_rect().grow_individual(
			0.0, -CONTROL_STRIP, -_dock_width, -NAVIGATION_AND_ACTION_STRIP)


func show_preparation_site(target: StringName, room: StringName, cell: Vector3i) -> void:
	var details := {
		&"floorboards": [Vector3(0.72, 0.012, 0.45), Color("#8e7664"), -0.002],
		&"phone": [Vector3(0.42, 0.25, 0.34), Color("#9a4846"), 0.57],
		&"thermostat": [Vector3(0.16, 0.32, 0.26), Color("#8ba9b7"), 1.32],
		&"bulb": [Vector3(0.28, 0.25, 0.28), Color("#ded0a0"), BULB_HEIGHT],
	}
	var fixture: Array = details[target]
	if target == &"floorboards" and cell == House.STAIR_CREAK_CELL:
		return # The tread itself is tagged when the flight is built.
	var anchor: Vector3 = _cell_center(cell) + Vector3.UP * fixture[2]
	if target == &"phone":
		anchor += House.PHONE_OFFSET
	if target == &"thermostat":
		var wall_side: float = House.THERMOSTAT_WALLS[cell]
		# Cut the camera-facing wall below the control so the cutaway exposes
		# the same physical target that the ray can pick.
		var strip_height := 1.20 if wall_side > 0.0 else 1.52
		_box(_cell_center(cell) + Vector3(wall_side * 0.48, strip_height / 2, 0),
				Vector3(0.10, strip_height, 0.36),
				Color("#795f51"), room, false, cell.y)
		anchor.x += wall_side * 0.36
	if target == &"bulb" and House.LAMP_BULBS.has(cell):
		anchor = _bulb_position(cell)
		fixture = [Vector3(0.33, 0.22, 0.31), Color("#d6ccc0")]
	var body := _box(anchor, fixture[0], fixture[1], room, false, cell.y)
	_tag_target(body, room, &"room" if target == &"floorboards" else target)
	_tag_preparation(body, target, cell)
	if target == &"floorboards":
		body.set_meta(&"placement_floor", true)
	else:
		_available_fixtures.get_or_add(target, []).append(room)


func _tag_preparation(body: StaticBody3D, effect: StringName, cell: Vector3i) -> void:
	body.set_meta(&"preparation_effect", effect)
	body.set_meta(&"preparation_cell", cell)


func _bulb_position(cell: Vector3i) -> Vector3:
	return _cell_center(cell) + Vector3(House.LAMP_BULBS.get(cell, Vector3.UP * BULB_HEIGHT))


func show_available_fixtures(available: Dictionary) -> void:
	_available_fixtures = available


func show_staged_doll(placement: Dictionary, unit := 0) -> void:
	if _staged_dolls.has(unit):
		var old := _staged_dolls[unit]
		var old_room: StringName = old.get_meta(&"room_id")
		for piece: MeshInstance3D in old.get_children():
			_room_materials[old_room].erase(piece.mesh.material)
		old.get_parent().remove_child(old)
		old.queue_free()
		_staged_dolls.erase(unit)
	if placement.is_empty():
		return
	var doll := Node3D.new()
	var floor_view: Node3D = _floor_views[placement.cell.y]
	doll.name = "StagedDoll%d" % unit if floor_view.has_node("StagedDoll") else "StagedDoll"
	floor_view.add_child(doll)
	doll.position = placement.position
	var room := House.room_at(placement.cell)
	doll.set_meta(&"room_id", room)
	_staged_dolls[unit] = doll
	for part: Array in DOLL_PARTS:
		var visual := _mesh_box(doll, Vector3.UP * part[0], part[1], part[2])
		var material: StandardMaterial3D = visual.mesh.material
		_room_materials[room][material] = part[2]
		material.albedo_color = _room_lit_color(room, part[2])


func target_fixture(target: StringName, installed_sites: Array = [], valid_sites: Array = []) -> void:
	_pending_click = false
	_fixture_target = target
	_targeted_installed_sites = installed_sites
	_targeted_valid_sites = valid_sites
	_fixture_rooms.clear()
	for cell: Vector3i in valid_sites:
		_fixture_rooms.append(House.room_at(cell))
		if cell == House.STAIR_CREAK_CELL:
			_fixture_rooms.append(&"landing")
	_update_room_highlights()


func begin_placement_drag(point: Vector2, portable_drop_allowed := Callable()) -> void:
	_portable_drop_allowed = portable_drop_allowed
	_drag_point = point
	_release_point = null
	_pending_click = false
	_dragging_portable = true
	_update_room_highlights()


func cancel_portable_drag() -> void:
	_dragging_portable = false
	_release_point = null
	_update_room_highlights()


func is_placement_dragging() -> bool:
	return _dragging_portable


func _update_room_highlights() -> void:
	for room: StringName in _floors:
		var material: Material
		if (_fixture_target != &"" and room not in _fixture_rooms) \
				or (_dragging_portable and _fixture_target == &"" and room not in _portable_rooms):
			material = _invalid_room_material
		elif room == _selected:
			_selection_material.albedo_color = _room_lit_color(room, SELECTION_COLOR)
			material = _selection_material
		_floors[room].material_override = material


func show_portable_preview(placement: Dictionary, valid := true) -> void:
	if placement.is_empty():
		_portable_preview_floor = -1
		if _portable_preview != null:
			_portable_preview.hide()
		return
	if _portable_preview == null:
		_portable_preview = _doll_preview_marker()
		add_child(_portable_preview)
	var color := Color(0.40, 0.95, 0.76, 0.78) if valid else Color(1.0, 0.30, 0.32, 0.78)
	for piece: MeshInstance3D in _portable_preview.get_children():
		piece.mesh.material.albedo_color = color
	_portable_preview.position = placement.position
	_portable_preview_floor = placement.cell.y
	_portable_preview.visible = _portable_preview_floor == _displayed_floor


func show_draft_dolls(placements: Array[Dictionary] = []) -> void:
	for marker: Node3D in _draft_doll_markers:
		marker.get_parent().remove_child(marker)
		marker.queue_free()
	_draft_doll_markers.clear()
	for placement: Dictionary in placements:
		var marker := _doll_preview_marker()
		_floor_views[placement.cell.y].add_child(marker)
		marker.position = placement.position
		_draft_doll_markers.append(marker)


func _doll_preview_marker() -> Node3D:
	var marker := Node3D.new()
	for part: Array in DOLL_PARTS:
		var piece := _mesh_box(marker, Vector3.UP * part[0], part[1], part[2], true)
		piece.mesh.material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		piece.mesh.material.albedo_color = Color(0.40, 0.95, 0.76, 0.78)
	return marker


func portable_placements_overlap(first: Dictionary, second: Dictionary) -> bool:
	if first.cell.y != second.cell.y:
		return false
	var offset: Vector3 = (first.position - second.position).abs()
	return offset.x < DOLL_CLEARANCE.x and offset.y < DOLL_CLEARANCE.y and offset.z < DOLL_CLEARANCE.z


func _portable_candidate(point: Vector2) -> Dictionary:
	var hit := _pick(point, false)
	if hit.is_empty():
		return {}
	var body: StaticBody3D = hit.collider
	var on_furniture := body.has_meta(&"portable_surface")
	var position: Vector3 = hit.position
	if on_furniture:
		# Keep the footprint on the actual top rather than on its larger
		# navigation footprint. Adjacent objects still block the drop.
		var half_size: Vector3 = (body.get_node("Shape").shape.size - DOLL_CLEARANCE) / 2
		position.x = clampf(position.x, body.position.x - half_size.x, body.position.x + half_size.x)
		position.z = clampf(position.z, body.position.z - half_size.z, body.position.z + half_size.z)
	var cell := Vector3i(floori(position.x), _displayed_floor, floori(position.z + 0.5))
	var valid: bool = hit.normal.y > 0.9 and (on_furniture or body.has_meta(&"placement_floor")) \
			and House.supports_portable(cell, on_furniture)
	if valid:
		if not on_furniture:
			position = _cell_center(cell)
			position.y = hit.position.y
		# The snapped doll must clear nearby solid geometry, including camera-
		# visible participants. The resting face itself is not an obstruction.
		var query := PhysicsShapeQueryParameters3D.new()
		query.shape = _portable_shape
		query.collision_mask = (1 << _displayed_floor) | PARTICIPANT_OCCUPANCY_LAYER
		query.exclude = [body.get_rid()]
		query.transform = Transform3D(Basis.IDENTITY, position + Vector3.UP * (DOLL_CLEARANCE.y / 2 + 0.005))
		valid = get_world_3d().direct_space_state.intersect_shape(query, 1).is_empty()
	return {"cell": cell, "position": position, "on_furniture": on_furniture, "valid": valid}


func clear_room_selection() -> void:
	_select_room(NO_ROOM)


func show_contestants(observed: Array[Dictionary], previous: Array[Dictionary],
		participant_names: Dictionary[StringName, String]) -> void:
	var missing := _contestant_markers.keys()
	var old_entries: Dictionary[StringName, Dictionary] = {}
	for entry: Dictionary in previous:
		old_entries[entry.contestant_id] = entry
	var previous_offsets := _shared_cell_offsets(previous)
	var offsets := _shared_cell_offsets(observed)
	var room_steps := {}
	_participant_motion.clear()
	for entry: Dictionary in observed:
		var id: StringName = entry.contestant_id
		var cell: Vector3i = entry.location.cell
		var marker := _contestant_markers.get(id) as Node3D
		if marker == null:
			marker = _add_contestant_marker(id, participant_names.get(id, String(id)))
			_contestant_markers[id] = marker
		missing.erase(id)
		var old: Dictionary = old_entries.get(id, entry)
		var from_cell: Vector3i = old.location.cell
		var consecutive: bool = old.tick == entry.tick - 1
		var travelling: bool = consecutive and entry.activity == &"moving" \
				and House.can_step(from_cell, cell)
		var continuous := consecutive and (travelling or from_cell == cell)
		# A seat transfer uses discrete support; blend its upper-body pose at
		# the new anchor. Never draw a travel path through the chair footprint.
		var seat_changed: bool = old.get("seat") != entry.get("seat")
		var from_yaw := _observed_yaw(old)
		var to_yaw := _observed_yaw(entry)
		_participant_motion[marker] = {
			"from_cell": from_cell if travelling else cell,
			"travelling": travelling,
			"stairs": travelling and from_cell.y != cell.y,
			"doorway": travelling and old.location.room_id != entry.location.room_id,
			"from_room": old.location.room_id,
			"from_shift": previous_offsets.get(id, 0.0) if continuous else offsets[id],
			"shift": offsets[id],
			"from_yaw": from_yaw if (continuous or (consecutive and seat_changed)) \
					and not entry.has("seat") else to_yaw,
			"yaw": to_yaw,
			"step_side": 1.0 if entry.tick % 2 == 0 else -1.0,
			"pickable": true,
			"passing_lane": Vector3.ZERO,
		}
		if travelling and from_cell.y == cell.y and old.location.room_id == entry.location.room_id:
			room_steps.get_or_add([from_cell, cell], []).append(marker)
		# The marker and the placement obstruction stay on the latest observed
		# cell; only the figure and its pointer target move between samples.
		marker.set_meta(&"cell", cell)
		marker.position = _cell_center(cell)
		var body: StaticBody3D = marker.get_node("PickBody")
		body.set_meta(&"room_id", entry.location.room_id)
		var figure: ParticipantFigure = body.get_node("Figure")
		var old_pose := old if continuous or (consecutive and seat_changed) else entry
		figure.set_actions(old_pose, entry, _seat_height(old_pose), _seat_height(entry))

	for edge: Array in room_steps:
		if room_steps.has([edge[1], edge[0]]):
			# Opposite directions take opposite sides of the same walkable
			# strip. No lane is added at a doorway, stair, or unobserved step.
			var lane := Vector3.UP.cross(Vector3(edge[1] - edge[0])) * PASSING_LANE_OFFSET
			for marker: Node3D in room_steps[edge]:
				_participant_motion[marker].passing_lane = lane

	for id: StringName in missing:
		var marker: Node3D = _contestant_markers[id]
		$Contestants.remove_child(marker)
		marker.queue_free()
		_contestant_markers.erase(id)


func _shared_cell_offsets(observed: Array[Dictionary]) -> Dictionary[StringName, float]:
	var counts: Dictionary[Vector3i, int] = {}
	var ranks: Dictionary[Vector3i, int] = {}
	var offsets: Dictionary[StringName, float] = {}
	var cells: Dictionary[StringName, Vector3i] = {}
	for entry: Dictionary in observed:
		var cell: Vector3i = entry.location.cell
		counts[cell] = counts.get(cell, 0) + 1
		cells[entry.contestant_id] = cell
	var ids := cells.keys()
	ids.sort()
	for id: StringName in ids:
		var cell := cells[id]
		var rank: int = ranks.get(cell, 0)
		ranks[cell] = rank + 1
		offsets[id] = (rank - (counts[cell] - 1) / 2.0) * SHARED_CELL_SPACING
	return offsets


func _observed_yaw(entry: Dictionary) -> float:
	var facing: Vector2i = entry.get("facing", Vector2i.DOWN)
	return atan2(facing.x, facing.y)


func _seat_height(entry: Dictionary) -> float:
	return House.OBSTACLES[entry.seat].seat_height / ADULT_SCALE.y if entry.has("seat") else 0.0


func update_participant_motion(progress: float) -> void:
	var blend := smoothstep(0.0, 0.45, progress)
	for marker: Node3D in _participant_motion:
		var motion := _participant_motion[marker]
		var from_cell: Vector3i = motion.from_cell
		var cell: Vector3i = marker.get_meta(&"cell")
		var position := _cell_center(from_cell).lerp(marker.position, progress)
		var shift := lerpf(motion.from_shift, motion.shift, blend)
		var body_spread := 1.0
		var stride := 0.0
		var stair_grade := 0.0
		if motion.travelling:
			if motion.doorway or motion.stairs:
				# Stay on the centerline past jambs and stair rails.
				shift = motion.from_shift * (1.0 - smoothstep(0.0, 0.25, progress)) \
						+ motion.shift * smoothstep(0.75, 1.0, progress)
			else:
				# Keep shared walkers separately pickable. Narrow the body
				# spread mid-edge for clearance while retaining the label stagger.
				shift = lerpf(motion.from_shift, motion.shift, progress)
				body_spread = lerpf(1.0, 0.5, sin(PI * progress))
			stride = sin(PI * progress) * 0.17 * float(motion.step_side)
		if motion.stairs:
			var ascending := from_cell.y < cell.y
			var lower := from_cell if ascending else cell
			var upper := cell if ascending else from_cell
			var height_progress := progress if ascending else 1.0 - progress
			position = _stair_position(lower, upper, height_progress)
			motion.in_upper_cutaway = height_progress >= UPPER_STAIR_START
			# Shorter, quicker steps along the rendered incline. Taper the
			# grade at each landing; tread-by-tread foot locking is provisional.
			var incline := smoothstep(STAIR_START - 0.04, STAIR_START + 0.04, height_progress) \
					* (1.0 - smoothstep(STAIR_END - 0.04, STAIR_END + 0.04, height_progress))
			stair_grade = incline * FLOOR_HEIGHT / (House.STAIR_SPAN * (STAIR_END - STAIR_START)) \
					* ADULT_SCALE.z / ADULT_SCALE.y
			if not ascending:
				stair_grade = -stair_grade
			stride = sin(3.0 * PI * progress) * 0.10 * float(motion.step_side)
		motion.pickable = not motion.stairs and (not motion.doorway or progress >= 0.5)
		var body: StaticBody3D = marker.get_node("PickBody")
		var lane: Vector3 = motion.passing_lane
		var lane_weight := sin(PI * progress)
		body.position = position - marker.position + _camera.transform.basis.x * (shift * body_spread) \
				+ lane * lane_weight
		body.rotation.y = lerp_angle(motion.from_yaw, motion.yaw, blend)
		var figure: ParticipantFigure = body.get_node("Figure")
		var visual_room: StringName = motion.from_room if motion.doorway and progress < 0.5 \
				else body.get_meta(&"room_id")
		figure.set_dimmed(visual_room in _dimmed_rooms)
		figure.animate(blend, stride, stair_grade)
		var collider: CollisionShape3D = body.get_node("Shape")
		collider.shape.size = figure.pick_size * ADULT_SCALE
		collider.position = figure.pick_center * ADULT_SCALE
		var label: Label3D = marker.get_node("Identity")
		var label_row := maxf(0.0, shift / (SHARED_CELL_SPACING * 0.5))
		if lane.dot(_camera.transform.basis.y) > 0.0:
			label_row += lane_weight
		label.position = body.position + Vector3.UP * (2.16 + IDENTITY_ROW_HEIGHT * label_row)
		_show_marker(marker)


func _show_marker(marker: Node3D) -> void:
	var motion := _participant_motion[marker]
	var cell: Vector3i = marker.get_meta(&"cell")
	var on_floor := cell.y == _displayed_floor
	marker.visible = on_floor
	if motion.stairs:
		marker.visible = _displayed_floor == House.GROUND or motion.in_upper_cutaway
	# Dossiers follow the picture when it represents the current room. The
	# placement obstruction stays on the latest observed cell independently.
	var selectable: bool = on_floor and motion.pickable
	marker.get_node("PickBody").collision_layer = PARTICIPANT_PICK_LAYER if selectable else 0
	marker.get_node("Occupancy").collision_layer = PARTICIPANT_OCCUPANCY_LAYER if on_floor else 0


func update_sound_cues(delta: float, events: Array[Dictionary]) -> void:
	for kind: StringName in _sound_labels:
		_sound_time_left[kind] = maxf(0.0, _sound_time_left.get(kind, 0.0) - delta)
	# The latest captured event of each kind restarts its cue at the observed
	# cell, even if several ticks elapsed before this rendered frame.
	for event: Dictionary in events:
		var label: Label3D = _sound_labels.get(event.kind)
		if label != null:
			_sound_time_left.erase(event.kind)
		var cell: Variant = event.get("location", {}).get("cell")
		if label != null and cell is Vector3i and cell.y == _displayed_floor:
			var source := _cell_center(cell) + Vector3.UP * 1.55
			if event.kind == &"telephone_ring" and cell == House.PHONE_CELL:
				source += House.PHONE_OFFSET
			elif event.kind == &"bulb_pop":
				source = _bulb_position(cell) + Vector3.UP * 0.35
			label.position = source
			_sound_time_left[event.kind] = SOUND_DISPLAY_SECONDS
		elif event.kind == &"sharp_pop":
			_sound_time_left.erase(&"bulb_pop")
		# The selected microphone plays a mono feed. No camera-relative
		# panning, including for an unattributed adjacent or house-wide sound.
		var kind: StringName = &"bulb_pop" if event.kind == &"sharp_pop" else event.kind
		var player: AudioStreamPlayer = _effect_players.get(kind)
		if player != null and not _effect_audio_muted:
			player.play()
	_show_effects_on_floor()


func clear_sound_cues() -> void:
	_sound_time_left.clear()
	_show_effects_on_floor()
	stop_effect_audio()


func stop_effect_audio() -> void:
	for player: AudioStreamPlayer in _effect_players.values():
		player.stop()


func set_effect_audio_muted(muted: bool) -> void:
	_effect_audio_muted = muted
	if muted:
		stop_effect_audio()


func set_flashes_reduced(reduced: bool) -> void:
	_flashes_reduced = reduced
	_flash_time_left = 0.0
	_show_effects_on_floor()


func show_daylight(daylight: float) -> void:
	# Adapt the existing house light; keep ambient light and effect overlays legible.
	$KeyLight.light_energy = lerpf(0.48, 1.1, daylight)
	$KeyLight.light_color = Color(0.68, 0.76, 1.0).lerp(Color(1.0, 0.87, 0.72), daylight)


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
	if not _flashes_reduced:
		for event: Dictionary in events:
			var cell: Vector3i = event.location.cell
			if cell.y == _displayed_floor:
				$BulbFlash.position = _bulb_position(cell)
				_flash_time_left = FLASH_SECONDS
	_show_effects_on_floor()


func _show_effects_on_floor() -> void:
	for kind: StringName in _sound_labels:
		_sound_labels[kind].visible = _sound_time_left.get(kind, 0.0) > 0.0
	$BulbFlash.visible = _flash_time_left > 0.0


func show_apparitions(observed: Array[Dictionary]) -> void:
	for shape: MeshInstance3D in _apparitions:
		shape.hide()
		shape.queue_free()
	_apparitions.clear()
	for entry: Dictionary in observed:
		var cell: Vector3i = entry.location.cell
		# An observed figure in the scene, with ordinary depth testing and no
		# label, pick target, overlay, light emission or location marker.
		var shape := MeshInstance3D.new()
		var silhouette := CapsuleMesh.new()
		silhouette.radius = 0.19
		silhouette.height = 1.24
		var material := StandardMaterial3D.new()
		material.albedo_color = Color("#4d555e")
		silhouette.material = material
		shape.mesh = silhouette
		shape.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shape.position = _cell_center(cell) + Vector3.UP * 0.62
		_floor_views[cell.y].add_child(shape)
		_apparitions.append(shape)


func _room_lit_color(room: StringName, color: Color) -> Color:
	return color.darkened(1.0 - DIMMED_FLOOR_FACTOR) if room in _dimmed_rooms else color


func _add_contestant_marker(id: StringName, participant_name: String) -> Node3D:
	var marker := Node3D.new()
	$Contestants.add_child(marker)
	var body := _box_body(marker, "PickBody", Vector3.ZERO, Vector3.ONE)
	body.set_meta(&"contestant_id", id)
	body.set_meta(&"target", &"contestant")
	var figure := ParticipantFigure.new(id)
	figure.name = "Figure"
	figure.scale = ADULT_SCALE
	body.add_child(figure)
	# Preserve the original placement obstruction at the real cell, independent
	# of the rendered pose and same-cell separation.
	_box_body(marker, "Occupancy", Vector3.UP * 0.25, Vector3(0.26, 0.5, 0.26))
	var label := Label3D.new()
	label.name = "Identity"
	label.text = participant_name
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.font_size = 48
	label.pixel_size = 0.0055
	label.modulate = Color("#dce8ee")
	marker.add_child(label)
	return marker


func _input(event: InputEvent) -> void:
	if _dragging_portable:
		if event.is_action_pressed("ui_cancel"):
			cancel_requested.emit()
			get_viewport().set_input_as_handled()
			return
		elif event is InputEventMouseMotion:
			_drag_point = event.position
			if event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
				_pan(event.relative)
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
			_release_point = event.position
		elif event is InputEventMouseButton and event.pressed \
				and event.button_index in [MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN]:
			_zoom(event.button_index, event.position)
			get_viewport().set_input_as_handled()
			return
	if not event is InputEventKey:
		return
	if event.pressed and not event.echo and event.keycode in [KEY_1, KEY_2]:
		placement_floor_requested.emit(int(event.keycode == KEY_2))
		get_viewport().set_input_as_handled()
		return
	if event.physical_keycode == KEY_ALT:
		_highlight_held = event.pressed
	elif event.keycode == KEY_H and event.pressed and not (
			event.alt_pressed or event.ctrl_pressed or event.meta_pressed or event.shift_pressed):
		if not event.echo:
			_highlight_toggled = not _highlight_toggled
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_DISABLED:
		_highlight_held = false
	if what == NOTIFICATION_DISABLED:
		_pending_click = false
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _dragging_portable:
		cancel_requested.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		cancel_requested.emit()
		return
	if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_RIGHT:
		if not _dragging_portable:
			_pan(event.relative)
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_LEFT:
				if _dragging_portable or not context_selection_enabled:
					return
				_click_position = event.position
				_pending_click = true
			MOUSE_BUTTON_WHEEL_UP, MOUSE_BUTTON_WHEEL_DOWN:
				_zoom(event.button_index, event.position)
			_:
				return
		get_viewport().set_input_as_handled()


func _pan(relative: Vector2) -> void:
	_at_overview = false
	var units_per_pixel := _camera.size / get_viewport().get_visible_rect().size.y
	var axes := _camera.transform.basis
	_camera.position += (axes.y * relative.y - axes.x * relative.x) * units_per_pixel


func _zoom(button: MouseButton, point := Vector2.INF) -> void:
	var factor := ZOOM_STEP if button == MOUSE_BUTTON_WHEEL_UP else 1.0 / ZOOM_STEP
	var next_size := clampf(_camera.size / factor, minf(INSPECTION_SIZE, _overview_size), _overview_size)
	if is_equal_approx(next_size, _camera.size):
		return
	if point == Vector2.INF:
		point = _house_view().get_center()
	var anchor := _camera.project_ray_origin(point)
	_camera.size = next_size
	_camera.global_position += anchor - _camera.project_ray_origin(point)
	_at_overview = false


func _physics_process(_delta: float) -> void:
	var hovered := _pick(get_viewport().get_mouse_position()) \
			if get_viewport().gui_get_hovered_control() == null else {}
	var drop_hit := {}
	if _dragging_portable and _fixture_target != &"":
		drop_hit = _pick(_drag_point if _release_point == null else _release_point, false)
	for mesh: MeshInstance3D in _interactive:
		var body := mesh.get_parent() as StaticBody3D
		var fixture_rooms: Variant = _available_fixtures.get(body.get_meta(&"target", &"room"))
		var available: bool = fixture_rooms == null or body.get_meta(&"room_id") in fixture_rooms
		mesh.material_overlay = null
		if (available or _fixture_target != &"") and mesh.is_visible_in_tree() and body.collision_layer != 0:
			if _fixture_target != &"" and body.get_meta(&"preparation_effect", &"") == _fixture_target \
					and body.get_meta(&"preparation_cell") in _targeted_valid_sites:
				mesh.material_overlay = _installed_highlight_material \
						if body.get_meta(&"preparation_cell") in _targeted_installed_sites \
						else _fixture_highlight_material
				if drop_hit.get("collider") == body and mesh.material_overlay == _fixture_highlight_material:
					mesh.material_overlay = _valid_drop_material
			elif _fixture_target == &"" and (_highlight_held or _highlight_toggled or hovered.get("collider") == body):
				mesh.material_overlay = _highlight_material
	for marker: Node3D in _contestant_markers.values():
		var body: StaticBody3D = marker.get_node("PickBody")
		var highlighted: bool = body.collision_layer != 0 and (
				_highlight_held or _highlight_toggled or hovered.get("collider") == body)
		body.get_node("Figure").set_highlight(_highlight_material if highlighted else null)
	if _dragging_portable:
		var point: Vector2 = _drag_point if _release_point == null else _release_point
		if _fixture_target != &"":
			if _release_point != null:
				var cell: Variant = null
				if not drop_hit.is_empty() and drop_hit.collider.get_meta(&"preparation_effect", &"") == _fixture_target:
					cell = drop_hit.collider.get_meta(&"preparation_cell")
				cancel_portable_drag()
				fixture_targeted.emit(cell)
		else:
			var candidate := _portable_candidate(point)
			var valid: bool = candidate.get("valid", false) and (
					not _portable_drop_allowed.is_valid() or _portable_drop_allowed.call(candidate))
			if _release_point == null:
				show_portable_preview(candidate, valid)
			else:
				cancel_portable_drag()
				portable_dropped.emit(candidate if valid else {})
	if not _pending_click:
		return
	_pending_click = false
	var hit := _pick(_click_position)
	if hit.is_empty() or not hit.collider.has_meta(&"room_id"):
		selection_dismissed.emit()
		return
	var room_id: StringName = hit.collider.get_meta(&"room_id")
	if not hit.collider.has_meta(&"contestant_id"):
		_select_room(room_id)
	target_selected.emit(room_id, hit.collider.get_meta(&"target", &"room"), hit.position,
			hit.collider.get_meta(&"contestant_id", &""))


func _pick(point: Vector2, include_participants := true) -> Dictionary:
	if not _house_view().has_point(point):
		return {}
	var origin := _camera.project_ray_origin(point)
	var direction := _camera.project_ray_normal(point)
	var mask := (1 << _displayed_floor) | (PARTICIPANT_PICK_LAYER if include_participants else 0)
	var ray := PhysicsRayQueryParameters3D.create(
			origin, origin + direction * _camera.far, mask)
	return get_world_3d().direct_space_state.intersect_ray(ray)


func screen_anchor(point: Vector3) -> Vector2:
	return _camera.unproject_position(point)


func _select_room(room_id: StringName) -> void:
	if room_id == _selected:
		return
	_selected = room_id
	_update_room_highlights()


func _furnish(obstacles: Dictionary, rooms: Dictionary) -> void:
	var oak := Color("#795c46")
	var pine := Color("#bb9670")
	var velvet := Color("#68374a")
	var linen := Color("#d6ccc0")
	var porcelain := Color("#c5d0ca")
	var basin := Color("#78968f")

	var sofa := _rect_center(obstacles.sofa.bounds) + Vector3(0, 0, -0.06)
	_box(sofa + Vector3(0, 0.27, 0), Vector3(2.45, 0.54, 0.86), velvet, &"parlor")
	_box(sofa + Vector3(0, 0.65, -0.32), Vector3(2.45, 0.68, 0.22), velvet, &"parlor")
	for side: float in [-1.0, 1.0]:
		_box(sofa + Vector3(side * 1.12, 0.36, 0.06), Vector3(0.21, 0.72, 0.69), velvet, &"parlor")
	var table := _rect_center(obstacles.table.bounds) + Vector3(0, 0, 0.20)
	var rug_color := Color("#75746e")
	var rug := _mesh_box(_floor_views[House.GROUND], Vector3(-3.05, 0.008, -0.95),
			Vector3(2.95, 0.012, 2.75), rug_color)
	_room_materials[&"parlor"][rug.mesh.material] = rug_color
	_box(table + Vector3(0, 0.18, 0), Vector3(0.74, 0.36, 0.31), oak, &"parlor")
	_box(table + Vector3(0, 0.39, 0), Vector3(1.28, 0.11, 0.58), pine, &"parlor") \
			.set_meta(&"portable_surface", &"table")
	_draw_armchair(&"parlor_chair", velvet)
	_place_furniture(obstacles.foyer_bench, rooms, [
		[Vector3(0, 0.27, 0.19), Vector3(1.62, 0.09, 0.53), pine],
		[Vector3(-0.68, 0.13, 0.19), Vector3(0.10, 0.27, 0.45), oak],
		[Vector3(0.68, 0.13, 0.19), Vector3(0.10, 0.27, 0.45), oak],
	])

	# A compact, west-facing case at the end of the reserved Study furniture row.
	var shelf := _cell_center(House.BOOKSHELF_CELL)
	_box(shelf + Vector3(0.19, 0.55, 0), Vector3(0.18, 1.10, 0.86), oak, &"study")
	_box(shelf + Vector3(0.02, 0.55, 0), Vector3(0.51, 0.10, 0.86), pine, &"study")
	_box(shelf + Vector3(0.02, 1.12, 0), Vector3(0.51, 0.12, 0.86), pine, &"study")
	for i in range(6):
		var cloth := velvet if i % 2 == 0 else Color("#b58952")
		_box(shelf + Vector3(0, 0.76, -0.32 + 0.128 * i),
				Vector3(0.31, 0.32, 0.10), cloth, &"study")
	var desk := _rect_center(obstacles.desk.bounds)
	_box(desk + Vector3(0.60, 0.42, 0), Vector3(0.31, 0.84, 0.70), oak, &"study")
	_box(desk + Vector3(-0.64, 0.42, 0), Vector3(0.11, 0.84, 0.70), oak, &"study")
	_box(desk + Vector3(0, 0.88, 0), Vector3(1.55, 0.10, 0.83), pine, &"study") \
			.set_meta(&"portable_surface", &"desk")
	_box(desk + Vector3(0, 0.28, 0.23), Vector3(0.50, 0.11, 0.46), pine, &"study")
	_box(desk + Vector3(0, 0.14, 0.24), Vector3(0.14, 0.27, 0.15), oak, &"study")
	_box(desk + Vector3(0, 0.57, 0.41), Vector3(0.48, 0.49, 0.09), oak, &"study")

	_place_furniture(obstacles.kitchen_counter, rooms, [
		[Vector3(0, 0.44, -0.09), Vector3(2.94, 0.88, 0.72), Color("#b0a386")],
		[Vector3(0, 0.94, -0.07), Vector3(2.94, 0.16, 0.76), linen, &"kitchen_counter"],
		[Vector3(0, 0.51, 0.275), Vector3(0.76, 0.64, 0.04), Color("#41464b")],
		[Vector3(0, 0.51, 0.30), Vector3(0.56, 0.34, 0.025), Color("#252c3a")],
		[Vector3(0, 0.78, 0.31), Vector3(0.60, 0.05, 0.06), porcelain],
		[Vector3(0, 1.027, -0.03), Vector3(0.78, 0.012, 0.57), Color("#41464b")],
		[Vector3(-0.20, 1.04, -0.03), Vector3(0.24, 0.021, 0.24), Color("#646366")],
		[Vector3(0.20, 1.04, -0.03), Vector3(0.24, 0.021, 0.24), Color("#646366")],
		[Vector3(1.01, 1.026, -0.03), Vector3(0.72, 0.012, 0.51), basin],
		[Vector3(1.01, 1.12, -0.32), Vector3(0.09, 0.20, 0.10), Color("#677782")],
	])
	for cabinet: float in [-1.12, -0.66, 0.66, 1.12]:
		_place_furniture(obstacles.kitchen_counter, rooms, [
			[Vector3(cabinet, 0.43, 0.28), Vector3(0.42, 0.72, 0.05), pine],
			[Vector3(cabinet, 0.69, 0.32), Vector3(0.14, 0.035, 0.04), oak],
		])
	_place_furniture(obstacles.refrigerator, rooms, [
		[Vector3(-0.05, 1.02, 0), Vector3(0.79, 2.04, 0.90), Color("#9ba6a8")],
		[Vector3(0.35, 0.70, 0), Vector3(0.09, 1.32, 0.88), porcelain],
		[Vector3(0.35, 1.71, 0), Vector3(0.09, 0.65, 0.88), porcelain],
		[Vector3(0.43, 1.21, 0.28), Vector3(0.10, 0.23, 0.05), Color("#555b5f")],
		[Vector3(0.43, 1.55, 0.28), Vector3(0.10, 0.17, 0.05), Color("#555b5f")],
	])
	_place_furniture(obstacles.dining_table, rooms, [
		[Vector3(0, 0.83, 0), Vector3(1.02, 0.12, 1.86), pine, &"dining_table"],
		[Vector3(0, 0.39, 0), Vector3(0.32, 0.79, 0.90), oak],
	])
	for side: float in [-1.0, 1.0]:
		for end: float in [-1.0, 1.0]:
			_place_furniture(obstacles.dining_table, rooms, [
				[Vector3(side * 0.68, 0.27, end * 0.49), Vector3(0.54, 0.54, 0.50), oak],
				[Vector3(side * 0.90, 0.56, end * 0.49), Vector3(0.09, 0.69, 0.50), pine],
			])
	_place_furniture(obstacles.sideboard, rooms, [
		[Vector3(-0.15, 0.46, 0), Vector3(0.58, 0.92, 1.83), oak],
		[Vector3(-0.15, 0.95, 0), Vector3(0.61, 0.08, 1.90), pine, &"sideboard"],
		[Vector3(0.15, 0.67, -0.44), Vector3(0.05, 0.23, 0.80), pine],
		[Vector3(0.15, 0.67, 0.44), Vector3(0.05, 0.23, 0.80), pine],
	])
	_place_furniture(obstacles.primary_bed, rooms, [
		[Vector3(0, 0.16, -0.20), Vector3(1.80, 0.32, 2.42), oak],
		[Vector3(0, 0.45, -0.20), Vector3(1.76, 0.28, 2.36), linen],
		[Vector3(0, 0.61, 0.06), Vector3(1.77, 0.06, 1.78), Color("#4c6869")],
		[Vector3(0, 0.65, -1.02), Vector3(1.58, 0.10, 0.40), Color("#e9dfd0")],
		[Vector3(0, 0.49, -1.40), Vector3(1.83, 0.98, 0.13), pine],
	])
	_place_furniture(obstacles.bed, rooms, [
		[Vector3(0, 0.16, -0.20), Vector3(1.24, 0.32, 2.36), oak],
		[Vector3(0, 0.44, -0.20), Vector3(1.20, 0.24, 2.30), linen],
		[Vector3(0, 0.59, 0.06), Vector3(1.22, 0.06, 1.74), velvet],
		[Vector3(0, 0.62, -1.02), Vector3(0.86, 0.10, 0.40), Color("#e9dfd0")],
		[Vector3(0, 0.49, -1.40), Vector3(1.29, 0.98, 0.13), pine],
	])
	var nightstand := [
		[Vector3(0, 0.29, 0), Vector3(0.60, 0.58, 0.55), oak],
		[Vector3(0, 0.62, 0), Vector3(0.64, 0.08, 0.59), pine],
		[Vector3(0, 0.84, -0.04), Vector3(0.09, 0.34, 0.09), oak],
	]
	_place_furniture(obstacles.master_nightstand, rooms, nightstand)
	_place_furniture(obstacles.bedroom_nightstand, rooms, nightstand)
	var wardrobe := [
		[Vector3(0, 0.56, -0.12), Vector3(0.72, 1.12, 0.62), oak],
		[Vector3(-0.17, 0.58, 0.21), Vector3(0.31, 0.93, 0.06), pine],
		[Vector3(0.17, 0.58, 0.21), Vector3(0.31, 0.93, 0.06), pine],
		[Vector3(-0.08, 0.57, 0.26), Vector3(0.05, 0.11, 0.04), oak],
		[Vector3(0.08, 0.57, 0.26), Vector3(0.05, 0.11, 0.04), oak],
	]
	_place_furniture(obstacles.wardrobe, rooms, wardrobe, House.BEDROOM_WARDROBE_FRONT)
	_place_furniture(obstacles.primary_wardrobe, rooms, wardrobe)

	_place_furniture(obstacles.bathtub, rooms, [
		[Vector3(0, 0.13, 0), Vector3(0.83, 0.26, 1.88), porcelain],
		[Vector3(0, 0.27, 0), Vector3(0.60, 0.04, 1.64), basin],
		[Vector3(-0.36, 0.35, 0), Vector3(0.12, 0.19, 1.88), porcelain],
		[Vector3(0.36, 0.35, 0), Vector3(0.12, 0.19, 1.88), porcelain],
		[Vector3(0, 0.35, -0.88), Vector3(0.62, 0.19, 0.12), porcelain],
		[Vector3(0, 0.35, 0.88), Vector3(0.62, 0.19, 0.12), porcelain],
		[Vector3(0, 0.49, -0.88), Vector3(0.12, 0.10, 0.12), Color("#677782")],
	])
	var toilet := [
		[Vector3(0, 0.32, -0.25), Vector3(0.57, 0.64, 0.28), porcelain], # cistern
		[Vector3(0, 0.17, 0.10), Vector3(0.32, 0.34, 0.39), porcelain], # pedestal
		[Vector3(0, 0.36, 0.11), Vector3(0.47, 0.17, 0.52), porcelain], # seat and bowl
		[Vector3(0, 0.448, 0.13), Vector3(0.29, 0.008, 0.30), basin],
	]
	_place_furniture(obstacles.toilet, rooms, toilet)
	_place_furniture(obstacles.powder_toilet, rooms, toilet)
	var sink := [
		[Vector3(0, 0.40, 0), Vector3(0.25, 0.80, 0.27), porcelain],
		[Vector3(0, 0.87, 0), Vector3(0.66, 0.18, 0.54), porcelain],
		[Vector3(0, 0.964, 0.03), Vector3(0.43, 0.008, 0.28), basin],
		[Vector3(0, 1.02, -0.20), Vector3(0.10, 0.12, 0.11), Color("#677782")],
	]
	_place_furniture(obstacles.sink, rooms, sink)
	_place_furniture(obstacles.powder_sink, rooms, sink)
	_place_furniture(obstacles.en_suite_toilet, rooms, toilet)
	_place_furniture(obstacles.en_suite_vanity, rooms, sink)
	_place_furniture(obstacles.en_suite_shower, rooms, [
		[Vector3(0, 0.07, 0), Vector3(0.86, 0.14, 0.88), porcelain],
		[Vector3(0, 0.145, 0), Vector3(0.70, 0.01, 0.72), basin],
		[Vector3(0.39, 0.88, 0), Vector3(0.07, 1.70, 0.88), Color("#a7b8b5")],
		[Vector3(0.34, 1.66, -0.31), Vector3(0.17, 0.07, 0.17), Color("#677782")],
	])

	_place_furniture(obstacles.reading_desk, rooms, [
		[Vector3(0, 0.85, 0.10), Vector3(1.71, 0.11, 0.73), pine, &"reading_desk"],
		[Vector3(-0.65, 0.41, 0.10), Vector3(0.33, 0.82, 0.65), oak],
		[Vector3(0.65, 0.41, 0.10), Vector3(0.10, 0.82, 0.65), oak],
		# Tuck the desk chair under the worktop so the north approach stays clear.
		[Vector3(0, 0.26, -0.16), Vector3(0.49, 0.52, 0.46), oak],
		[Vector3(0, 0.77, -0.35), Vector3(0.49, 0.64, 0.09), pine],
		[Vector3(0.37, 1.12, 0.20), Vector3(0.07, 0.43, 0.07), oak],
	])
	# This case dresses the room; the existing Study shelf is still the book source.
	_place_furniture(obstacles.reading_bookcase, rooms, [
		[Vector3(0, 0.45, -0.28), Vector3(0.82, 0.90, 0.18), oak],
		[Vector3(0, 0.14, -0.11), Vector3(0.82, 0.11, 0.51), pine],
		[Vector3(0, 0.50, -0.11), Vector3(0.82, 0.09, 0.51), pine],
		[Vector3(0, 0.88, -0.11), Vector3(0.82, 0.10, 0.51), pine],
		[Vector3(-0.18, 0.32, -0.15), Vector3(0.27, 0.25, 0.30), velvet],
		[Vector3(0.11, 0.31, -0.12), Vector3(0.25, 0.23, 0.31), Color("#b58952")],
		[Vector3(0.08, 0.69, -0.14), Vector3(0.39, 0.29, 0.33), Color("#657773")],
	], House.READING_BOOKCASE_FRONT)
	_draw_armchair(&"reading_chair", velvet)


func _draw_armchair(id: StringName, fabric: Color) -> void:
	var cell := House.furniture_center_cell(id)
	var center := _cell_center(cell)
	var chair: Dictionary = House.OBSTACLES[id]
	var front := Vector3(chair.seat_front)
	var height: float = chair.seat_height
	var size := Vector3(0.74, 0.11, 0.60)
	if front.x != 0:
		size = Vector3(size.z, size.y, size.x)
	# Recess the plinth so the sitter's lower legs clear it.
	var cushion := _box(center + Vector3.UP * (height - 0.055), size,
			fabric, chair.room, false, cell.y)
	var base := _box(center + Vector3.UP * (height - 0.11) * 0.5 - front * 0.10,
			Vector3(0.40, height - 0.11, 0.40), fabric.darkened(0.20), chair.room, false, cell.y)
	var back := _box(center + Vector3.UP * (height + 0.10) - front * 0.28,
			Vector3(size.x, 0.70, size.z) - front.abs() * 0.44, fabric, chair.room, false, cell.y)
	if id == &"reading_chair":
		for part: StaticBody3D in [cushion, base, back]:
			_tag_target(part, chair.room, id)


func _place_furniture(obstacle: Dictionary, rooms: Dictionary, parts: Array,
		front := Vector3i.BACK) -> void:
	var floor: int = rooms[obstacle.room].floor
	var center := _rect_center(obstacle.bounds, floor)
	# Match the existing desk: solid for picking, without a selectable target.
	for part: Array in parts:
		var offset: Vector3 = part[0]
		# Parts are authored with the front toward positive Z. A half-turn
		# reverses both horizontal offsets without changing box dimensions.
		if front == Vector3i.FORWARD:
			offset = Vector3(-offset.x, offset.y, -offset.z)
		var body := _box(center + offset, part[1], part[2], obstacle.room, false, floor)
		if part.size() > 3:
			body.set_meta(&"portable_surface", part[3])


func _draw_stairs(flight: Array, rooms: Dictionary) -> void:
	var lower: Vector3i = flight[0]
	var upper: Vector3i = flight[1]
	var along_x := lower.x != upper.x
	var tread_run := House.STAIR_SPAN * (STAIR_END - STAIR_START) / STAIR_TREADS
	var tread_rise := FLOOR_HEIGHT / (STAIR_TREADS + 1)
	var size := Vector3(tread_run, tread_rise * 2, 0.98) if along_x \
			else Vector3(0.98, tread_rise * 2, tread_run)
	var rail_side := Vector3.FORWARD if along_x else Vector3.LEFT
	var rail_offset := rail_side * 0.43 + Vector3.UP * 1.05
	for landing: Vector3i in flight:
		var room_id: StringName
		for room: StringName in rooms:
			if rooms[room].floor == landing.y \
					and rooms[room].bounds.has_point(Vector2i(landing.x, landing.z)):
				room_id = room
				break
		# The upper cutaway shows the top of the flight disappearing below
		# the landing rather than drawing a staircase floating outside the view.
		var first_visible := 0 if landing == lower else STAIR_TREADS - UPPER_VISIBLE_TREADS
		var start := STAIR_START if landing == lower else UPPER_STAIR_START
		var view := _floor_views[landing.y]
		var rail_color := Color("#795c46")
		# Show the cut edge of the exterior wall around the upper stair opening.
		if landing == upper:
			var down := Vector3(lower - upper + Vector3i.UP).normalized()
			var outer_end := _cell_center(upper) + down * (House.STAIR_SPAN + 0.5) + Vector3.UP * 0.12
			var rim := Color("#252c3a")
			var side_size := Vector3(House.STAIR_SPAN, 0.24, 0.10) if along_x \
					else Vector3(0.10, 0.24, House.STAIR_SPAN)
			var return_size := Vector3(0.10, 0.24, 1.10) if along_x else Vector3(1.10, 0.24, 0.10)
			_mesh_box(view, outer_end - down * House.STAIR_SPAN / 2 - rail_side * 0.50, side_size, rim)
			_mesh_box(view, outer_end, return_size, rim)
		for step in range(first_visible, STAIR_TREADS):
			var progress := lerpf(STAIR_START, STAIR_END, (step + 0.5) / STAIR_TREADS)
			var center := _stair_position(lower, upper, progress)
			center.y = _cell_center(lower).y + tread_rise * step
			var tread := _box(center, size, Color("#a8825e"), room_id, false, landing.y)
			_tag_target(tread, room_id, &"stairs")
			if flight == House.STAIRS[0] and step == House.CREAK_TREAD:
				_tag_preparation(tread, &"floorboards", House.STAIR_CREAK_CELL)
		# The open side borders the hall below and the edge of the cutaway upstairs.
		# Draw the banister without adding new pick targets on the flight.
		var rail_start := _stair_position(lower, upper, start) + rail_offset
		var rail_end := _stair_position(lower, upper, STAIR_END) + rail_offset
		var rail := _mesh_box(view, (rail_start + rail_end) / 2,
				Vector3(0.09, 0.09, rail_start.distance_to(rail_end)), rail_color)
		rail.look_at(rail_end, Vector3.UP)
		for step in range(first_visible, STAIR_TREADS + 1):
			var top := rail_start.lerp(rail_end, float(step - first_visible) / (STAIR_TREADS - first_visible))
			var width := 0.08 if step == first_visible or step == STAIR_TREADS else 0.035
			_mesh_box(view, top - Vector3.UP * 0.51, Vector3(width, 1.02, width), rail_color)
		var signpost := Label3D.new()
		signpost.text = "STAIRS UP" if landing == lower else "STAIRS DOWN"
		signpost.font_size = 30
		signpost.pixel_size = 0.009
		signpost.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		signpost.modulate = Color("#f7cc8f")
		var side := Vector3.BACK if along_x else Vector3.LEFT
		signpost.position = _cell_center(landing) + side * 0.85 + Vector3.UP * 0.30
		_floor_views[landing.y].add_child(signpost)


func _stair_position(lower: Vector3i, upper: Vector3i, progress: float) -> Vector3:
	var first := _cell_center(lower)
	var last := _cell_center(upper)
	var position := first.lerp(last, progress)
	var rise := clampf(inverse_lerp(STAIR_START, STAIR_END, progress), 0.0, 1.0)
	position.y = lerpf(first.y, last.y, rise)
	return position


func _draw_threshold(inside: Vector3i, outside: Vector3i, text: String) -> void:
	var center := _cell_center(inside).lerp(_cell_center(outside), 0.5)
	var size := Vector3(0.9, 0.04, 0.24) if inside.x == outside.x else Vector3(0.24, 0.04, 0.9)
	var view := _floor_views[inside.y]
	_mesh_box(view, center, size, Color("#d4a563"))
	var signpost := Label3D.new()
	if text == "BACK DOOR":
		# Draw the rear leaf in the exterior plane, without camera or navigation cells.
		_mesh_box(view, center + Vector3.UP * 1.20,
				Vector3(0.91, 2.40, 0.09), Color("#765940"))
		_mesh_box(view, center + Vector3(0.32, 1.14, 0.065),
				Vector3(0.09, 0.09, 0.09), Color("#d4a563"))
	else:
		# An open, adult-scale front doorway makes the arrival visible in the cutaway.
		var casing := Color("#9d8065")
		for side: float in [-1.0, 1.0]:
			_mesh_box(view, center + Vector3(side * 0.48, 1.20, 0),
					Vector3(0.08, 2.40, 0.13), casing)
		_mesh_box(view, center + Vector3.UP * 2.44, Vector3(1.04, 0.08, 0.13), casing)
	signpost.text = text
	signpost.font_size = 25
	signpost.pixel_size = 0.009
	signpost.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	signpost.modulate = Color("#f7cc8f")
	signpost.position = center + Vector3(outside - inside) * 0.48 \
			+ Vector3.UP * (2.46 if text == "BACK DOOR" else 0.12)
	view.add_child(signpost)


func _draw_interior_casing(first: Vector3i, second: Vector3i) -> void:
	var from_room := House.room_at(first)
	var to_room := House.room_at(second)
	if from_room == &"stair_hall" or to_room == &"stair_hall":
		# The foyer and rear hall are open to the stair, without door leaves.
		return
	var view := _floor_views[first.y]
	var center := _cell_center(first).lerp(_cell_center(second), 0.5)
	var axis := Vector3.RIGHT if first.x == second.x else Vector3.BACK
	var casing := Color("#9d8065")
	for side: float in [-1.0, 1.0]:
		# Cut jambs at the same section as the partition; omit lintel and leaf.
		_mesh_box(view, center + axis * side * 0.46 + Vector3.UP * 0.12,
				Vector3(0.10, 0.24, 0.10), casing)
	var sill := Vector3(0.82, 0.018, 0.10) if first.x == second.x \
			else Vector3(0.10, 0.018, 0.82)
	_mesh_box(view, center, sill, casing)


func _draw_route(cells: Array[Vector3i]) -> void:
	var overlays: Dictionary[int, Node3D] = {}
	var color := Color("#77e8ec")
	for index in cells.size():
		var cell := cells[index]
		if not overlays.has(cell.y):
			var view := Node3D.new()
			view.name = "NavigationPreview"
			_floor_views[cell.y].add_child(view)
			overlays[cell.y] = view
		var overlay := overlays[cell.y]
		var center := _cell_center(cell) + Vector3.UP * 0.025
		_mesh_box(overlay, center, Vector3(0.23, 0.02, 0.23), color, true)
		if index > 0 and cells[index - 1].y == cell.y:
			var previous := _cell_center(cells[index - 1]) + Vector3.UP * 0.025
			var size := (center - previous).abs() + Vector3(0.08, 0.01, 0.08)
			_mesh_box(overlay, center.lerp(previous, 0.5), size, color, true)


func _cell_center(cell: Vector3i) -> Vector3:
	return Vector3(cell.x + 0.5, cell.y * FLOOR_HEIGHT, cell.z)


func _rect_center(bounds: Rect2i, floor := 0) -> Vector3:
	var center := Vector2(bounds.position) + Vector2(bounds.size) / 2
	return Vector3(center.x, floor * FLOOR_HEIGHT, center.y - 0.5)


func _box_body(parent: Node3D, body_name: String, center: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	if not body_name.is_empty():
		body.name = body_name
	body.position = center
	body.collision_layer = 0
	parent.add_child(body)
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.name = "Shape"
	collider.shape = shape
	body.add_child(collider)
	return body


func _box(center: Vector3, size: Vector3, color: Color, room_id := NO_ROOM,
		is_floor := false, floor := 0) -> StaticBody3D:
	# The pick collider matches the mesh, so walls and furniture block floor picks.
	var body := _box_body(_floor_views[floor], "", center, size)
	body.collision_layer = 1 << floor
	var visual := _mesh_box(body, Vector3.ZERO, size, color)
	if room_id != NO_ROOM:
		var materials: Dictionary = _room_materials.get_or_add(room_id, {})
		materials[visual.mesh.material] = color
	if is_floor:
		body.set_meta(&"room_id", room_id)
		body.set_meta(&"placement_floor", true)
		_floors[room_id] = visual
		_interactive.append(visual)
	return body


func _tag_target(body: StaticBody3D, room: StringName, target: StringName) -> void:
	body.set_meta(&"room_id", room)
	body.set_meta(&"target", target)
	_interactive.append(body.get_child(1))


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
