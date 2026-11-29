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
var _hit_flash := 0.0

## Simple drawn silhouettes for the weapon panel and wheel (unit box -1..1).
const ICONS := {
	"baton": [Vector2(-0.9, 0.12), Vector2(0.9, 0.12), Vector2(0.9, -0.12), Vector2(-0.9, -0.12)],
	"taser": [Vector2(-0.8, -0.3), Vector2(0.5, -0.3), Vector2(0.5, 0.0), Vector2(-0.2, 0.0), Vector2(-0.4, 0.6), Vector2(-0.8, 0.6)],
	"paint": [Vector2(-0.8, -0.35), Vector2(0.8, -0.35), Vector2(0.8, 0.05), Vector2(-0.3, 0.05), Vector2(-0.5, 0.65), Vector2(-0.8, 0.65)],
	"emp": [Vector2(0, -0.7), Vector2(0.6, -0.35), Vector2(0.6, 0.35), Vector2(0, 0.7), Vector2(-0.6, 0.35), Vector2(-0.6, -0.35)],
	"pistol": [Vector2(-0.6, -0.35), Vector2(0.7, -0.35), Vector2(0.7, 0.0), Vector2(-0.1, 0.0), Vector2(-0.3, 0.6), Vector2(-0.6, 0.6)],
	"smg": [Vector2(-0.9, -0.3), Vector2(0.9, -0.3), Vector2(0.9, 0.05), Vector2(0.1, 0.05), Vector2(0.1, 0.65), Vector2(-0.15, 0.65), Vector2(-0.2, 0.05), Vector2(-0.9, 0.2)],
	"shotgun": [Vector2(-1.0, -0.25), Vector2(1.0, -0.25), Vector2(1.0, -0.02), Vector2(-0.4, -0.02), Vector2(-0.7, 0.45), Vector2(-1.0, 0.45)],
	"grenade": [Vector2(0, -0.75), Vector2(0.25, -0.55), Vector2(0.55, -0.1), Vector2(0.55, 0.4), Vector2(0.2, 0.7), Vector2(-0.2, 0.7), Vector2(-0.55, 0.4), Vector2(-0.55, -0.1), Vector2(-0.25, -0.55)],
}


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
		_tips = ["WASD move, Shift sprint. F / G hack, T next hack target.",
			"X opens the scanner (U upgrades it). Q / E or right-drag turns the view.",
			"Left-click shoots where the mouse points. 1-7 picks a weapon.",
			"Right-click aims, R reloads. Space crouches, or takes cover by a car or wall.",
			"Mouse wheel switches weapon; hold Z for the weapon wheel. Shift+wheel zooms.",
			"L switches to lock-on aiming: Tab cycles targets. 8 throws grenades.",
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
		world.player.weapons.hit_confirmed.connect(func(): _hit_flash = 0.15)
		set_weapon(world.player.weapons.label())
	if not _touch:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN   # we draw our own crosshair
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


## The weapon panel is drawn (see _draw_weapon_panel); the old text line
## is kept empty.
func set_weapon(_text: String) -> void:
	_weapon.text = ""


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

	_hit_flash = maxf(0.0, _hit_flash - delta)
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
	_draw_weapon_panel()
	_draw_crosshair()
	_draw_wheel()


func _weapons() -> WeaponController:
	return _world.player.weapons if _world and _world.player else null


func _icon(name: String, centre: Vector2, scale: float, col: Color) -> void:
	var pts := PackedVector2Array()
	for p: Vector2 in ICONS.get(name, ICONS.pistol):
		pts.append(centre + p * scale)
	_draw.draw_colored_polygon(pts, col)
	pts.append(pts[0])
	_draw.draw_polyline(pts, INK, 3.0)


## Bottom right (top centre-right on phones): icon, name, mag / reserve,
## and a reload bar.
func _draw_weapon_panel() -> void:
	var w := _weapons()
	if w == null:
		return
	if _world.player.vehicle:
		_draw_speedo(_world.player.vehicle)
		return
	var size := _draw.get_rect().size
	var box := Rect2(size.x - 330, size.y - 130, 300, 100) if not _touch else Rect2(size.x * 0.5 - 150, 150, 300, 90)
	_draw.draw_rect(box, Color(0, 0, 0, 0.6))
	_draw.draw_rect(box, Color(1, 1, 1, 0.25), false, 2.0)
	_icon(w.current, box.position + Vector2(55, box.size.y * 0.5), 34.0, STAR_WHITE)
	var font := ThemeDB.fallback_font
	var info: Dictionary = w.WEAPONS[w.current]
	_draw.draw_string(font, box.position + Vector2(105, 36), info.label.to_upper(), HORIZONTAL_ALIGNMENT_LEFT, -1, 22, STAR_WHITE)
	var ammo_text := "--" if w.mag[w.current] < 0 else "%d  / %d" % [w.mag[w.current], w.reserve[w.current]]
	var low: bool = w.mag[w.current] >= 0 and w.mag[w.current] <= int(info.mag * 0.25)
	_draw.draw_string(font, box.position + Vector2(105, 74), ammo_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 30,
		StyleKit.color("heat") if low else MONEY_GREEN)
	var mode := "LOCK-ON  [Tab]" if w.aim_mode == "lock" else "CURSOR"
	if _touch and w.aim_mode == "lock":
		mode = "LOCK-ON"
	_draw.draw_string(font, box.position + Vector2(105, box.size.y - 6), "aim: " + mode, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color(1, 1, 1, 0.55))
	if w.reloading > 0.0:
		var bar := Rect2(box.position + Vector2(105, 84), Vector2(180 * w.reload_progress(), 6))
		_draw.draw_rect(bar, StyleKit.color("hack"))
		_draw.draw_string(font, box.position + Vector2(200, 74), "RELOADING", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, StyleKit.color("hack"))


## Driving: speed in mph and the boost bar where the weapon panel goes.
func _draw_speedo(car: Node3D) -> void:
	var size := _draw.get_rect().size
	var box := Rect2(size.x - 330, size.y - 130, 300, 100) if not _touch else Rect2(size.x * 0.5 - 150, 150, 300, 90)
	_draw.draw_rect(box, Color(0, 0, 0, 0.6))
	_draw.draw_rect(box, Color(1, 1, 1, 0.25), false, 2.0)
	var font := ThemeDB.fallback_font
	var mph := int(round(absf(car.vel.length()) * 2.237))
	_draw.draw_string(font, box.position + Vector2(20, 62), "%d" % mph, HORIZONTAL_ALIGNMENT_LEFT, -1, 50, STAR_WHITE)
	_draw.draw_string(font, box.position + Vector2(110, 62), "MPH", HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color(1, 1, 1, 0.6))
	var charge: float = car.boost_charge()
	var bar := Rect2(box.position + Vector2(170, 44), Vector2(110, 12))
	_draw.draw_rect(bar, Color(1, 1, 1, 0.15))
	_draw.draw_rect(Rect2(bar.position, Vector2(bar.size.x * charge, bar.size.y)),
		Color("ff8c42") if car.boosting() else StyleKit.color("hack"))
	_draw.draw_string(font, bar.position + Vector2(0, -6), "BOOST", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, Color(1, 1, 1, 0.7))


## Crosshair at the mouse: the gap shows the current spread; it flashes red
## on a hit. On phones it sits over the auto-aim / stick target.
func _draw_crosshair() -> void:
	var w := _weapons()
	if w == null or _world.player.vehicle or w.wheel_open:
		return
	var cam := get_viewport().get_camera_3d()
	if w.aim_mode == "lock":
		_draw_lock(w, cam)
		return
	var at: Vector2
	if _touch:
		if not w.is_armed() or cam == null:
			return
		at = cam.unproject_position(w.aim_point)
	else:
		at = get_viewport().get_mouse_position()
	var dist := 10.0
	if cam:
		var player_px := cam.unproject_position(_world.player.global_position + Vector3.UP)
		dist = maxf(player_px.distance_to(at), 40.0)
	var gap := 6.0 + tan(deg_to_rad(w.spread_now())) * dist
	var col := StyleKit.color("heat") if _hit_flash > 0.0 else STAR_WHITE
	for d: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		_draw.draw_line(at + d * gap, at + d * (gap + 12.0), INK, 5.0)
		_draw.draw_line(at + d * gap, at + d * (gap + 12.0), col, 2.5)
	_draw.draw_circle(at, 2.5, col)
	if _hit_flash > 0.0:
		for d: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			_draw.draw_line(at + d * 6.0, at + d * 13.0, col, 3.0)


## Lock-on: red corner brackets round the locked target, small grey ones
## round the next few you could Tab to.
func _draw_lock(w: WeaponController, cam: Camera3D) -> void:
	if cam == null:
		return
	var others := w.lock_candidates().slice(0, 4)
	for d: Damageable in others:
		if d == w.lock_target:
			continue
		var p := cam.unproject_position(d.global_position)
		_brackets(p, 14.0, Color(1, 1, 1, 0.35), 2.0)
	if w.has_lock():
		var p2 := cam.unproject_position(w.lock_target.global_position)
		var pulse := 1.0 + 0.12 * sin(Time.get_ticks_msec() / 120.0)
		var col := StyleKit.color("heat") if _hit_flash <= 0.0 else STAR_WHITE
		_brackets(p2, 24.0 * pulse, INK, 6.0)
		_brackets(p2, 24.0 * pulse, col, 3.0)


func _brackets(c: Vector2, r: float, col: Color, width: float) -> void:
	var k := r * 0.45
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			var corner := c + Vector2(sx, sy) * r
			_draw.draw_line(corner, corner - Vector2(sx * k, 0), col, width)
			_draw.draw_line(corner, corner - Vector2(0, sy * k), col, width)


## Radial weapon wheel (hold Z / hold WPN). Point at a slice to pick.
func _draw_wheel() -> void:
	var w := _weapons()
	if w == null or not w.wheel_open:
		return
	var size := _draw.get_rect().size
	var centre := size * 0.5
	var r_out := 230.0 if not _touch else 170.0
	var r_in := 80.0
	var n := w.owned.size()
	# Pick the slice under the pointer (desktop) or the move stick (touch).
	var pointer := get_viewport().get_mouse_position() - centre
	if _touch:
		var v := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		pointer = v * 100.0
	if pointer.length() > 30.0:
		var ang := fposmod(pointer.angle() + PI * 0.5 + PI / n, TAU)
		w.hover_wheel(w.owned[int(ang / TAU * n) % n])
	_draw.draw_circle(centre, r_out + 8.0, Color(0, 0, 0, 0.55))
	var font := ThemeDB.fallback_font
	for i in n:
		var name: String = w.owned[i]
		var a0 := -PI * 0.5 + (i - 0.5) * TAU / n
		var a1 := a0 + TAU / n
		var pts := PackedVector2Array()
		for k in 9:
			var a := lerpf(a0, a1, k / 8.0)
			pts.append(centre + Vector2(cos(a), sin(a)) * r_out)
		for k in 9:
			var a := lerpf(a1, a0, k / 8.0)
			pts.append(centre + Vector2(cos(a), sin(a)) * r_in)
		var picked := name == w.wheel_choice
		_draw.draw_colored_polygon(pts, Color(StyleKit.color("hack"), 0.55) if picked else Color(0.1, 0.1, 0.14, 0.85))
		var mid := (a0 + a1) * 0.5
		var c := centre + Vector2(cos(mid), sin(mid)) * (r_in + r_out) * 0.5
		_icon(name, c + Vector2(0, -8), 22.0, STAR_WHITE)
		var count := "" if w.mag[name] < 0 else str(w.mag[name] + w.reserve[name])
		_draw.draw_string(font, c + Vector2(-20, 32), count, HORIZONTAL_ALIGNMENT_CENTER, 40, 16, MONEY_GREEN)
	var label: String = w.WEAPONS[w.wheel_choice].label.to_upper()
	_draw.draw_string(font, centre + Vector2(-70, 8), label, HORIZONTAL_ALIGNMENT_CENTER, 140, 20, STAR_WHITE)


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
