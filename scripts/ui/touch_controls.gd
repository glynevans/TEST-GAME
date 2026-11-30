extends CanvasLayer
## On-screen controls for phones and tablets. Drawn in code (no textures).
##   left side      floating thumbstick (push hard to sprint)
##   right side     HACK (primary), ALT (secondary), NEXT target
##   top right      rotate the view a quarter turn
##   anywhere else  one finger drags to orbit, two fingers pinch to zoom
## Shown automatically on touch devices, or as soon as the screen is touched.

const STICK_RADIUS := 110.0
const KNOB_RADIUS := 48.0

var _world: Node
var _pad: Control
var _font: Font
var _stick_index := -1
var _stick_origin := Vector2.ZERO
var _stick_pos := Vector2.ZERO
var _pressed := {}            # button id -> touch index
var _cam_touches := {}        # touch index -> position
var _pinch_dist := 0.0
var _fire_origin := Vector2.ZERO
var _fire_dragged := false
var _wpn_down := -1


func _ready() -> void:
	layer = 5
	_font = ThemeDB.fallback_font
	_pad = Control.new()
	_pad.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pad.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pad.draw.connect(_on_draw)
	add_child(_pad)
	visible = Controls.is_touch_device()


func bind(world: Node) -> void:
	_world = world


func _size() -> Vector2:
	return _pad.get_viewport_rect().size


## Button layout, recomputed from the screen size so it fits any phone.
func _buttons() -> Dictionary:
	var s := _size()
	var buttons := {
		"hack": [Vector2(s.x - 150, s.y - 160), 82.0],
		"alt": [Vector2(s.x - 330, s.y - 100), 62.0],
		"next": [Vector2(s.x - 120, s.y - 330), 50.0],
		"rot_l": [Vector2(s.x - 250, 80), 42.0],
		"rot_r": [Vector2(s.x - 140, 80), 42.0],
		"scan": [Vector2(s.x - 360, 80), 42.0],
		"fire": [Vector2(s.x - 480, s.y - 170), 64.0],
		"weapon": [Vector2(s.x - 480, s.y - 330), 38.0],
		"crouch": [Vector2(s.x - 600, s.y - 80), 44.0],
		"target": [Vector2(s.x - 600, s.y - 240), 40.0],
		"gadget": [Vector2(s.x - 600, s.y - 390), 36.0],
		"focus": [Vector2(s.x - 720, s.y - 160), 40.0],
	}
	if _world and _world.inside and _world.inside.use_prompt() not in ["", "Locked"]:
		buttons["use"] = [Vector2(s.x - 330, s.y - 260), 50.0]
	if _world and _world.player and _world.player.vehicle:
		buttons["handbrake"] = [Vector2(s.x - 480, s.y - 170), 58.0]
		buttons["boost"] = [Vector2(s.x - 480, s.y - 330), 42.0]
		buttons.erase("fire")
		buttons.erase("weapon")
		buttons.erase("crouch")
		buttons.erase("target")
		buttons.erase("gadget")
	var sc: Scanner = _world.scanner if _world else null
	var inside_now: bool = _world != null and _world.inside != null and _world.inside.inside != null
	if inside_now:
		buttons["floor_up"] = [Vector2(s.x - 120, s.y - 450), 40.0]
		buttons["floor_down"] = [Vector2(s.x - 220, s.y - 450), 40.0]
	if sc and sc.is_open:
		if sc.next_upgrade_cost() > 0:
			buttons["upgrade"] = [Vector2(s.x - 470, 80), 42.0]
		if sc.level() >= 3:
			buttons["floor_up"] = [Vector2(s.x - 120, s.y - 450), 40.0]
			buttons["floor_down"] = [Vector2(s.x - 220, s.y - 450), 40.0]
	return buttons


func _button_at(pos: Vector2) -> String:
	var buttons := _buttons()
	for id: String in buttons:
		var b: Array = buttons[id]
		if pos.distance_to(b[0]) <= (b[1] as float) + 12.0:
			return id
	return ""


func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		var t := event as InputEventScreenTouch
		if t.pressed and not visible:
			visible = true
		if t.pressed:
			_touch_down(t.index, t.position)
		else:
			_touch_up(t.index)
		get_viewport().set_input_as_handled()
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		_touch_move(d.index, d.position, d.screen_relative)
		get_viewport().set_input_as_handled()


