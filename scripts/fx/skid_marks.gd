class_name SkidMarks
extends MultiMeshInstance3D
## Rubber left on the road by skidding cars. One MultiMesh, a ring buffer of
## marks: the oldest is reused when it's full.

const MAX_MARKS := 160

var _next := 0


static func of(tree: SceneTree) -> SkidMarks:
	return tree.get_first_node_in_group("skid_marks") as SkidMarks


func _ready() -> void:
	add_to_group("skid_marks")
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	var mark := BoxMesh.new()
	mark.size = Vector3(0.28, 0.01, 0.7)
	mm.mesh = mark
	mm.instance_count = MAX_MARKS
	mm.visible_instance_count = 0
	multimesh = mm
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(0.04, 0.03, 0.06, 0.7)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material_override = mat


func drop(pos: Vector3, yaw: float) -> void:
	var i := _next
	_next = (_next + 1) % MAX_MARKS
	multimesh.visible_instance_count = mini(multimesh.visible_instance_count + 1, MAX_MARKS)
	multimesh.set_instance_transform(i, Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, 0.06, pos.z)))


func count() -> int:
	return multimesh.visible_instance_count
