class_name DebrisPool
extends MultiMeshInstance3D
## Every flying voxel chunk in the game, drawn as ONE MultiMesh (one draw
## call). Simulated in script: gravity, a bounce off the ground, sliding to a
## stop, then shrinking away after a few seconds. Capped (200 desktop, 90 on
## phones); when full, the oldest chunk is recycled.

const LIFE := 8.0
const SHRINK_FROM := 6.0

var cap := 200
var _pos: PackedVector3Array
var _vel: PackedVector3Array
var _spin: PackedVector3Array
var _rot: PackedVector3Array
var _size: PackedFloat32Array
var _age: PackedFloat32Array
var _next := 0
var _live := 0


static func of(tree: SceneTree) -> DebrisPool:
	return tree.get_first_node_in_group("debris_pool") as DebrisPool


func _ready() -> void:
	add_to_group("debris_pool")
	cap = 90 if Controls.is_touch_device() else 200
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	top_level = true
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_custom_data = true          # colour per chunk (works in Compatibility)
	var cube := BoxMesh.new()
	cube.size = Vector3.ONE
	mm.mesh = cube
	mm.instance_count = cap
	mm.visible_instance_count = cap
	multimesh = mm
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode specular_disabled, cull_back;
varying vec3 tint;
void vertex() { tint = INSTANCE_CUSTOM.rgb; }
void fragment() { ALBEDO = tint; ROUGHNESS = 1.0; }
void light() {
	float lit = smoothstep(0.0, 0.06, dot(NORMAL, LIGHT));
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * mix(0.45, 1.0, lit) * 0.8;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	material_override = mat
	_pos.resize(cap)
	_vel.resize(cap)
	_spin.resize(cap)
	_rot.resize(cap)
	_size.resize(cap)
	_age.resize(cap)
	for i in cap:
		_age[i] = LIFE
		mm.set_instance_transform(i, Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO))


## Chunks alive right now (for tests / the debug readout).
func live_count() -> int:
	return _live


## Throw `amount` chunks of `tint` out from `pos`.
func burst(pos: Vector3, tint: Color, amount: int, size: float, power: float) -> void:
	var c := tint.srgb_to_linear()
	for n in amount:
		var i := _next
		_next = (_next + 1) % cap      # oldest gets recycled first
		var dir := Vector3(randf_range(-1, 1), randf_range(0.4, 1.4), randf_range(-1, 1)).normalized()
		_pos[i] = pos
		_vel[i] = dir * randf_range(power * 0.5, power)
		_spin[i] = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9))
		_rot[i] = Vector3.ZERO
		_size[i] = size * randf_range(0.6, 1.3)
		_age[i] = 0.0
		multimesh.set_instance_custom_data(i, Color(c.r, c.g, c.b, 1.0))


func _process(delta: float) -> void:
	var live := 0
	for i in cap:
		if _age[i] >= LIFE:
			continue
		_age[i] += delta
		var half := _size[i] * 0.5
		var v := _vel[i]
		v.y -= 18.0 * delta
		var p := _pos[i] + v * delta
		if p.y < half:
			p.y = half
			v.y = -v.y * 0.3 if absf(v.y) > 1.5 else 0.0
			v.x *= 0.6
			v.z *= 0.6
			_spin[i] *= 0.5
		_pos[i] = p
		_vel[i] = v
		_rot[i] += _spin[i] * delta
		var s := _size[i]
		if _age[i] > SHRINK_FROM:
			s *= clampf((LIFE - _age[i]) / (LIFE - SHRINK_FROM), 0.0, 1.0)
		if _age[i] >= LIFE:
			s = 0.0
		else:
			live += 1
		multimesh.set_instance_transform(i, Transform3D(Basis.from_euler(_rot[i]).scaled(Vector3.ONE * s), p))
	_live = live