func _touch_down(index: int, pos: Vector2) -> void:
	var id := _button_at(pos)
	if id != "":
		_pressed[id] = index
		if id == "fire":
			_fire_origin = pos
			_fire_dragged = false
		elif id == "weapon":
			_wpn_down = Time.get_ticks_msec()
		elif id in ["handbrake", "boost"]:
			Input.action_press(id)
		else:
			_fire(id)
	elif pos.x < _size().x * 0.45 and _stick_index == -1:
		_stick_index = index
		_stick_origin = pos
		_stick_pos = pos
	else:
		_cam_touches[index] = pos
		_pinch_dist = _pinch_distance()
	_pad.queue_redraw()


func _touch_up(index: int) -> void:
	if index == _stick_index:
		_stick_index = -1
		_apply_stick(Vector2.ZERO)
	for id: String in _pressed.keys():
		if _pressed[id] == index:
			_pressed.erase(id)
			if id == "fire" and _world:
				var w: WeaponController = _world.player.weapons
				if not _fire_dragged:
					w.fire()     # a tap: auto-aim shot
				w.set_aim_stick(Vector2.ZERO)
			if id in ["handbrake", "boost"]:
				Input.action_release(id)
			if id == "weapon" and _world:
				var wc: WeaponController = _world.player.weapons
				if wc.wheel_open:
					wc.close_wheel(true)
				else:
					wc.next_weapon()
	_cam_touches.erase(index)
	_pinch_dist = _pinch_distance()
	_pad.queue_redraw()


func _touch_move(index: int, pos: Vector2, rel: Vector2) -> void:
	if _pressed.get("fire", -1) == index and _world:
		# Drag the FIRE button to aim; far enough out, it shoots.
		var v := (pos - _fire_origin) / 90.0
		if v.length() > 0.25:
			_fire_dragged = true
		_world.player.weapons.set_aim_stick(v.limit_length(1.0) if _fire_dragged else Vector2.ZERO)
		return
	if index == _stick_index:
		_stick_pos = pos
		var v := (pos - _stick_origin) / STICK_RADIUS
		_apply_stick(v.limit_length(1.0))
		_pad.queue_redraw()
	elif _cam_touches.has(index):
		_cam_touches[index] = pos
		var rig: IsoCameraRig = _world.camera_rig if _world else null
		if rig == null:
			return
		if _cam_touches.size() == 1:
			rig.orbit(rel)
		elif _cam_touches.size() >= 2:
			var dist := _pinch_distance()
			if _pinch_dist > 0.0 and dist > 0.0:
				rig.zoom_by(_pinch_dist / dist)
			_pinch_dist = dist


func _pinch_distance() -> float:
	if _cam_touches.size() < 2:
		return 0.0
	var pts: Array = _cam_touches.values()
	return (pts[0] as Vector2).distance_to(pts[1])


## Feed the stick into the same actions the keyboard uses.
func _apply_stick(v: Vector2) -> void:
	_set_strength("move_left", maxf(0.0, -v.x))
	_set_strength("move_right", maxf(0.0, v.x))
	_set_strength("move_forward", maxf(0.0, -v.y))
	_set_strength("move_back", maxf(0.0, v.y))
	if v.length() > 0.92:
		Input.action_press("sprint")
	else:
		Input.action_release("sprint")


func _set_strength(action: String, strength: float) -> void:
	if strength > 0.05:
		Input.action_press(action, strength)
	else:
		Input.action_release(action)


func _fire(id: String) -> void:
	if _world == null:
		return
	var hc: HackController = _world.player.hack
	var rig: IsoCameraRig = _world.camera_rig
	match id:
		"hack":
			hc.try_hack(0)
		"alt":
			hc.try_hack(1)
		"next":
			hc.next_target()
		"rot_l":
			rig.rotate_step(-1)
		"rot_r":
			rig.rotate_step(1)
		"scan":
			_world.scanner.toggle()
		"upgrade":
			_world.scanner.try_upgrade()
		"floor_up":
			_world.inside.change_floor(1)
		"floor_down":
			_world.inside.change_floor(-1)
		"use":
			_world.inside.try_use()
		"crouch":
			_world.player.crouch_or_cover()
		"target":
			_world.player.weapons.cycle_target()
		"gadget":
			_world.player.weapons.next_gadget()
		"focus":
			_world.player.toggle_focus()


