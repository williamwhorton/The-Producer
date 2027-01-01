extends Node3D
## #272 original articulated proxy. One palette-colored, bone-weighted surface
## for each look; no external models, textures, clips or facial motion inputs.

const Figure = preload("res://world/participant_figure.gd")
const BONES := ["pelvis", "chest", "head", "mouth", "brows", "book",
	"left_upper_arm", "left_forearm", "left_hand", "left_thigh", "left_shin", "left_foot",
	"right_upper_arm", "right_forearm", "right_hand", "right_thigh", "right_shin", "right_foot"]
const PARENTS := [-1, 0, 1, 2, 2, 0, 1, 1, 1, 0, 0, 0, 1, 1, 1, 0, 0, 0]
const LOOKS := {
	&"test_a": [0.139, 0.086, "#ae5140", "#e9ba97", "#482624", "#382d39", "#efc79c"],
	&"test_b": [0.181, 0.101, "#2f7779", "#be8869", "#252431", "#334051", "#9dc9be"],
	&"leena_rao": [0.152, 0.091, "#726497", "#a36b4e", "#241e2a", "#3d3545", "#ded2e1"],
	&"owen_price": [0.166, 0.094, "#ab7d34", "#d8a481", "#695046", "#4f4638", "#f3d791"],
}

var _skeleton := Skeleton3D.new()
var _material := StandardMaterial3D.new()
var _model := MeshInstance3D.new()
var _poses: Array[Transform3D] = []
var _shoulder: float


func _init(id: StringName, sample: Figure) -> void:
	var look: Array = LOOKS[id]
	_shoulder = look[0]
	var face_width: float = look[1]
	var coat := Color(look[2])
	var skin_color := Color(look[3])
	var hair := Color(look[4])
	var pants := Color(look[5])
	var trim := Color(look[6])
	var ink := Color("#2d2023")
	var skin := Skin.new()
	_skeleton.name = "Skeleton3D"
	add_child(_skeleton)
	_poses.resize(BONES.size())
	for index in BONES.size():
		_skeleton.add_bone(BONES[index])
		_skeleton.set_bone_parent(index, PARENTS[index])
		# Each component is modeled around its own joint. An identity inverse
		# bind maps that bone-local geometry into the sampled pose.
		skin.add_bind(index, Transform3D.IDENTITY)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_part(surface, 0, Vector3.ZERO, Vector3(_shoulder * 1.60, 0.116, 0.183), pants)
	_part(surface, 1, Vector3.ZERO, Vector3(_shoulder * 2, 0.304, 0.205), coat)
	_part(surface, 1, Vector3(0, 0.105, 0.065), Vector3(_shoulder * 1.47, 0.066, 0.09), trim)
	_part(surface, 1, Vector3(0, 0.152, 0), Vector3(0.083, 0.111, 0.081), skin_color)
	_part(surface, 2, Vector3.ZERO, Vector3(face_width * 2, 0.195, 0.164), skin_color)
	_part(surface, 2, Vector3(0, 0.058, -0.034),
		Vector3(face_width * 2.16, 0.129, 0.168), hair)
	match id:
		&"test_a": # Straight bob.
			_part(surface, 2, Vector3(0, -0.021, -0.048), Vector3(0.187, 0.177, 0.13), hair)
		&"test_b": # Broad jaw, close crop and facial hair.
			_part(surface, 2, Vector3(0, -0.057, 0.028), Vector3(0.171, 0.080, 0.128), hair)
		&"leena_rao": # Tied-up hair and longer outerwear.
			_part(surface, 2, Vector3(0, 0.112, -0.057), Vector3(0.113, 0.097, 0.103), hair)
			_part(surface, 0, Vector3(0, -0.008, 0), Vector3(0.292, 0.158, 0.197), coat)
		&"owen_price": # Forward sweep and contrast sleeves.
			_part(surface, 2, Vector3(0.024, 0.088, 0.024), Vector3(0.148, 0.088, 0.125), hair)
	_part(surface, 2, Vector3(0, -0.005, 0.076), Vector3(0.039, 0.046, 0.046), skin_color)
	_part(surface, 3, Vector3.ZERO, Vector3(0.060, 0.020, 0.014), ink)
	_part(surface, 5, Vector3.ZERO, Vector3(0.257, 0.023, 0.164), Color("#453039"), true)
	for index in 2:
		var side := -1.0 if index == 0 else 1.0
		var limb := 6 + index * 6
		_part(surface, 2, Vector3(side * 0.041, 0.015, 0.074), Vector3(0.036, 0.018, 0.018), ink)
		_part(surface, 4, Vector3(side * 0.044, 0, 0), Vector3(0.053, 0.014, 0.014), hair)
		_part(surface, 5, Vector3(side * 0.061, 0.015, 0),
			Vector3(0.115, 0.016, 0.152), Color("#f2e4bc"), true)
		_part(surface, limb, Vector3.ZERO, Vector3(0.106, 1.15, 0.105), coat)
		_part(surface, limb + 1, Vector3.ZERO, Vector3(0.086, 1.16, 0.084),
			trim if id == &"owen_price" else coat)
		_part(surface, limb + 2, Vector3.ZERO, Vector3(0.080, 0.084, 0.078), skin_color)
		_part(surface, limb + 3, Vector3.ZERO, Vector3(0.126, 1.32, 0.131), pants)
		_part(surface, limb + 4, Vector3.ZERO, Vector3(0.099, 1.21, 0.104), pants)
		_part(surface, limb + 5, Vector3.ZERO, Vector3(0.119, 0.076, 0.185), Color("#252633"))
	_material.vertex_color_use_as_albedo = true
	_material.vertex_color_is_srgb = true
	surface.set_material(_material)
	surface.index()
	_model.mesh = surface.commit()
	_model.skin = skin
	_model.skeleton = NodePath("../Skeleton3D")
	_model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Vertex storage is bone-local; cull against the full observed pose envelope.
	_model.custom_aabb = AABB(Vector3(-0.65, -0.12, -0.45), Vector3(1.3, 1.23, 1.05))
	add_child(_model)
	scale = sample.scale


