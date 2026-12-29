extends Node3D
## Replaceable Rowan House miniatures. Local +Z is forward.

class Pose:
	var name: StringName
	var seated: bool
	var hip: float
	var lean := 0.0
	var bow := 0.0
	var feet := Vector2.ZERO
	var left: Vector3
	var right: Vector3
	var book_visible: bool

var _from: Pose
var _to: Pose
var _torso: MeshInstance3D
var _head: Node3D
var _book: Node3D
var _arms: Array[MeshInstance3D] = []
var _hands: Array[MeshInstance3D] = []
var _legs: Array[MeshInstance3D] = []
var _thighs: Array[MeshInstance3D] = []
var _boots: Array[MeshInstance3D] = []
var _shoulder: float
var _stature: float
var _materials: Dictionary[StandardMaterial3D, Color] = {}
var _meshes: Array[MeshInstance3D] = []
var _highlight: Material
var _dimmed := false
var pose: StringName
var pick_size: Vector3
var pick_center: Vector3


func _init(id: StringName) -> void:
	var mara := id == &"test_a"
	var daniel := id == &"test_b"
	var coat := Color("#bd624a") if mara else Color("#52878b" if daniel else "#927c53")
	var trim := Color("#e6bd83") if mara else Color("#c3d8c8")
	var hair := Color("#51312a") if mara else Color("#262b34")
	var skin := Color("#e2ae91") if mara else Color("#b98264")
	var trousers := Color("#453539") if mara else Color("#333e50")
	var shoes := Color("#252936")
	if id == &"leena_rao":
		coat = Color("#7775a0")
		skin = Color("#a76f54")
	elif id == &"owen_price":
		coat = Color("#a88a51")
		hair = Color("#573c30")
		skin = Color("#d2a98a")
	_shoulder = 0.136 if mara else 0.176
	_stature = 0.96 if mara else 1.07
	_torso = _box(self, Vector3.ZERO, Vector3(_shoulder * 2, 0.32, 0.20), coat)
	_box(_torso, Vector3(0, 0.107, 0), Vector3(_shoulder * 1.5, 0.065, 0.219), trim)
	_head = Node3D.new()
	add_child(_head)
	_box(_head, Vector3.ZERO, Vector3(0.173, 0.182, 0.16), skin)
	_box(_head, Vector3(0, 0.081, -0.025), Vector3(0.195, 0.074, 0.17), hair)
	_box(_head, Vector3(0, -0.015, -0.078),
			Vector3(0.192, 0.197 if mara else 0.097, 0.065), hair)
	_box(_head, Vector3(0, -0.015, 0.086), Vector3(0.052, 0.060, 0.042), skin)
	for i in 2:
		_arms.append(_box(self, Vector3.ZERO, Vector3(0.083, 1, 0.083), coat))
		_hands.append(_box(self, Vector3.ZERO, Vector3(0.076, 0.080, 0.074), skin))
		_legs.append(_box(self, Vector3.ZERO, Vector3(0.105, 1, 0.105), trousers))
		_thighs.append(_box(self, Vector3.ZERO, Vector3(0.108, 1, 0.108), trousers))
		_boots.append(_box(self, Vector3.ZERO, Vector3(0.112, 0.075, 0.18), shoes))
	_book = Node3D.new()
	add_child(_book)
	_box(_book, Vector3.ZERO, Vector3(0.258, 0.032, 0.16), Color("#49353b"))
	for side: float in [-1.0, 1.0]:
		var page := _box(_book, Vector3(side * 0.061, 0.022, 0),
				Vector3(0.114, 0.02, 0.148), Color("#f1dfb4"))
		page.rotation.z = side * 0.12
	var neutral := {"activity": &"stationary"}
	set_actions(neutral, neutral, 0.0, 0.0)
	animate(1.0, 0.0)


func set_actions(previous: Dictionary, current: Dictionary,
		previous_seat_height: float, seat_height: float) -> void:
	_from = _action_pose(previous, previous_seat_height)
	_to = _action_pose(current, seat_height)
	pose = _to.name