func _process(_delta: float) -> void:
	# Hold WPN for the weapon wheel.
	if _wpn_down >= 0 and _pressed.has("weapon") and Time.get_ticks_msec() - _wpn_down > 300 and _world:
		var wc: WeaponController = _world.player.weapons
		if not wc.wheel_open:
			wc.open_wheel()
	if not _pressed.has("weapon"):
		_wpn_down = -1
	if visible:
		_pad.queue_redraw()


func _on_draw() -> void:
	var ink := Color(0.1, 0.06, 0.14, 0.55)
	var hack_col := StyleKit.color("hack")
	# Thumbstick.
	if _stick_index != -1:
		_pad.draw_circle(_stick_origin, STICK_RADIUS, ink)
		_pad.draw_arc(_stick_origin, STICK_RADIUS, 0, TAU, 48, hack_col, 3.0)
		var knob := _stick_origin + (_stick_pos - _stick_origin).limit_length(STICK_RADIUS)
		_pad.draw_circle(knob, KNOB_RADIUS, Color(hack_col, 0.85))
	else:
		var home := Vector2(190, _size().y - 190)
		_pad.draw_arc(home, STICK_RADIUS, 0, TAU, 48, Color(hack_col, 0.35), 3.0)
		_draw_text(home, "MOVE", Color(1, 1, 1, 0.5), 22)

	# Buttons, labelled with the current target's hacks.
	var labels := PackedStringArray()
	if _world and _world.player:
		labels = _world.player.hack.action_labels()
	var buttons := _buttons()
	for id: String in buttons:
		var b: Array = buttons[id]
		var centre: Vector2 = b[0]
		var radius: float = b[1]
		var enabled := true
		var text := ""
		match id:
			"hack":
				text = labels[0] if labels.size() > 0 else "HACK"
				enabled = labels.size() > 0
			"alt":
				text = labels[1] if labels.size() > 1 else "ALT"
				enabled = labels.size() > 1
			"next":
				text = "NEXT"
			"rot_l":
				text = "<"
			"rot_r":
				text = ">"
			"scan":
				text = "SCAN"
			"upgrade":
				text = "L%d" % (_world.scanner.level() + 1)
			"floor_up":
				text = "UP"
			"floor_down":
				text = "DN"
			"use":
				text = "USE"
			"fire":
				text = "FIRE"
			"weapon":
				text = "WPN"
			"crouch":
				text = "COVER" if _world and _world.player.in_cover else "CROUCH"
			"handbrake":
				text = "BRAKE"
			"target":
				text = "TGT"
			"gadget":
				text = "GDG"
			"focus":
				text = "FOCUS"
			"boost":
				text = "BOOST"
		var lit: bool = _pressed.has(id) or (id == "scan" and _world != null and _world.scanner.is_open) 			or (id == "focus" and _world != null and _world.player.focus_on)
		var fill := Color(hack_col, 0.75) if lit else ink
		_pad.draw_circle(centre, radius, fill)
		_pad.draw_arc(centre, radius, 0, TAU, 40, Color(hack_col, 1.0 if enabled else 0.3), 4.0)
		_draw_text(centre, text, Color(1, 1, 1, 1.0 if enabled else 0.4), 20 if text.length() > 6 else 28,
			radius * 1.9)


## Centred label; long labels wrap onto two lines to fit inside a button.
func _draw_text(centre: Vector2, text: String, col: Color, size: int, max_width := 300.0) -> void:
	var lines := [text]
	if _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > max_width and text.contains(" "):
		var mid := text.length() / 2
		var cut := text.rfind(" ", mid)
		if cut <= 0:
			cut = text.find(" ")
		lines = [text.substr(0, cut), text.substr(cut + 1)]
	for i in lines.size():
		var line: String = lines[i]
		var w := _font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
		var y := size * 0.35 + (i - (lines.size() - 1) * 0.5) * size * 1.1
		var at := centre + Vector2(-w * 0.5, y)
		_pad.draw_string_outline(_font, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1, size, 6, Color(0.1, 0.06, 0.14))
		_pad.draw_string(_font, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
