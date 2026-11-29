extends Node3D
## Thrown frag grenade: arcs to the aim point, bounces once, and goes off
## after a short fuse. Damages everything in the blast, dents or breaks
## open building walls, and knocks people down.

const FLIGHT := 0.8
const FUSE := 0.6
const RADIUS := 6.0
const DAMAGE := 140.0

var _from := Vector3.ZERO
var _to := Vector3.ZERO
var _t := 0.0
var _fuse := FUSE


func launch(from: Vector3, to: Vector3) -> void:
	_from = from
	_to = Vector3(to.x, 0.2, to.z)
	global_position = from
	add_child(StyleKit.box(Vector3(0.28, 0.32, 0.28), Color("3a5a2e"), 0.0, false))


func _process(delta: float) -> void:
	if _t < 1.0:
		_t = minf(1.0, _t + delta / FLIGHT)
		var p := _from.lerp(_to, _t)
		p.y += sin(_t * PI) * 3.5
		global_position = p
		rotation.x += delta * 12.0
		return
	_fuse -= delta
	if _fuse <= 0.0:
		var world := get_tree().get_first_node_in_group("level")
		if world:
			world.explode(global_position + Vector3.UP * 0.5, RADIUS, DAMAGE, Color("3a3a3a"))
		queue_free()
