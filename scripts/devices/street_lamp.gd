extends Node3D
## Street lamp. Hack: overload it (sparks, goes dark, startles people).
## The junction box can switch every lamp off at once (blackout).

const HEAD := Vector3(0.6, 0.35, 0.6)

var powered := true
var _head: MeshInstance3D
var _broken_left := 0.0
var pools: LightPools
var pool := -1


func _ready() -> void:
	add_to_group("street_lamps")
	_head = StyleKit.box(HEAD, StyleKit.color("lamp"), 1.0)
	_head.position = Vector3(0, 5.1, 0)
	add_child(_head)
	var dmg := Damageable.new()
	dmg.max_hp = 15.0
	dmg.radius = 0.5
	dmg.position = Vector3(0, 5.1, 0)
	dmg.immune.assign(["taser", "melee"])
	dmg.handler = self
	add_child(dmg)

	var hackable := Hackable.new()
	hackable.display_name = "Street lamp"
	hackable.handler = self
	hackable.position = Vector3(0, 5.1, 0)
	add_child(hackable)


func can_hack() -> bool:
	return powered and _broken_left <= 0.0


func hack_actions() -> Array:
	return [Hackable.action("overload", "Overload", 0.3, 5)]


func on_hack(_id: String) -> String:
	_broken_left = 20.0
	Fx.sparks(self, _head.position)
	_apply()
	for ped in get_tree().get_nodes_in_group("pedestrians"):
		ped.panic_from(global_position, 8.0)
	return "Street lamp overloaded"


func on_damaged(_amount: float, kind: String, _from: Vector3) -> void:
	if kind == "emp" and can_hack():
		on_hack("overload")


## Shot out: the lamp head drops to the pavement in a shower of sparks.
func on_destroyed(_kind: String, _from: Vector3) -> void:
	_broken_left = INF
	_apply()
	Fx.sparks(self, _head.position)
	var tw := create_tween()
	tw.tween_property(_head, "position:y", 0.2, 0.4).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


func set_power(on: bool) -> void:
	powered = on
	_apply()


func _apply() -> void:
	var lit := powered and _broken_left <= 0.0
	if pools:
		pools.set_on(pool, lit)
	StyleKit.recolor(_head, HEAD, StyleKit.color("lamp") if lit else Color("4a4458"), 1.0 if lit else 0.0)


func _process(delta: float) -> void:
	if _broken_left > 0.0:
		_broken_left -= delta
		if _broken_left <= 0.0:
			_apply()