func _action_pose(action: Dictionary, seat_height: float) -> Pose:
	var activity: StringName = action.activity
	var gesture: StringName = action.get("gesture", &"")
	var sample := Pose.new()
	sample.seated = seat_height > 0.0
	sample.name = activity
	sample.hip = 0.43 * _stature
	sample.book_visible = gesture == &"picks_up_book" or (activity == &"reading" and gesture == &"")
	sample.left = Vector3(-_shoulder - 0.049, -0.15, 0.02)
	sample.right = Vector3(_shoulder + 0.049, -0.15, 0.02)
	if activity == &"moving":
		sample.lean = 0.075
	if sample.seated:
		sample.name = &"seated_rest"
		sample.hip = seat_height + 0.045
		sample.feet = Vector2(0.295, 0.285)
		sample.lean = -0.07
		sample.bow = 0.12
		sample.left = Vector3(-0.14, -0.105, 0.17)
		sample.right = Vector3(0.14, -0.105, 0.17)
	elif activity == &"resting":
		sample.name = &"standing_rest"
		sample.feet = Vector2(0.05, -0.02)
		sample.lean = -0.04
		sample.bow = 0.12
	if gesture != &"":
		sample.name = gesture
	match sample.name:
		&"reading":
			sample.lean = 0.09
			sample.bow = 0.52
			sample.left = Vector3(-0.117, -0.035, 0.23)
			sample.right = Vector3(0.117, -0.035, 0.23)
		&"picks_up_book":
			sample.lean = 0.26
			sample.bow = 0.28
			sample.left = Vector3(-0.117, 0.09, 0.30)
			sample.right = Vector3(0.117, 0.09, 0.30)
		&"speaking":
			sample.right = Vector3(_shoulder + 0.20, 0.072, 0.17)
			sample.bow = -0.06
		&"turns_toward_sound":
			sample.lean = -0.07
			sample.bow = -0.24
			sample.left = Vector3(-_shoulder - 0.12, -0.05, 0.08)
			sample.right = Vector3(_shoulder + 0.12, -0.05, 0.08)
		&"raises_hands":
			sample.left = Vector3(-0.22, 0.28, 0.16)
			sample.right = Vector3(0.22, 0.28, 0.16)
		&"fans_self":
			sample.right = Vector3(0.14, 0.22, 0.25)
			sample.bow = -0.16
		&"rubs_arms":
			sample.left = Vector3(0.09, 0.04, 0.15)
			sample.right = Vector3(-0.09, 0.03, 0.19)
			sample.bow = 0.18
	return sample


func animate(blend: float, stride: float, grade := 0.0) -> void:
	var hip := _to.hip
	var lean := lerpf(_from.lean, _to.lean, blend)
	var bow := lerpf(_from.bow, _to.bow, blend)
	# Use the actual support at this tick: the hips and legs must stay on
	# the occupied cushion or the walkable floor, even during a gesture.
	var feet := _to.feet
	if _from.seated == _to.seated:
		feet = _from.feet.lerp(_to.feet, blend)
	feet += Vector2(stride, -stride)
	var left := _from.left.lerp(_to.left, blend)
	var right := _from.right.lerp(_to.right, blend)
	left.z -= stride * 0.65
	right.z += stride * 0.65
	_torso.position = Vector3(0, hip + 0.125, lean * 0.4)
	_torso.rotation.x = lean
	_head.position = Vector3(0, hip + 0.36, lean)
	_head.rotation.x = bow
	for i in 2:
		var side := -1.0 if i == 0 else 1.0
		var shoulder := Vector3(side * (_shoulder + 0.036), hip + 0.22, lean * 0.6)
		_hands[i].position = _torso.position + (left if i == 0 else right)
		_segment(_arms[i], shoulder, _hands[i].position)
		var lift := maxf(stride if i == 0 else -stride, 0.0) * 0.28 + grade * feet[i]
		_boots[i].position = Vector3(side * 0.077, 0.038 + lift, feet[i] + 0.039)
		var pelvis := Vector3(side * 0.077, hip, 0)
		var knee := Vector3(side * 0.077, hip - 0.01, feet[i])
		_thighs[i].visible = _to.seated
		if _to.seated:
			_segment(_thighs[i], pelvis, knee)
		_segment(_legs[i], knee if _to.seated else pelvis, Vector3(side * 0.077, 0.07 + lift, feet[i]))
	_book.visible = _to.book_visible
	_book.position = _torso.position + (left + right) * 0.5 + Vector3(0, 0.03, 0.02)
	_book.scale = Vector3.ONE * (1.0 if _from.book_visible else maxf(0.01, blend))
	_book.rotation.x = -0.45
	var height := _head.position.y + 0.14
	pick_size = Vector3(_shoulder * 2 + 0.12, height, 0.32)
	pick_center = Vector3.UP * height * 0.5


func set_highlight(material: Material) -> void:
	if material == _highlight:
		return
	_highlight = material
	for mesh: MeshInstance3D in _meshes:
		mesh.material_overlay = material


func set_dimmed(dimmed: bool) -> void:
	if _dimmed == dimmed:
		return
	_dimmed = dimmed
	for material: StandardMaterial3D in _materials:
		var color := _materials[material]
		material.albedo_color = color.darkened(0.35) if dimmed else color


func _segment(mesh: MeshInstance3D, start: Vector3, finish: Vector3) -> void:
	var span := finish - start
	mesh.position = (start + finish) / 2.0
	mesh.quaternion = Quaternion(Vector3.UP, span.normalized())
	mesh.scale = Vector3(1, span.length(), 1)


func _box(parent: Node3D, center: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	_materials[material] = color
	mesh.material = material
	part.mesh = mesh
	part.position = center
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(part)
	_meshes.append(part)
	return part
