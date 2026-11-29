class_name Hackable
extends Node3D
## Reusable "this can be hacked" component. Add it as a child of anything
## (traffic light, car, CCTV...) and give it a handler object that has:
##   func hack_label() -> String      text shown in the prompt
##   func can_hack() -> bool          optional, defaults to true
##   func on_hacked() -> String       does the effect, returns a log line
## The HackController on the player finds these through the "hackable" group.

signal hacked(message: String)

@export var display_name := "Device"
## Seconds before the same device can be hacked again.
@export var cooldown := 1.0

var handler: Object
var _ready_at := 0.0


func _enter_tree() -> void:
	add_to_group("hackable")


func label() -> String:
	if handler and handler.has_method("hack_label"):
		return handler.hack_label()
	return "Hack %s" % display_name


func is_available() -> bool:
	if Time.get_ticks_msec() / 1000.0 < _ready_at:
		return false
	if handler and handler.has_method("can_hack"):
		return handler.can_hack()
	return true


func hack() -> String:
	if not is_available():
		return ""
	_ready_at = Time.get_ticks_msec() / 1000.0 + cooldown
	var message := "%s hacked" % display_name
	if handler and handler.has_method("on_hacked"):
		message = handler.on_hacked()
	hacked.emit(message)
	return message
