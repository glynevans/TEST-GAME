class_name Fx
extends RefCounted
## Particle effects. CPU particles so they still run on WebGL and phones.
## Explosions layer a hot core, a fire bloom, rising smoke and a shock ring.
## Gun calls use muzzle() and impact().


static func _particles(parent: Node3D, pos: Vector3, tint: Color, glow: float, amount: int,
		lifetime: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = StyleKit.box_mesh(Vector3.ONE * size, tint, glow, false)
	p.amount = amount
	p.lifetime = lifetime
	p.position = pos
	p.local_coords = false
	parent.add_child(p)
	return p


static func _ramp(stops: PackedColorArray) -> Gradient:
	var g := Gradient.new()
	var n := stops.size()
	var offsets := PackedFloat32Array()
	offsets.resize(n)
	for i in n:
		offsets[i] = float(i) / float(maxi(n - 1, 1))
	g.offsets = offsets
	g.colors = stops
	return g


static func _curve(a: float, b: float) -> Curve:
	var c := Curve.new()
	c.add_point(Vector2(0.0, a))
	c.add_point(Vector2(1.0, b))
	return c


## One-shot burst of sparks that frees itself.
static func sparks(parent: Node3D, pos: Vector3, tint := Color("ffd23f"), amount := 18) -> void:
	var p := _particles(parent, pos, tint, 1.2, amount, 0.55, 0.08)
	p.mesh = StyleKit.box_mesh(Vector3(0.045, 0.22, 0.045), tint, 1.2, false)
	p.one_shot = true
	p.explosiveness = 0.92
	p.direction = Vector3.UP
	p.spread = 68.0
	p.initial_velocity_min = 3.5
	p.initial_velocity_max = 9.0
	p.gravity = Vector3(0, -16, 0)
	p.damping_min = 0.4
	p.damping_max = 1.2
	p.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	p.color_ramp = _ramp(PackedColorArray([
		Color(1, 1, 0.9, 1), tint, tint.darkened(0.4), Color(tint, 0.0),
	]))
	p.scale_amount_curve = _curve(1.0, 0.15)
	p.emitting = true
	p.finished.connect(p.queue_free)


## Continuous water jet; returns the node so the caller can stop it.
static func water_jet(parent: Node3D, pos: Vector3, dir: Vector3) -> CPUParticles3D:
	var p := _particles(parent, pos, Color("7fd3ff"), 0.35, 48, 1.15, 0.16)
	p.direction = (dir + Vector3.UP * 1.6).normalized()
	p.spread = 9.0
	p.initial_velocity_min = 8.0
	p.initial_velocity_max = 12.0
	p.gravity = Vector3(0, -16, 0)
	p.scale_amount_curve = _curve(0.5, 1.4)
	p.color_ramp = _ramp(PackedColorArray([
		Color("e8fbff"), Color("7fd3ff"), Color("3a7ea8"), Color(0.2, 0.45, 0.7, 0.0),
	]))
	p.emitting = true
	return p


## A short "!" pop over someone's head (used for alarms and panic).
static func alert_label(text: String, tint: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	l.no_depth_test = true
	l.fixed_size = true
	l.pixel_size = 0.002
	l.font_size = 40
	l.outline_size = 12
	l.modulate = tint
	l.outline_modulate = StyleKit.color("ink")
	return l


## Chunky voxel debris burst in the colour of whatever broke.
static func debris(parent: Node3D, pos: Vector3, tint: Color, amount := 18, size := 0.35, power := 7.0) -> void:
	var pool := DebrisPool.of(parent.get_tree())
	if pool:
		var at: Vector3 = parent.global_transform * pos if parent.is_inside_tree() else pos
		pool.burst(at, tint, amount, size, power)
		return
	var p := _particles(parent, pos, tint, 0.0, amount, 2.2, size)
	p.one_shot = true
	p.explosiveness = 0.95
	p.direction = Vector3.UP
	p.spread = 80.0
	p.initial_velocity_min = power * 0.5
	p.initial_velocity_max = power
	p.gravity = Vector3(0, -18, 0)
	p.angular_velocity_min = -360.0
	p.angular_velocity_max = 360.0
	p.scale_amount_min = 0.5
	p.scale_amount_max = 1.3
	p.emitting = true
	p.finished.connect(p.queue_free)


## Muzzle streak: a tight spark cone down the barrel.
static func muzzle(parent: Node3D, pos: Vector3, dir: Vector3, heavy := false) -> void:
	var tint := Color("fff1c4") if not heavy else Color("ffb15a")
	var p := _particles(parent, pos, tint, 1.4, 14 if heavy else 8, 0.1, 0.06)
	p.mesh = StyleKit.box_mesh(Vector3(0.035, 0.2, 0.035), tint, 1.4, false)
	p.one_shot = true
	p.explosiveness = 1.0
	p.direction = dir.normalized()
	p.spread = 22.0 if heavy else 10.0
	p.initial_velocity_min = 8.0
	p.initial_velocity_max = 16.0
	p.gravity = Vector3.ZERO
	p.damping_min = 4.0
	p.damping_max = 8.0
	p.set_particle_flag(CPUParticles3D.PARTICLE_FLAG_ALIGN_Y_TO_VELOCITY, true)
	p.color_ramp = _ramp(PackedColorArray([
		Color(1, 1, 0.95), tint, Color(1.0, 0.45, 0.1, 0.4), Color(1, 0.3, 0.05, 0),
	]))
	p.scale_amount_curve = _curve(1.1, 0.1)
	p.emitting = true
	p.finished.connect(p.queue_free)


## Bullet hit: a few sparks and a short puff of dust.
static func impact(parent: Node3D, pos: Vector3, with_smoke := true, tint := Color("ffe08a")) -> void:
	sparks(parent, pos, tint, 7)
	if not with_smoke:
		return
	var puff := _particles(parent, pos, Color("6a645c"), 0.0, 6, 0.55, 0.22)
	puff.one_shot = true
	puff.explosiveness = 0.85
	puff.direction = Vector3.UP
	puff.spread = 40.0
	puff.initial_velocity_min = 0.6
	puff.initial_velocity_max = 1.8
	puff.gravity = Vector3(0, 0.8, 0)
	puff.scale_amount_curve = _curve(0.4, 1.6)
	puff.color_ramp = _ramp(PackedColorArray([
		Color(0.75, 0.7, 0.62, 0.7), Color(0.35, 0.32, 0.3, 0.35), Color(0.15, 0.14, 0.14, 0.0),
	]))
	puff.emitting = true
	puff.finished.connect(puff.queue_free)


## Fireball, rising smoke, sparks, debris and a ground shock ring.
static func explosion(parent: Node3D, pos: Vector3, tint := Color("2a2a2a")) -> void:
	var core := _particles(parent, pos, Color("fff4d2"), 1.5, 22, 0.42, 0.42)
	core.one_shot = true
	core.explosiveness = 1.0
	core.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	core.emission_sphere_radius = 0.35
	core.direction = Vector3.UP
	core.spread = 180.0
	core.initial_velocity_min = 2.0
	core.initial_velocity_max = 7.0
	core.gravity = Vector3(0, 3.5, 0)
	core.damping_min = 1.5
	core.damping_max = 3.0
	core.scale_amount_curve = _curve(0.5, 1.8)
	core.color_ramp = _ramp(PackedColorArray([
		Color(1, 1, 0.92), Color("ffd36a"), Color("ff6a1a"), Color(0.4, 0.08, 0.02, 0.0),
	]))
	core.emitting = true
	core.finished.connect(core.queue_free)

	var bloom := _particles(parent, pos + Vector3.UP * 0.3, Color("ff8c42"), 1.1, 18, 0.7, 0.7)
	bloom.one_shot = true
	bloom.explosiveness = 0.85
	bloom.direction = Vector3.UP
	bloom.spread = 55.0
	bloom.initial_velocity_min = 1.5
	bloom.initial_velocity_max = 4.5
	bloom.gravity = Vector3(0, 2.2, 0)
	bloom.scale_amount_curve = _curve(0.7, 2.4)
	bloom.color_ramp = _ramp(PackedColorArray([
		Color("ffb15a"), Color("ff6a2a"), Color("6a2a12"), Color(0.15, 0.08, 0.06, 0.0),
	]))
	bloom.emitting = true
	bloom.finished.connect(bloom.queue_free)

	var smoke := _particles(parent, pos + Vector3.UP * 0.4, Color("4a4652"), 0.0, 20, 2.6, 0.7)
	smoke.one_shot = true
	smoke.explosiveness = 0.35
	smoke.direction = Vector3.UP
	smoke.spread = 22.0
	smoke.initial_velocity_min = 1.2
	smoke.initial_velocity_max = 2.8
	smoke.gravity = Vector3(0, 1.1, 0)
	smoke.damping_min = 0.3
	smoke.damping_max = 0.8
	smoke.angular_velocity_min = -40.0
	smoke.angular_velocity_max = 40.0
	smoke.scale_amount_curve = _curve(0.45, 2.8)
	smoke.color_ramp = _ramp(PackedColorArray([
		Color(0.55, 0.5, 0.48, 0.15), Color(0.28, 0.26, 0.3, 0.55),
		Color(0.12, 0.11, 0.14, 0.4), Color(0.06, 0.05, 0.07, 0.0),
	]))
	smoke.emitting = true
	smoke.finished.connect(smoke.queue_free)

	debris(parent, pos, tint, 24, 0.45, 10.0)
	sparks(parent, pos + Vector3.UP * 0.2, Color("ffd23f"), 22)

	var ring := ShockRing.new()
	ring.position = Vector3(pos.x, 0.08, pos.z)
	ring.end_scale = 7.5
	parent.add_child(ring)


## Looping smoke or flames (attach to a burning car). Returns the emitter.
static func plume(parent: Node3D, pos: Vector3, flames: bool) -> CPUParticles3D:
	var p: CPUParticles3D
	if flames:
		p = _particles(parent, pos, Color("ff6a2a"), 1.15, 22, 0.85, 0.32)
		p.spread = 14.0
		p.initial_velocity_min = 1.8
		p.initial_velocity_max = 3.6
		p.gravity = Vector3(0, 2.4, 0)
		p.scale_amount_curve = _curve(0.45, 1.5)
		p.color_ramp = _ramp(PackedColorArray([
			Color(1, 0.95, 0.75), Color("ffb03a"), Color("ff4a12"), Color(0.25, 0.08, 0.05, 0.0),
		]))
	else:
		p = _particles(parent, pos, Color("6f6a7d"), 0.0, 16, 2.4, 0.5)
		p.spread = 18.0
		p.initial_velocity_min = 0.8
		p.initial_velocity_max = 1.8
		p.gravity = Vector3(0, 1.3, 0)
		p.damping_min = 0.2
		p.damping_max = 0.6
		p.scale_amount_curve = _curve(0.4, 2.2)
		p.color_ramp = _ramp(PackedColorArray([
			Color(0.45, 0.42, 0.48, 0.2), Color(0.22, 0.2, 0.26, 0.55),
			Color(0.1, 0.09, 0.12, 0.28), Color(0.05, 0.05, 0.06, 0.0),
		]))
	p.direction = Vector3.UP
	p.emitting = true
	return p


## Flat additive ring that opens and fades. Used under explosions.
class ShockRing extends MeshInstance3D:
	var age := 0.0
	var dur := 0.4
	var end_scale := 7.0

	func _ready() -> void:
		var quad := PlaneMesh.new()
		quad.size = Vector2(1.0, 1.0)
		mesh = quad
		cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform float fade = 1.0;
void fragment() {
	vec2 p = UV - vec2(0.5);
	float d = length(p) * 2.0;
	float ring = smoothstep(0.62, 0.82, d) * (1.0 - smoothstep(0.82, 1.0, d));
	float hot = pow(clamp(1.0 - d, 0.0, 1.0), 2.4) * 0.28;
	float edge = ring * smoothstep(0.78, 0.9, d);
	vec3 fire = vec3(1.0, 0.62, 0.22) * (ring * 0.9 + hot);
	vec3 line = vec3(0.55, 0.9, 1.0) * edge * 0.45;
	ALBEDO = (fire + line) * fade;
}
"""
		var mat := ShaderMaterial.new()
		mat.shader = sh
		material_override = mat

	func _process(delta: float) -> void:
		age += delta
		var t := clampf(age / dur, 0.0, 1.0)
		var s := lerpf(0.8, end_scale, t)
		scale = Vector3(s, 1.0, s)
		(material_override as ShaderMaterial).set_shader_parameter("fade", (1.0 - t) * (1.0 - t))
		if age >= dur:
			queue_free()
