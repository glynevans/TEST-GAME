extends CanvasLayer
## GTA-style HUD, drawn in code (no textures, light for the web):
##   top right     money counter, wanted stars, weapon + ammo, scanner chip
##   bottom left   round radar that turns with the camera (top left on phones)
##   top left      help box: what you can do right here, and first-time tips
##   bottom centre subtitles for what just happened

const MONEY_GREEN := Color("6ee36e")
const STAR_WHITE := Color("f4f4f4")
const INK := Color(0.05, 0.03, 0.08)
const RADAR_RANGE := 70.0
const SUBTITLE_TIME := 3.5

var _world: Node
var _session: Session
var _touch := false
var _draw: Control
var _money: Label
var _money_pop: Label
var _weapon: Label
var _scan: Label
var _help_panel: PanelContainer
var _help: Label
var _subtitle: Label
var _subtitles: Array = []       # [text, time_left]
var _tips: Array[String] = []
var _tip_left := 0.0
var _shown_money := 0.0
var _pop_left := 0.0
var _star_flash := 0.0
var _last_heat := 0.0
var _road_points: PackedVector2Array


func _ready() -> void:
	layer = 4
	_touch = Controls.is_touch_device()
	_draw = Control.new()
	_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw.draw.connect(_on_draw)
	add_child(_draw)

	_money = _label(44, MONEY_GREEN, 12)
	_money_pop = _label(30, MONEY_GREEN, 10)
	_weapon = _label(24, STAR_WHITE, 8)
	_scan = _label(22, StyleKit.color("hack"), 8)
	for l: Label in [_money, _money_pop, _weapon, _scan]:
		_corner(l)
	_money.offset_top = 14
	_money_pop.offset_top = 62
	_weapon.offset_top = 150
	_scan.offset_top = 182

	_help_panel = PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0, 0, 0, 0.72)
	style.set_corner_radius_all(6)
	style.content_margin_left = 16
	style.content_margin_right = 16
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	_help_panel.add_theme_stylebox_override("panel", style)
	_help_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_help_panel.position = Vector2(24, 210 if _touch else 20)
	_help = _label(21, STAR_WHITE, 0)
	_help.custom_minimum_size = Vector2(360, 0)
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.get_parent().remove_child(_help)
	_help_panel.add_child(_help)
	add_child(_help_panel)

	_subtitle = _label(26, STAR_WHITE, 10)
	_subtitle.anchor_left = 0.5
	_subtitle.anchor_right = 0.5
	_subtitle.anchor_top = 1.0
	_subtitle.anchor_bottom = 1.0
	_subtitle.offset_left = -520
	_subtitle.offset_right = 520
	_subtitle.offset_top = -150 if not _touch else -230
	_subtitle.offset_bottom = -60
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM

	if _touch:
		_tips = ["Hold the left side to move. Tap HACK near anything glowing.",
			"SCAN shows what's hackable. Upgrade it to see inside buildings.",
			"Walk up to a car and tap USE to take it."]
	else:
		_tips = ["WASD move, Shift sprint. F / G hack, Tab next target.",
			"X opens the scanner (U upgrades it). Q / E or right-drag turns the view.",
			"Left-click shoots where the mouse points. 1-7 or Z switches weapon.",
			"C: steal a car, go into a building, get out."]


func _label(size: int, colour: Color, outline: int) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", colour)
	l.add_theme_color_override("font_outline_color", INK)
	l.add_theme_constant_override("outline_size", outline)
	add_child(l)
	return l


## Anchor a label to the top right (top centre on phones, where the right
## side belongs to the touch buttons).
func _corner(l: Label) -> void:
	if _touch:
		l.anchor_left = 0.5
		l.anchor_right = 0.5
		l.offset_left = -260
		l.offset_right = 260
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		l.anchor_left = 1.0
		l.anchor_right = 1.0
		l.offset_left = -480
		l.offset_right = -28
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func bind(world: Node) -> void:
	_world = world
	_session = world.session
	_shown_money = _session.money
	_session.message.connect(push_message)
	if world.player and world.player.hack:
		world.player.hack.hack_performed.connect(push_message)
	if world.player and world.player.weapons:
		world.player.weapons.changed.connect(set_weapon)
		set_weapon(world.player.weapons.label())
	# Pre-sample the road loop for the radar.
	var n := 96
	for i in n:
		var p: Vector3 = world.loop_sample(world.loop_length() * i / n)[0]
		_road_points.append(Vector2(p.x, p.z))


