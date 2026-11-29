extends Node3D
## Contactless card reader on a market stall. Hack: drain the till.

const SCREEN := Vector3(0.22, 0.12, 0.3)

var till := 0
var _screen: MeshInstance3D


func _ready() -> void:
	till = randi_range(30, 70)
	_screen = StyleKit.box(SCREEN, Color("4cc9f0"), 0.6)
	_screen.position = Vector3(0, 0.08, 0)
	add_child(_screen)
	var hackable := Hackable.new()
	hackable.display_name = "Card reader"
	hackable.handler = self
	hackable.position = Vector3(0, 0.4, 0)
	add_child(hackable)


func can_hack() -> bool:
	return till > 0


func hack_actions() -> Array:
	return [Hackable.action("drain", "Drain the till", 0.6, 5)]


func on_hack(_id: String) -> String:
	var amount := till
	till = 0
	StyleKit.recolor(_screen, SCREEN, Color("555566"))
	var session := Session.of(self)
	if session:
		session.add_money(amount, "market till")
	return "Till drained"
