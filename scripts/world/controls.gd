class_name Controls
extends RefCounted
## Registers the prototype's input actions at startup so the project needs
## no hand-edited Input Map yet. Move these into Project Settings > Input Map
## (and add gamepad bindings) once the controls settle.

const KEYS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT],
	"hack": [KEY_F, KEY_SPACE],
	"hack_next": [KEY_TAB],
	"cam_rotate_left": [KEY_Q],
	"cam_rotate_right": [KEY_E],
	"cam_reset": [KEY_R],
}


static func ensure_actions() -> void:
	for action: String in KEYS:
		if not InputMap.has_action(action):
			InputMap.add_action(action)
		for key: Key in KEYS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			if not InputMap.action_has_event(action, ev):
				InputMap.action_add_event(action, ev)
