extends Node3D
## Thrown EMP grenade: arcs to its target, then fries every electrical thing
## nearby: lamps pop, cars stall, appliances and devices go dead for a while.

const RADIUS := 10.0
const FLIGHT := 0.9

var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _t := 0.0


func launch(from: Vector3, to: Vector3) -> void:
	_from = from
	_to = Vector3(to.x, 0.2, to.z)
	global_position = from
	add_child(StyleKit.box(Vector3(0.3, 0.3, 0.3), Color("4cc9f0"), 1.0, false))


func _process(delta: float) -> void:
	_t += delta / FLIGHT
	var p := _from.lerp(_to, minf(_t, 1.0))
	p.y += sin(minf(_t, 1.0) * PI) * 3.0
	global_position = p
	if _t >= 1.0:
		_detonate()


func _detonate() -> void:
	var centre := global_position
	Fx.sparks(get_parent(), centre + Vector3.UP, Color("7ff3ff"))
	Fx.debris(get_parent(), centre + Vector3.UP * 0.5, Color("7ff3ff"), 14, 0.2, 5.0)
	for lamp in get_tree().get_nodes_in_group("street_lamps"):
		if lamp.global_position.distance_to(centre) < RADIUS and lamp.can_hack():
			lamp.on_hack("overload")
	for car in get_tree().get_nodes_in_group("cars"):
		if car.global_position.distance_to(centre) < RADIUS and car.mode == 0:
			car.speed = 0.0
			car.set_mode(1, 8.0)
	for light in get_tree().get_nodes_in_group("stop_lines"):
		if light.has_method("force_red") and light.global_position.distance_to(centre) < RADIUS:
			light.force_red(8.0)
	Damageable.blast(get_tree(), centre, RADIUS, 0.0, "emp")
	var session := Session.of(self)
	if session:
		session.say("EMP: everything electrical is fried")
		session.add_chaos(15)
	queue_free()
