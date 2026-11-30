extends Node3D
## RPG rocket: flies straight and fast, explodes on the first thing it hits
## (or at the end of its range), with a smoke trail.

const SPEED := 38.0

var _dir := Vector3.FORWARD
var _left := 60.0
var _damage := 220.0
var _shooter: Node3D
var _trail: CPUParticles3D


func launch(from: Vector3, dir: Vector3, reach: float, damage: float, shooter: Node3D) -> void:
	global_position = from
	_dir = dir.normalized()
	_left = reach
	_damage = damage
	_shooter = shooter
	var body := StyleKit.box(Vector3(0.18, 0.18, 0.7), Color("4a5a3a"), 0.0, false)
	add_child(body)
	look_at(from + _dir, Vector3.UP)
	_trail = Fx.plume(self, Vector3(0, 0, 0.45), false)
	_trail.spread = 5.0


func _physics_process(delta: float) -> void:
	var step := SPEED * delta
	var from := global_position
	var to := from + _dir * step
	var q := PhysicsRayQueryParameters3D.create(from, to)
	if _shooter is CollisionObject3D:
		q.exclude = [(_shooter as CollisionObject3D).get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var boom: Variant = hit.position if hit else null
	if boom == null:
		for n in get_tree().get_nodes_in_group("damageable"):
			var d: Damageable = n
			if d.get_parent() != _shooter and d.ray_hit(from, _dir, step) < INF:
				boom = from + _dir * d.ray_hit(from, _dir, step)
				break
	_left -= step
	if boom == null and _left > 0.0 and to.y > 0.05:
		global_position = to
		return
	var at: Vector3 = boom if boom != null else to
	var world := get_tree().get_first_node_in_group("level")
	if world:
		world.explode(at, 6.0, _damage, Color("3a3a3a"))
	queue_free()