func sample_pose(source: Figure, progress: float) -> void:
	# Sample the existing presenter *after* camera interpolation. It owns
	# feet, furniture height, head orientation, hand and grip targets.
	var hip := Vector3.UP * source._to.hip
	var torso: Transform3D = source._torso.transform
	var head: Transform3D = source._head.transform
	var blend := smoothstep(0.0, 0.45, progress)
	var opening := lerpf(_mouth_opening(source._from.name), _mouth_opening(source._to.name), blend)
	var turn_weight := lerpf(float(source._from.name == &"turns_toward_sound"),
		float(source._to.name == &"turns_toward_sound"), blend)
	_poses[0] = Transform3D(Basis.IDENTITY, hip)
	_poses[1] = torso
	_poses[2] = head
	_poses[3] = head * Transform3D(Basis.from_scale(Vector3(1, opening, 1)), Vector3(0, -0.039, 0.077))
	_poses[4] = head.translated_local(Vector3(0, 0.038 + 0.020 * turn_weight, 0.064))
	_poses[5] = source._book.transform.scaled_local(Vector3.ONE if source._book.visible else Vector3.ONE * 0.001)
	for index in 2:
		var side := -1.0 if index == 0 else 1.0
		var limb := 6 + index * 6
		var upper_arm: MeshInstance3D = source._arms[index]
		var shoulder := upper_arm.transform * Vector3(0, -0.5, 0)
		shoulder.x = side * _shoulder * 0.83
		shoulder.y -= 0.022
		var hand: Vector3 = source._hands[index].position
		var elbow := shoulder.lerp(hand, 0.5) + Vector3(side * 0.025, -0.039, -0.049)
		var shin: MeshInstance3D = source._legs[index]
		var ankle := shin.transform * Vector3(0, 0.5, 0)
		var pelvis := Vector3(side * 0.077, hip.y, 0)
		var knee := shin.transform * Vector3(0, -0.5, 0) if source._to.seated \
			else pelvis.lerp(ankle, 0.52) + Vector3(0, 0, 0.026)
		_poses[limb] = _segment(shoulder, elbow)
		_poses[limb + 1] = _segment(elbow, hand)
		_poses[limb + 2] = Transform3D(torso.basis, hand)
		_poses[limb + 3] = _segment(pelvis, knee)
		_poses[limb + 4] = _segment(knee, ankle)
		_poses[limb + 5] = source._boots[index].transform
	for index in BONES.size():
		var pose := _poses[index]
		if PARENTS[index] >= 0:
			pose = _poses[PARENTS[index]].affine_inverse() * pose
		_skeleton.set_bone_pose_position(index, pose.origin)
		_skeleton.set_bone_pose_rotation(index, pose.basis.get_rotation_quaternion())
		_skeleton.set_bone_pose_scale(index, pose.basis.get_scale())
	_material.albedo_color = Color.WHITE.darkened(0.35) if source._dimmed else Color.WHITE


func _mouth_opening(action: StringName) -> float:
	match action:
		&"turns_toward_sound": return 1.65
		&"reading", &"picks_up_book": return 0.38
		_: return 0.43


func _segment(start: Vector3, finish: Vector3) -> Transform3D:
	var span := finish - start
	var basis := Basis(Quaternion(Vector3.UP, span.normalized()))
	return Transform3D(basis.scaled_local(Vector3(1, span.length(), 1)), start.lerp(finish, 0.5))


func _part(surface: SurfaceTool, bone: int, center: Vector3, size: Vector3,
		color: Color, flat := false) -> void:
	var shape: PrimitiveMesh
	if flat:
		shape = BoxMesh.new()
	else:
		var rounded := SphereMesh.new()
		rounded.radial_segments = 12
		rounded.rings = 6
		rounded.radius = 0.5
		rounded.height = 1.0
		shape = rounded
	var arrays := shape.get_mesh_arrays()
	for vertex: int in arrays[Mesh.ARRAY_INDEX]:
		surface.set_color(color)
		surface.set_normal((arrays[Mesh.ARRAY_NORMAL][vertex] / size).normalized())
		surface.set_bones(PackedInt32Array([bone, 0, 0, 0]))
		surface.set_weights(PackedFloat32Array([1, 0, 0, 0]))
		surface.add_vertex(center + size * arrays[Mesh.ARRAY_VERTEX][vertex])
