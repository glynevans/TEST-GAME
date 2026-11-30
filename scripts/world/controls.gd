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
	"hack": [KEY_F],
	"hack_alt": [KEY_G],
	"hack_next": [KEY_T],
	"target_next": [KEY_TAB],     # lock-on mode: next target
	"aim_mode": [KEY_L],          # switch cursor aim / lock-on
	"gadget_next": [KEY_9],       # taser / paint gun / EMP
	"focus": [KEY_V],             # special ability: slow time
	"cam_rotate_left": [KEY_Q],
	"cam_rotate_right": [KEY_E],
	"cam_reset": [KEY_HOME],
	"zoom_in": [KEY_EQUAL, KEY_KP_ADD],
	"zoom_out": [KEY_MINUS, KEY_KP_SUBTRACT],
	"scan": [KEY_X],
	"scan_upgrade": [KEY_U],
	"floor_up": [KEY_PAGEUP, KEY_BRACKETRIGHT],
	"floor_down": [KEY_PAGEDOWN, KEY_BRACKETLEFT],
	"use": [KEY_C],
	"weapon_next": [KEY_Z],       # tap: next weapon, hold: weapon wheel
	"reload": [KEY_R],
	"crouch": [KEY_SPACE],        # crouch; next to a car or wall: take cover
	"handbrake": [KEY_SPACE],     # same key, in a car
	"boost": [KEY_SHIFT],         # same key as sprint, in a car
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
