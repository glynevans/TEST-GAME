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
