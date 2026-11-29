class_name Hackable
extends Node3D
## "This can be hacked" component. Add as a child of any device and give it
## a handler with:
##   func hack_actions() -> Array   [{id, label, heat, chaos}, ...] (1 or 2)
##   func on_hack(id: String) -> String   performs it, returns a log line
##   func can_hack() -> bool          optional
## Heat and chaos from the chosen action go to the Session automatically.

signal hacked(action_id: String, message: String)

@export var display_name := "Device"
@export var cooldown := 1.0

var handler: Object
var _ready_at := 0.0


func _enter_tree() -> void:
	add_to_group("hackable")


static func action(id: String, label: String, heat := 0.0, chaos := 0) -> Dictionary:
	return {"id": id, "label": label, "heat": heat, "chaos": chaos}


func actions() -> Array:
	if handler and handler.has_method("hack_actions"):
		return handler.hack_actions()
	return [action("hack", "Hack %s" % display_name)]


func is_available() -> bool:
	if Time.get_ticks_msec() / 1000.0 < _ready_at:
		return false
	if handler and handler.has_method("can_hack"):
		return handler.can_hack()
	return true


## Run action number `index` (0 = primary, 1 = secondary). Returns the log
## line, or "" if nothing happened.
func hack(index := 0) -> String:
	var list := actions()
	if not is_available() or index < 0 or index >= list.size():
		return ""
	var chosen: Dictionary = list[index]
	_ready_at = Time.get_ticks_msec() / 1000.0 + cooldown
	var text := "%s hacked" % display_name
	if handler and handler.has_method("on_hack"):
		text = handler.on_hack(chosen.id)
	var session := Session.of(self)
	if session:
		session.add_heat(chosen.heat)
		session.add_chaos(chosen.chaos)
	hacked.emit(chosen.id, text)
	return text