func push_message(text: String) -> void:
	if text.begins_with("+£"):
		_money_pop.text = text.split(" ")[0]
		_pop_left = 2.0
		return
	_subtitles.append([text, SUBTITLE_TIME])
	while _subtitles.size() > 2:
		_subtitles.pop_front()


## Called by the weapon system (3d): name and ammo, or "" to hide.
func set_weapon(text: String) -> void:
	_weapon.text = text


func _process(delta: float) -> void:
	if _session == null:
		return
	# Money counts up GTA-style, padded to 8 digits.
	_shown_money = move_toward(_shown_money, _session.money, maxf(40.0, absf(_session.money - _shown_money) * 4.0) * delta)
	_money.text = "£%08d" % int(round(_shown_money))
	_pop_left -= delta
	_money_pop.visible = _pop_left > 0.0

	if _session.heat > _last_heat + 0.01:
		_star_flash = 2.0
	_last_heat = _session.heat
	_star_flash = maxf(0.0, _star_flash - delta)

	var sc: Scanner = _world.scanner if _world else null
	if sc:
		var t := ("SCANNING  L%d" % sc.level()) if sc.is_open else ("scanner L%d" % sc.level())
		if sc.is_open and sc.level() >= 3:
			t += "  floor %d" % sc.floor_index
		var cost := sc.next_upgrade_cost()
		if cost > 0 and sc.is_open:
			t += "   [U] L%d £%d" % [sc.level() + 1, cost] if not _touch else "   L%d £%d" % [sc.level() + 1, cost]
		_scan.text = t

	# Subtitles.
	for s in _subtitles:
		s[1] -= delta
	_subtitles = _subtitles.filter(func(s): return s[1] > 0.0)
	var lines := PackedStringArray()
	for s in _subtitles:
		lines.append(s[0])
	_subtitle.text = "\n".join(lines)

	_update_help(delta)
	_draw.queue_redraw()


func _update_help(delta: float) -> void:
	var prompt := ""
	if _world and _world.inside:
		var p: String = _world.inside.use_prompt()
		if p != "":
			prompt = ("Tap USE to " if _touch else "Press C to ") + p.to_lower()
			if p == "Locked":
				prompt = "Locked. Hack the door, or pop a window latch."
	if prompt != "":
		_help.text = prompt
		_help_panel.visible = true
		return
	if not _tips.is_empty():
		_tip_left -= delta
		if _tip_left <= 0.0:
			_tip_left = 6.0
			_help.text = _tips.pop_front()
		_help_panel.visible = true
		return
	_tip_left -= delta
	_help_panel.visible = _tip_left > 0.0


# --- drawing: stars and radar --------------------------------------------------

func _on_draw() -> void:
	if _session == null:
		return
	_draw_stars()
	_draw_radar()


