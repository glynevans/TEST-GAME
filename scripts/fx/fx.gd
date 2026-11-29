class_name Fx
extends RefCounted
## Tiny, cheap particle effects (CPU particles: fine on WebGL and phones).


static func _particles(parent: Node3D, pos: Vector3, tint: Color, glow: float, amount: int,
		lifetime: float, size: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.mesh = StyleKit.box_mesh(Vector3.ONE * size, tint, glow, false)
	p.amount = amount
	p.lifetime = lifetime
	p.position = pos
	parent.add_child(p)
	return p


## One-shot burst of sparks that frees itself.
static func sparks(parent: Node3D, pos: Vector3, tint := Color("ffd23f")) -> void:
	var p := _particles(parent, pos, tint, 1.0, 18, 0.8, 0.14)
	p.one_shot = true
	p.explosiveness = 0.9
	p.direction = Vector3.UP
	p.spread = 70.0
	p.initial_velocity_min = 3.0
	p.initial_velocity_max = 7.0
	p.gravity = Vector3(0, -14, 0)
	p.emitting = true
	p.finished.connect(p.queue_free)


## Continuous water jet; returns the node so the caller can stop it.
static func water_jet(parent: Node3D, pos: Vector3, dir: Vector3) -> CPUParticles3D:
	var p := _particles(parent, pos, Color("7fd3ff"), 0.3, 40, 1.1, 0.22)
	p.direction = (dir + Vector3.UP * 1.6).normalized()
	p.spread = 12.0
	p.initial_velocity_min = 7.0
	p.initial_velocity_max = 10.0
	p.gravity = Vector3(0, -14, 0)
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
	# Goes through the shared, capped debris pool when there is one.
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


## Fireball + smoke + debris. Returns nothing; everything frees itself.
static func explosion(parent: Node3D, pos: Vector3, tint := Color("2a2a2a")) -> void:
	var fire := _particles(parent, pos, Color("ff8c42"), 1.0, 26, 0.7, 0.6)
	fire.one_shot = true
	fire.explosiveness = 1.0
	fire.direction = Vector3.UP
	fire.spread = 180.0
	fire.initial_velocity_min = 4.0
	fire.initial_velocity_max = 9.0
	fire.gravity = Vector3(0, 2, 0)
	fire.scale_amount_min = 0.8
	fire.scale_amount_max = 2.2
	fire.emitting = true
	fire.finished.connect(fire.queue_free)
	debris(parent, pos, tint, 24, 0.45, 10.0)
	sparks(parent, pos, Color("ffd23f"))


## Looping smoke or flames (attach to a burning car). Returns the emitter.
static func plume(parent: Node3D, pos: Vector3, flames: bool) -> CPUParticles3D:
	var p := _particles(parent, pos, Color("ff6a2a") if flames else Color("6f6a7d"), 1.0 if flames else 0.0,
		14 if flames else 10, 1.0 if flames else 2.0, 0.35 if flames else 0.55)
	p.direction = Vector3.UP
	p.spread = 15.0
	p.initial_velocity_min = 1.5
	p.initial_velocity_max = 3.0
	p.gravity = Vector3(0, 1.5, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.5
	p.emitting = true
	return p
