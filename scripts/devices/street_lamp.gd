extends Node3D
## Street lamp. Hack: overload it (sparks, goes dark, startles people).
## The junction box can switch every lamp off at once (blackout).

const HEAD := Vector3(0.6, 0.35, 0.6)

var powered := true
var _head: MeshInstance3D
var _broken_left := 0.0


func _ready() -> void:
	add_to_group("street_lamps")
	_head = StyleKit.box(HEAD, StyleKit.color("lamp"), 1.0)
	_head.position = Vector3(0, 5.1, 0)
	add_child(_head)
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


func set_power(on: bool) -> void:
	powered = on
	_apply()


func _apply() -> void:
	var lit := powered and _broken_left <= 0.0
	StyleKit.recolor(_head, HEAD, StyleKit.color("lamp") if lit else Color("4a4458"), 1.0 if lit else 0.0)


func _process(delta: float) -> void:
	if _broken_left > 0.0:
		_broken_left -= delta
		if _broken_left <= 0.0:
			_apply()
