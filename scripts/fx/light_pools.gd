class_name LightPools
extends MultiMeshInstance3D
## Fake light at night: soft additive pools of colour on the ground under
## street lamps, shopfronts and neon. One MultiMesh (one draw call), no real
## lights, so it costs almost nothing in a browser.

const MAX_POOLS := 220

var _count := 0
var _colours: Array[Color] = []
var _on: Array[bool] = []


func _ready() -> void:
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true
	var quad := PlaneMesh.new()
	quad.size = Vector2(2, 2)
	mm.mesh = quad
	mm.instance_count = MAX_POOLS
	mm.visible_instance_count = 0
	multimesh = mm
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
varying vec4 col;
void vertex() { col = INSTANCE_CUSTOM; }
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float f = pow(clamp(1.0 - d, 0.0, 1.0), 1.8);
	ALBEDO = col.rgb * f * col.a;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	material_override = mat


## Add a pool at `pos` (on the ground). Returns its index.
func add(pos: Vector3, colour: Color, radius: float, strength := 0.55) -> int:
	if _count >= MAX_POOLS:
		return -1
	var i := _count
	_count += 1
	multimesh.visible_instance_count = _count
	multimesh.set_instance_transform(i, Transform3D(Basis().scaled(Vector3(radius, 1, radius)), Vector3(pos.x, 0.07, pos.z)))
	var c := colour.srgb_to_linear()
	_colours.append(Color(c.r, c.g, c.b, strength))
	_on.append(true)
	multimesh.set_instance_custom_data(i, _colours[i])
	return i


func set_on(i: int, on: bool) -> void:
	if i < 0 or i >= _count or _on[i] == on:
		return
	_on[i] = on
	multimesh.set_instance_custom_data(i, _colours[i] if on else Color(0, 0, 0, 0))


func is_on(i: int) -> bool:
	return i >= 0 and i < _count and _on[i]
