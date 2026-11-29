class_name Controls
extends RefCounted
## Keyboard actions, registered at startup. Touch controls press the same
## actions, so gameplay code never needs to know which device is in use.

const KEYS := {
	"move_forward": [KEY_W, KEY_UP],
	"move_back": [KEY_S, KEY_DOWN],
	"move_left": [KEY_A, KEY_LEFT],
	"move_right": [KEY_D, KEY_RIGHT],
	"sprint": [KEY_SHIFT],
	"hack": [KEY_F, KEY_SPACE],
	"hack_alt": [KEY_G],
	"hack_next": [KEY_TAB],
	"cam_rotate_left": [KEY_Q],
	"cam_rotate_right": [KEY_E],
	"cam_reset": [KEY_R],
	"scan": [KEY_X],
	"scan_upgrade": [KEY_U],
	"floor_up": [KEY_PAGEUP, KEY_BRACKETRIGHT],
	"floor_down": [KEY_PAGEDOWN, KEY_BRACKETLEFT],
	"use": [KEY_C],
	"weapon_next": [KEY_Z],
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


## True on phones and tablets (native or in a mobile browser).
static func is_touch_device() -> bool:
	return OS.has_feature("mobile") or OS.has_feature("web_android") \
		or OS.has_feature("web_ios") or DisplayServer.is_touchscreen_available()
