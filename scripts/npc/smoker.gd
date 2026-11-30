extends Node3D
## Someone who's stepped out of a bar, restaurant or cafe for a cigarette.
## Stands by the shopfront, now and then lifts it for a drag (the tip
## glows, a puff of smoke), and goes back in after a while. Scare or shoot
## them and they drop it and run.

const LIFE := Vector2(25.0, 55.0)
const RUN_SPEED := 5.5
const TIP := Vector3(0.045, 0.045, 0.045)

var building: BuildingData
var _visual: Node3D
var _arm: Node3D
var _cig: Node3D
var _tip: MeshInstance3D
var _smoke: CPUParticles3D
var _breath: CPUParticles3D
var _alert: Label3D
var _dmg: Damageable
var _life := 30.0
var _cycle := 0.0
var _exhaled := true
var _run_left := 0.0
var _flee_dir := Vector3.ZERO
var _down := false
var rng := RandomNumberGenerator.new()


func _ready() -> void:
	add_to_group("smokers")
	add_to_group("spookable")
	rng.randomize()
	_life = rng.randf_range(LIFE.x, LIFE.y)
	_cycle = rng.randf() * 5.0
	_visual = Node3D.new()
	add_child(_visual)
	var look := PersonLook.roll(rng)
	var b := StyleKit.Builder.new()
	PersonLook.body(b, look, false)
	_visual.add_child(StyleKit.instance(b.commit()))
	# The smoking arm, pivoting at the shoulder.
	_arm = Node3D.new()
	_arm.position = Vector3(0.36, 1.46, 0)
	_visual.add_child(_arm)
	var ab := StyleKit.Builder.new()
	PersonLook.arm(ab, look, 1.0)
	_arm.add_child(StyleKit.instance(ab.commit()))
	_cig = Node3D.new()
	_cig.position = Vector3(-0.02, -0.66, -0.1)
	_arm.add_child(_cig)
	_cig.add_child(StyleKit.box(Vector3(0.03, 0.03, 0.13), Color("f4efe6")))
	_tip = StyleKit.box(TIP, Color("ff6a2a"), 0.8)
	_tip.position = Vector3(0, 0, -0.08)
	_cig.add_child(_tip)
	_smoke = _wisp(0.6, 6)
	_smoke.position = Vector3(0, 0.02, -0.08)
	_cig.add_child(_smoke)
	_breath = _wisp(1.0, 10)
	_breath.one_shot = true
	_breath.emitting = false
	_breath.position = Vector3(0, 1.66, -0.3)
	_visual.add_child(_breath)
	_alert = Fx.alert_label("!", StyleKit.color("heat"))
	_alert.position = Vector3(0, 2.5, 0)
	_alert.visible = false
	add_child(_alert)
	_dmg = Damageable.new()
	_dmg.max_hp = 30.0
	_dmg.radius = 0.55
	_dmg.position = Vector3(0, 1.0, 0)
	_dmg.handler = self
	add_child(_dmg)


## A thin grey smoke emitter.
func _wisp(size: float, amount: int) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = 2.2
	p.local_coords = false
	p.direction = Vector3.UP
	p.spread = 18.0
	p.gravity = Vector3(0.15, 0.35, 0)
	p.initial_velocity_min = 0.1
	p.initial_velocity_max = 0.3
	p.scale_amount_min = 0.06 * size
	p.scale_amount_max = 0.16 * size
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mesh.material = mat
	p.mesh = mesh
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.85, 0.85, 0.9, 0.45))
	ramp.set_color(1, Color(0.85, 0.85, 0.9, 0.0))
	p.color_ramp = ramp
	return p


func is_smoking() -> bool:
	return not _down and _run_left <= 0.0


## Facing the street, a little turned.
func face(dir: Vector3) -> void:
	_visual.rotation.y = atan2(-dir.x, -dir.z)


func _process(delta: float) -> void:
	if _down:
		return
	if _run_left > 0.0:
		_run_left -= delta
		global_position += _flee_dir * RUN_SPEED * delta
		_visual.position.y = absf(sin(_run_left * 18.0)) * 0.12
		if _run_left <= 0.0:
			queue_free()
		return
	_life -= delta
	if _life <= 0.0:
		_go_inside()
		return
	# Every few seconds: hand to mouth, glow, lower, breathe out.
	_cycle += delta
	var phase := fmod(_cycle, 5.0)
	var drag := phase > 3.4 and phase < 4.4
	var lift := 1.95 if drag else 0.35
	_arm.rotation.x = lerp_angle(_arm.rotation.x, lift, 1.0 - exp(-7.0 * delta))
	_arm.rotation.z = lerp_angle(_arm.rotation.z, -0.45 if drag else 0.0, 1.0 - exp(-7.0 * delta))
	StyleKit.recolor(_tip, TIP, Color("ffb04a") if drag else Color("ff6a2a"), 1.0 if drag else 0.6)
	if drag:
		_exhaled = false
	elif not _exhaled and phase > 4.6:
		_exhaled = true
		_breath.restart()
	_visual.rotation.y += sin(_cycle * 0.7) * 0.05 * delta


func _go_inside() -> void:
	set_process(false)
	var tw := create_tween()
	tw.tween_property(_visual, "scale", Vector3(0.9, 0.9, 0.9), 0.3)
	tw.tween_callback(queue_free)


## Run off if something kicks off within `radius`.
func panic_from(source: Vector3, radius: float) -> void:
	if _down or _run_left > 0.0 or source.distance_to(global_position) > radius:
		return
	_flee_dir = global_position - source
	_flee_dir.y = 0.0
	if _flee_dir.length() < 0.1:
		_flee_dir = Vector3(1, 0, 0)
	_flee_dir = _flee_dir.normalized()
	_run_left = 4.0
	face(_flee_dir)
	_arm.rotation = Vector3.ZERO
	_cig.visible = false
	_smoke.emitting = false
	_alert.visible = true
	remove_from_group("smokers")


func on_damaged(_amount: float, _kind: String, from: Vector3) -> void:
	panic_from(from, 999.0)


func on_destroyed(_kind: String, _from: Vector3) -> void:
	_down = true
	_cig.visible = false
	_smoke.emitting = false
	_alert.visible = false
	remove_from_group("smokers")
	remove_from_group("spookable")
	var tw := create_tween()
	tw.tween_property(_visual, "rotation:x", -PI * 0.5, 0.35)
	get_tree().create_timer(30.0).timeout.connect(queue_free)
