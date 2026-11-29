extends Node3D
## A building's smart windows. Hacks:
##   Clear the glass   your scanner can see into this building for a while,
##                     even before you've upgraded it to level 2
##   Pop the latch     the building can be entered through the window

const LOOK_TIME := 20.0

var building: BuildingData
var world: Node


func _ready() -> void:
	var h := Hackable.new()
	h.display_name = "Smart windows"
	h.cooldown = 1.0
	h.handler = self
	add_child(h)


func hack_actions() -> Array:
	var out := [Hackable.action("glass", "Clear the glass (scan to look in)", 0.1, 0)]
	if not building.window_open:
		out.append(Hackable.action("latch", "Pop the window latch", 0.3, 2))
	return out


func on_hack(id: String) -> String:
	if id == "glass":
		world.scanner.reveal(building, LOOK_TIME)
		return "Smart glass cleared: open the scanner (X) to look inside"
	building.window_open = true
	return "Window latch popped: you can climb in" + (" (alarm armed!)" if building.alarm_armed else "")
