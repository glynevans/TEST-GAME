extends Node3D
## A banknote that pops out, lands, then flies to the player when close.

const MAGNET_RANGE := 7.0
const COLLECT_RANGE := 1.2
const LIFETIME := 30.0

var value := 20
var velocity := Vector3.ZERO
var _age := 0.0
var _landed := false
var _player: Node3D


func _ready() -> void:
	add_to_group("cash")
	add_child(StyleKit.box(Vector3(0.5, 0.08, 0.3), StyleKit.color("cash"), 0.8, false))
	_player = get_tree().get_first_node_in_group("player")


func _process(delta: float) -> void:
	_age += delta
	if _age > LIFETIME:
		queue_free()
		return
	rotation.y += delta * 3.0
	if not _landed:
		velocity.y -= 14.0 * delta
		position += velocity * delta
		if position.y <= 0.15:
			position.y = 0.15
			_landed = true
		return
	if _player == null:
		return
	var target := _player.global_position + Vector3.UP * 1.0
	var d := global_position.distance_to(target)
	if d < COLLECT_RANGE:
		var session := Session.of(self)
		if session:
			session.add_money(value, "cash")
		queue_free()
	elif d < MAGNET_RANGE:
		global_position = global_position.move_toward(target, (14.0 - d) * delta)
	else:
		position.y = 0.15 + absf(sin(_age * 3.0)) * 0.15