func _star_points(centre: Vector2, r_out: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var r := r_out if i % 2 == 0 else r_out * 0.45
		var a := -PI * 0.5 + i * PI / 5.0
		pts.append(centre + Vector2(cos(a), sin(a)) * r)
	return pts


func _draw_stars() -> void:
	var size := _draw.get_rect().size
	var r := 17.0
	var gap := 40.0
	var right := size.x - 46.0 if not _touch else size.x * 0.5 + gap * 2.0
	var y := 120.0
	var stars := _session.stars()
	var flash_on := _star_flash > 0.0 and fmod(_star_flash, 0.4) < 0.2
	for i in 5:
		var c := Vector2(right - (4 - i) * gap, y)
		var pts := _star_points(c, r)
		var outline := pts.duplicate()
		outline.append(pts[0])
		if i < stars:
			_draw.draw_colored_polygon(pts, StyleKit.color("heat") if flash_on else STAR_WHITE)
		else:
			_draw.draw_colored_polygon(pts, Color(0, 0, 0, 0.35))
		_draw.draw_polyline(outline, INK, 3.0, true)


func _radar_centre() -> Vector2:
	var size := _draw.get_rect().size
	var radius := _radar_radius()
	return Vector2(30 + radius, 30 + radius) if _touch else Vector2(36 + radius, size.y - 36 - radius)


func _radar_radius() -> float:
	return 80.0 if _touch else 110.0


## World xz -> radar pixel, rotated so "up" is the camera's forward.
func _to_radar(world_xz: Vector2, me: Vector2, yaw: float, centre: Vector2, scale: float) -> Vector2:
	var d := (world_xz - me).rotated(yaw)
	return centre + d * scale


func _draw_radar() -> void:
	if _world == null or _world.player == null:
		return
	var centre := _radar_centre()
	var radius := _radar_radius()
	var scale := radius / RADAR_RANGE
	var p: Vector3 = _world.player.global_position
	var me := Vector2(p.x, p.z)
	var yaw: float = _world.camera_rig.yaw if _world.camera_rig else 0.0

	_draw.draw_circle(centre, radius + 5.0, INK)
	_draw.draw_circle(centre, radius, Color(0.12, 0.16, 0.2, 0.86))

	var inside_circle := func(v: Vector2) -> bool: return v.distance_to(centre) < radius - 2.0
	# Buildings.
	for b: BuildingData in _world.buildings:
		var o := Vector2(b.lot.origin.x, b.lot.origin.z)
		if o.distance_to(me) > RADAR_RANGE + 12.0:
			continue
		var corners := PackedVector2Array()
		for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var w: Vector3 = b.lot * Vector3(s.x * b.width * 0.5, 0, s.y * b.depth * 0.5)
			corners.append(_to_radar(Vector2(w.x, w.z), me, yaw, centre, scale))
		if Array(corners).all(inside_circle):
			_draw.draw_colored_polygon(corners, Color(0.32, 0.36, 0.44, 0.9))
	# Roads.
	var prev := Vector2.INF
	for i in _road_points.size() + 1:
		var q := _to_radar(_road_points[i % _road_points.size()], me, yaw, centre, scale)
		if prev != Vector2.INF and inside_circle.call(q) and inside_circle.call(prev):
			_draw.draw_line(prev, q, Color(0.85, 0.85, 0.9), 10.0 * scale * 2.0)
		prev = q
	# Blips.
	_blips("cars", Color(0.9, 0.9, 0.9), 3.0, me, yaw, centre, scale, inside_circle)
	_blips("atms", MONEY_GREEN, 5.0, me, yaw, centre, scale, inside_circle)
	_blips("junctions", Color("ffd23f"), 5.0, me, yaw, centre, scale, inside_circle)
	if _world.get("_alarms"):
		for idx: int in _world._alarms:
			var b: BuildingData = _world.buildings[idx]
			var q := _to_radar(Vector2(b.lot.origin.x, b.lot.origin.z), me, yaw, centre, scale)
			if inside_circle.call(q) and fmod(Time.get_ticks_msec() / 1000.0, 0.5) < 0.3:
				_draw.draw_circle(q, 8.0, StyleKit.color("heat"))
	# You: an arrow pointing the way you face (relative to the camera).
	var facing := 0.0
	var vis = _world.player.get("_visual")
	if _world.player.vehicle:
		var f: Vector3 = _world.player.vehicle.forward()
		facing = atan2(f.x, -f.z)
	elif vis:
		facing = -vis.rotation.y
	var a := facing + yaw
	var tip := centre + Vector2(sin(a), -cos(a)) * 11.0
	var l := centre + Vector2(sin(a + 2.5), -cos(a + 2.5)) * 8.0
	var r := centre + Vector2(sin(a - 2.5), -cos(a - 2.5)) * 8.0
	_draw.draw_colored_polygon(PackedVector2Array([tip, l, centre, r]), STAR_WHITE)
	_draw.draw_polyline(PackedVector2Array([tip, l, centre, r, tip]), INK, 2.0)
	# Ring.
	_draw.draw_arc(centre, radius + 2.0, 0, TAU, 64, Color(1, 1, 1, 0.5), 3.0)


func _blips(group: String, colour: Color, size: float, me: Vector2, yaw: float,
		centre: Vector2, scale: float, inside_circle: Callable) -> void:
	for n in get_tree().get_nodes_in_group(group):
		if n == _world.player.vehicle:
			continue
		var g: Vector3 = (n as Node3D).global_position
		var q := _to_radar(Vector2(g.x, g.z), me, yaw, centre, scale)
		if inside_circle.call(q):
			_draw.draw_circle(q, size + 1.5, INK)
			_draw.draw_circle(q, size, colour)
