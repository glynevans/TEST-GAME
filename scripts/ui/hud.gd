extends CanvasLayer
## Crime-sandbox HUD, drawn in code (vector shapes, no textures: light for
## the web):
##   bottom left   rectangular GPS minimap (turns with the camera) with
##                 mission blips; under it health / armour / Focus bars
##   top right     cash counter, five wanted stars, weapon icon, ammo
##   centre right  8-slice weapon wheel with stat bars (hold Z / WPN)
##   bottom right  street and district name when you arrive somewhere new
##   top left      help box: what you can do right here, first-time tips
##   bottom centre subtitles for what just happened
## On phones the minimap moves top left and cash / ammo go top centre,
## leaving the right side to the touch buttons.

const MONEY_GREEN := Color("6ee36e")
const STAR_WHITE := Color("f4f4f4")
const GOLD := Color("ffcf4a")
const HEALTH_GREEN := Color("5ed16a")
const ARMOUR_BLUE := Color("4aa3ff")
const FOCUS_YELLOW := Color("ffd23f")
const INK := Color(0.05, 0.03, 0.08)
const MAP_BG := Color(0.07, 0.09, 0.13, 0.88)
const RADAR_RANGE := 60.0       # metres from you to the top of the map
const SUBTITLE_TIME := 3.5
const PLACE_TIME := 6.0

var _world: Node
var _session: Session
var _touch := false
var _draw: Control
var _money: Label
var _money_pop: Label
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
var _roads: Array = []          # [PackedVector2Array xz, width] per street
var _hit_flash := 0.0
var _hurt_flash := 0.0
## Bold slanted display face for cash and ammo, sharp caps for place names.
var _bold: FontVariation
var _caps: FontVariation
var place := ["", ""]            # [street, district] shown bottom right
var _place_left := 0.0
var _place_check := 0.0

## Simple drawn silhouettes (unit box -1..1, pointing right).
const ICONS := {
	"baton": [Vector2(-0.9, 0.12), Vector2(0.9, 0.12), Vector2(0.9, -0.12), Vector2(-0.9, -0.12)],
	"taser": [Vector2(-0.8, -0.3), Vector2(0.5, -0.3), Vector2(0.5, 0.0), Vector2(-0.2, 0.0), Vector2(-0.4, 0.6), Vector2(-0.8, 0.6)],
	"paint": [Vector2(-0.8, -0.35), Vector2(0.8, -0.35), Vector2(0.8, 0.05), Vector2(-0.3, 0.05), Vector2(-0.5, 0.65), Vector2(-0.8, 0.65)],
	"emp": [Vector2(0, -0.7), Vector2(0.6, -0.35), Vector2(0.6, 0.35), Vector2(0, 0.7), Vector2(-0.6, 0.35), Vector2(-0.6, -0.35)],
	"pistol": [Vector2(-0.6, -0.35), Vector2(0.7, -0.35), Vector2(0.7, 0.0), Vector2(-0.1, 0.0), Vector2(-0.3, 0.6), Vector2(-0.6, 0.6)],
	"smg": [Vector2(-0.9, -0.3), Vector2(0.9, -0.3), Vector2(0.9, 0.05), Vector2(0.1, 0.05), Vector2(0.1, 0.65), Vector2(-0.15, 0.65), Vector2(-0.2, 0.05), Vector2(-0.9, 0.2)],
	"rifle": [Vector2(-1.0, -0.25), Vector2(0.55, -0.25), Vector2(0.55, -0.12), Vector2(1.0, -0.12), Vector2(1.0, -0.02),
		Vector2(0.35, -0.02), Vector2(0.35, 0.05), Vector2(0.05, 0.05), Vector2(0.14, 0.6), Vector2(-0.06, 0.62),
		Vector2(-0.12, 0.05), Vector2(-0.35, 0.05), Vector2(-0.42, 0.45), Vector2(-0.58, 0.45), Vector2(-0.55, 0.05), Vector2(-1.0, 0.22)],
	"shotgun": [Vector2(-1.0, -0.25), Vector2(1.0, -0.25), Vector2(1.0, -0.02), Vector2(-0.4, -0.02), Vector2(-0.7, 0.45), Vector2(-1.0, 0.45)],
	"sniper": [Vector2(-1.0, -0.12), Vector2(-0.3, -0.12), Vector2(-0.3, -0.35), Vector2(0.25, -0.35), Vector2(0.25, -0.12),
		Vector2(0.4, -0.12), Vector2(1.05, -0.08), Vector2(1.05, 0.0), Vector2(0.4, 0.02), Vector2(-0.2, 0.02),
		Vector2(-0.3, 0.4), Vector2(-0.45, 0.4), Vector2(-0.42, 0.02), Vector2(-1.0, 0.2)],
	"rpg": [Vector2(-1.0, -0.12), Vector2(0.45, -0.12), Vector2(0.55, -0.28), Vector2(0.85, -0.2), Vector2(1.05, 0.0),
		Vector2(0.85, 0.2), Vector2(0.55, 0.28), Vector2(0.45, 0.12), Vector2(0.0, 0.12), Vector2(-0.05, 0.5),
		Vector2(-0.2, 0.5), Vector2(-0.2, 0.12), Vector2(-1.0, 0.12)],
	"grenade": [Vector2(0, -0.75), Vector2(0.25, -0.55), Vector2(0.55, -0.1), Vector2(0.55, 0.4), Vector2(0.2, 0.7), Vector2(-0.2, 0.7), Vector2(-0.55, 0.4), Vector2(-0.55, -0.1), Vector2(-0.25, -0.55)],
}


func _ready() -> void:
	layer = 4
	_touch = Controls.is_touch_device()
	_bold = FontVariation.new()
	_bold.base_font = ThemeDB.fallback_font
	_bold.variation_embolden = 1.1
	_bold.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(0.2, 1.0), Vector2.ZERO)
	_bold.spacing_glyph = 1
	_caps = FontVariation.new()
	_caps.base_font = ThemeDB.fallback_font
	_caps.variation_embolden = 0.35
	_caps.spacing_glyph = 2

	_draw = Control.new()
	_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw.draw.connect(_on_draw)
	add_child(_draw)

	_money = _label(48, MONEY_GREEN, 14)
	_money.add_theme_font_override("font", _bold)
	_money_pop = _label(28, MONEY_GREEN, 10)
	_money_pop.add_theme_font_override("font", _bold)
	_scan = _label(18, StyleKit.color("hack"), 8)
	for l: Label in [_money, _money_pop, _scan]:
		_corner(l)
	_money.offset_top = 10
	_money_pop.offset_top = 64
	_scan.offset_top = 244 if not _touch else 228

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
	_help_panel.position = Vector2(20, 244 if _touch else 20)
	_help = _label(20, STAR_WHITE, 0)
	_help.custom_minimum_size = Vector2(340 if _touch else 360, 0)
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.get_parent().remove_child(_help)
	_help_panel.add_child(_help)
	add_child(_help_panel)

	_subtitle = _label(26, STAR_WHITE, 10)
	_subtitle.anchor_left = 0.5
	_subtitle.anchor_right = 0.5
	_subtitle.anchor_top = 1.0
	_subtitle.anchor_bottom = 1.0
	_subtitle.offset_left = -440
	_subtitle.offset_right = 440
	_subtitle.offset_top = -150 if not _touch else -230
	_subtitle.offset_bottom = -60 if not _touch else -80
	_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_subtitle.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	if _touch:
		_tips = ["Hold the left side to move. Tap HACK near anything glowing.",
			"SCAN shows what's hackable. Upgrade it to see inside buildings.",
			"Hold WPN for the weapon wheel. GDG swaps gadgets. FOCUS slows time.",
			"Walk up to a car and tap USE to take it."]
	else:
		_tips = ["WASD move, Shift sprint. F / G hack, T next hack target.",
			"X opens the scanner (U upgrades it). Q / E or right-drag turns the view.",
			"Left-click shoots where the mouse points. 1-8 picks a weapon, 9 a gadget.",
			"Right-click aims, R reloads. Space crouches, or takes cover by a car or wall.",
			"Hold Z for the weapon wheel. V: Focus, slow time while the yellow bar lasts.",
			"L switches to lock-on aiming: Tab cycles targets.",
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
		l.offset_right = -30
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func bind(world: Node) -> void:
	_world = world
	_session = world.session
	_shown_money = _session.money
	_session.message.connect(push_message)
	if world.player and world.player.hack:
		world.player.hack.hack_performed.connect(push_message)
	if world.player and world.player.weapons:
		world.player.weapons.hit_confirmed.connect(func(): _hit_flash = 0.15)
	if world.player and world.player.has_signal("hurt"):
		world.player.hurt.connect(func(_a: float): _hurt_flash = 0.5)
	if not _touch:
		Input.mouse_mode = Input.MOUSE_MODE_HIDDEN   # we draw our own crosshair
	# Every street on the map, for the minimap.
	for r: StreetMap.StreetPath in world.map.roads:
		var line := PackedVector2Array()
		for p in r.pts:
			line.append(Vector2(p.x, p.z))
		_roads.append([line, r.width])


func push_message(text: String) -> void:
	if text.begins_with("+£"):
		_money_pop.text = text.split(" ")[0]
		_pop_left = 2.0
		return
	_subtitles.append([text, SUBTITLE_TIME])
	while _subtitles.size() > 2:
		_subtitles.pop_front()


## Kept for older callers; the weapon panel is drawn.
func set_weapon(_text: String) -> void:
	pass


func _process(delta: float) -> void:
	if _session == null:
		return
	# Money counts up, padded to 8 digits.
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
		var t := ("SCANNING  L%d" % sc.level()) if sc.is_open else ("SCANNER L%d" % sc.level())
		if sc.is_open and sc.level() >= 3:
			t += "  FLOOR %d" % sc.floor_index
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

	# Where you are: a new street name fades in, then out.
	_place_check -= delta
	if _place_check <= 0.0 and _world and _world.player and _world.has_method("place_name"):
		_place_check = 0.5
		var now: Array = _world.place_name(_world.player.global_position)
		if now[0] != place[0]:
			place = now
			_place_left = PLACE_TIME
	_place_left = maxf(0.0, _place_left - delta)

	var wc := _weapons()
	_scan.visible = wc == null or not wc.wheel_open
	_hit_flash = maxf(0.0, _hit_flash - delta)
	_hurt_flash = maxf(0.0, _hurt_flash - delta)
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


# --- drawing ------------------------------------------------------------------------

func _on_draw() -> void:
	if _session == null or _draw.get_rect().size.x < 320.0:
		return      # no window (headless tests)
	_draw_hurt()
	_draw_minimap()
	_draw_status_bars()
	_draw_stars()
	_draw_weapon_panel()
	_draw_place()
	_draw_crosshair()
	_draw_wheel()


func _weapons() -> WeaponController:
	return _world.player.weapons if _world and _world.player else null


func _icon(name: String, centre: Vector2, scale: float, col: Color, outline := true) -> void:
	var pts := PackedVector2Array()
	for p: Vector2 in ICONS.get(name, ICONS.pistol):
		pts.append(centre + p * scale)
	_draw.draw_colored_polygon(pts, col)
	if outline:
		pts.append(pts[0])
		_draw.draw_polyline(pts, INK, 3.0)


## Text with a soft drop shadow.
func _text(font: Font, at: Vector2, text: String, size: int, col: Color,
		align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0, shadow := 2.0) -> void:
	_draw.draw_string(font, at + Vector2(shadow, shadow), text, align, width, size, Color(0, 0, 0, 0.6 * col.a))
	_draw.draw_string(font, at, text, align, width, size, col)


## Bold display text with a thick ink outline (cash / ammo style).
func _display(at: Vector2, text: String, size: int, col: Color, align := HORIZONTAL_ALIGNMENT_LEFT, width := -1.0) -> void:
	_draw.draw_string_outline(_bold, at, text, align, width, size, 10, INK)
	_draw.draw_string(_bold, at, text, align, width, size, col)


## Red edges for a moment after you're hit, and while health is low.
func _draw_hurt() -> void:
	var p = _world.player if _world else null
	if p == null or p.get("health") == null:
		return
	var low := clampf(1.0 - p.health / 35.0, 0.0, 1.0) * (0.6 + 0.4 * sin(Time.get_ticks_msec() / 160.0))
	var a := maxf(_hurt_flash, low * 0.5)
	if a <= 0.01:
		return
	var size := _draw.get_rect().size
	var col := Color(0.85, 0.08, 0.1, a * 0.55)
	for i in 4:
		var t := 14.0 + i * 14.0
		_draw.draw_rect(Rect2(Vector2.ZERO, size).grow(-t * 0.5), Color(col, col.a / (i + 1)), false, t)


# --- top right: cash, stars, weapon, ammo ---------------------------------------------

## Right edge (or centre on phones) of the top-right block.
func _block_x() -> float:
	var size := _draw.get_rect().size
	return size.x * 0.5 + 130.0 if _touch else size.x - 30.0


func _draw_weapon_panel() -> void:
	var w := _weapons()
	if w == null:
		return
	if _world.player.vehicle:
		_draw_speedo(_world.player.vehicle)
		return
	var right := _block_x()
	var y := 196.0 if not _touch else 180.0
	var info: Dictionary = w.WEAPONS[w.current]
	# Ammo "30 / 240": magazine big and white, reserve smaller.
	var mag: int = w.mag[w.current]
	var reserve_text := "" if mag < 0 else "/ %d" % w.reserve[w.current]
	var mag_text := "--" if mag < 0 else str(mag)
	var low: bool = mag >= 0 and mag <= int(info.mag * 0.25)
	var reserve_w := _bold.get_string_size(reserve_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 28).x
	_display(Vector2(right - reserve_w, y), reserve_text, 28, Color(1, 1, 1, 0.78))
	var mag_w := _bold.get_string_size(mag_text + " ", HORIZONTAL_ALIGNMENT_LEFT, -1, 40).x
	_display(Vector2(right - reserve_w - mag_w, y), mag_text, 40, StyleKit.color("heat") if low else STAR_WHITE)
	# Weapon silhouette to the left of the numbers.
	var icon_c := Vector2(right - reserve_w - mag_w - 62.0, y - 16.0)
	_icon(w.current, icon_c, 40.0, STAR_WHITE)
	# Name and aim mode, small, under the row.
	var mode := "LOCK-ON" if w.aim_mode == "lock" else "CURSOR"
	var tag: String = ("GADGET  " if w.is_gadget(w.current) else "") + info.label.to_upper() + "   " + mode
	_text(_caps, Vector2(right - 400, y + 30), tag, 13, Color(1, 1, 1, 0.7), HORIZONTAL_ALIGNMENT_RIGHT, 400)
	if w.reloading > 0.0:
		var bar := Rect2(Vector2(right - 180, y + 38), Vector2(180, 5))
		_draw.draw_rect(bar, Color(0, 0, 0, 0.5))
		_draw.draw_rect(Rect2(bar.position, Vector2(bar.size.x * w.reload_progress(), bar.size.y)), StyleKit.color("hack"))


func _star_points(centre: Vector2, r_out: float) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in 10:
		var r := r_out if i % 2 == 0 else r_out * 0.45
		var a := -PI * 0.5 + i * PI / 5.0
		pts.append(centre + Vector2(cos(a), sin(a)) * r)
	return pts


## Five wanted stars under the cash: lit ones white, flashing gold when the
## heat goes up.
func _draw_stars() -> void:
	var r := 16.0
	var gap := 38.0
	var right := _block_x() - r
	var y := 124.0 if not _touch else 116.0
	var stars := _session.stars()
	var flash_on := _star_flash > 0.0 and fmod(_star_flash, 0.4) < 0.2
	for i in 5:
		var c := Vector2(right - (4 - i) * gap, y)
		var pts := _star_points(c, r)
		var outline := pts.duplicate()
		outline.append(pts[0])
		if i < stars:
			_draw.draw_colored_polygon(pts, GOLD if flash_on else STAR_WHITE)
			_draw.draw_polyline(outline, INK, 3.0, true)
		else:
			_draw.draw_colored_polygon(pts, Color(0, 0, 0, 0.35))
			_draw.draw_polyline(outline, Color(GOLD, 0.45), 2.0, true)


# --- bottom right: street name, speedo ------------------------------------------------

func _draw_place() -> void:
	if place[0] == "" or _place_left <= 0.0:
		return
	var a := clampf(_place_left, 0.0, 1.0) * clampf((PLACE_TIME - _place_left) * 3.0, 0.0, 1.0)
	var size := _draw.get_rect().size
	if _touch:
		_text(_caps, Vector2(0, size.y - 46), place[0], 22, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_CENTER, size.x)
		_text(_caps, Vector2(0, size.y - 24), place[1], 13, Color(1, 1, 1, a * 0.75), HORIZONTAL_ALIGNMENT_CENTER, size.x)
		return
	var right := size.x - 36.0
	_text(_caps, Vector2(right - 600, size.y - 62), place[0], 30, Color(1, 1, 1, a), HORIZONTAL_ALIGNMENT_RIGHT, 600, 3.0)
	_text(_caps, Vector2(right - 600, size.y - 36), place[1], 16, Color(1, 1, 1, a * 0.75), HORIZONTAL_ALIGNMENT_RIGHT, 600)


## Driving: speed in mph and the boost bar, above the street name.
func _draw_speedo(car: Node3D) -> void:
	var size := _draw.get_rect().size
	var box := Rect2(size.x - 330, size.y - 220, 300, 100) if not _touch else Rect2(size.x * 0.5 - 150, 150, 300, 90)
	_draw.draw_rect(box, Color(0, 0, 0, 0.55))
	_draw.draw_rect(box, Color(1, 1, 1, 0.25), false, 2.0)
	var mph := int(round(absf(car.vel.length()) * 2.237))
	_display(box.position + Vector2(20, 66), "%d" % mph, 50, STAR_WHITE)
	_text(_caps, box.position + Vector2(112, 64), "MPH", 18, Color(1, 1, 1, 0.6))
	var charge: float = car.boost_charge()
	var bar := Rect2(box.position + Vector2(170, 46), Vector2(110, 12))
	_draw.draw_rect(bar, Color(1, 1, 1, 0.15))
	_draw.draw_rect(Rect2(bar.position, Vector2(bar.size.x * charge, bar.size.y)),
		Color("ff8c42") if car.boosting() else StyleKit.color("hack"))
	_text(_caps, bar.position + Vector2(0, -6), "BOOST", 13, Color(1, 1, 1, 0.7))


# --- bottom left: minimap and status bars ---------------------------------------------

const BAR_H := 10.0
const BAR_GAP := 6.0


func map_rect() -> Rect2:
	var size := _draw.get_rect().size
	if _touch:
		return Rect2(20, 20, 240, 140)
	var bars := 3.0 * BAR_H + 3.0 * BAR_GAP
	return Rect2(30, size.y - 30 - bars - 196, 330, 196)


## World xz -> map pixel, rotated so "up" is the camera's forward.
func _to_map(world_xz: Vector2, me: Vector2, yaw: float, centre: Vector2, scale: float) -> Vector2:
	return centre + (world_xz - me).rotated(yaw) * scale


func _draw_minimap() -> void:
	if _world == null or _world.player == null:
		return
	var rect := map_rect()
	# You sit below the middle, so you see more of what's ahead.
	var centre := rect.position + Vector2(rect.size.x * 0.5, rect.size.y * 0.62)
	var scale := rect.size.y * 0.62 / RADAR_RANGE
	var p: Vector3 = _world.player.global_position
	var me := Vector2(p.x, p.z)
	var yaw: float = _world.camera_rig.yaw if _world.camera_rig else 0.0
	var clip := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end, Vector2(rect.position.x, rect.end.y)])

	_draw.draw_rect(rect.grow(4.0), INK)
	_draw.draw_rect(rect, MAP_BG)
	# City blocks.
	var reach := RADAR_RANGE * 1.4 + 12.0
	for b: BuildingData in _world.buildings:
		var o := Vector2(b.lot.origin.x, b.lot.origin.z)
		if o.distance_to(me) > reach:
			continue
		var corners := PackedVector2Array()
		for s in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
			var wp: Vector3 = b.lot * Vector3(s.x * b.width * 0.5, 0, s.y * b.depth * 0.5)
			corners.append(_to_map(Vector2(wp.x, wp.z), me, yaw, centre, scale))
		var col := Color(0.3, 0.34, 0.44) if not b.breached else Color(0.45, 0.22, 0.2)
		for part: PackedVector2Array in Geometry2D.intersect_polygons(corners, clip):
			if part.size() >= 3 and not Geometry2D.triangulate_polygon(part).is_empty():
				_draw.draw_colored_polygon(part, col)
	# Streets: a light kerb line under a darker road.
	var parts := []
	for entry: Array in _roads:
		var road := PackedVector2Array()
		for q: Vector2 in entry[0]:
			road.append(_to_map(q, me, yaw, centre, scale))
		for part: PackedVector2Array in Geometry2D.intersect_polyline_with_polygon(road, clip):
			parts.append([part, maxf(entry[1] * scale, 2.0)])
	for e: Array in parts:
		_draw.draw_polyline(e[0], Color(0.78, 0.8, 0.86), e[1] + 3.0)
	for e: Array in parts:
		_draw.draw_polyline(e[0], Color(0.42, 0.45, 0.52), e[1])
	# Blips: cars (inside only); money, junctions and alarms stick to the
	# edge when they're off the map, GPS style.
	for n in get_tree().get_nodes_in_group("cars"):
		if n == _world.player.vehicle:
			continue
		var g: Vector3 = (n as Node3D).global_position
		var q := _to_map(Vector2(g.x, g.z), me, yaw, centre, scale)
		if rect.grow(-3.0).has_point(q):
			_draw.draw_rect(Rect2(q - Vector2(2.5, 2.5), Vector2(5, 5)), Color(0.92, 0.92, 0.95))
	for n in get_tree().get_nodes_in_group("atms"):
		var g: Vector3 = (n as Node3D).global_position
		_blip(rect, _to_map(Vector2(g.x, g.z), me, yaw, centre, scale), MONEY_GREEN, "£")
	for n in get_tree().get_nodes_in_group("junctions"):
		var g: Vector3 = (n as Node3D).global_position
		_blip(rect, _to_map(Vector2(g.x, g.z), me, yaw, centre, scale), FOCUS_YELLOW, "J")
	if _world.get("_alarms"):
		for idx: int in _world._alarms:
			var b: BuildingData = _world.buildings[idx]
			if fmod(Time.get_ticks_msec() / 1000.0, 0.5) < 0.3:
				_blip(rect, _to_map(Vector2(b.lot.origin.x, b.lot.origin.z), me, yaw, centre, scale), StyleKit.color("heat"), "!")
	# North marker on the edge.
	var north := _edge_point(rect.grow(-10.0), centre, Vector2(0, -1).rotated(yaw))
	_draw.draw_circle(north, 9.0, INK)
	_draw.draw_string(_caps, north + Vector2(-5, 5), "N", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, STAR_WHITE)
	# You: an arrow pointing the way you face.
	var facing := 0.0
	var vis = _world.player.get("_visual")
	if _world.player.vehicle:
		var f: Vector3 = _world.player.vehicle.forward()
		facing = atan2(f.x, -f.z)
	elif vis:
		facing = -vis.rotation.y
	var a := facing + yaw
	var tip := centre + Vector2(sin(a), -cos(a)) * 12.0
	var l := centre + Vector2(sin(a + 2.5), -cos(a + 2.5)) * 9.0
	var r := centre + Vector2(sin(a - 2.5), -cos(a - 2.5)) * 9.0
	_draw.draw_colored_polygon(PackedVector2Array([tip, l, centre, r]), STAR_WHITE)
	_draw.draw_polyline(PackedVector2Array([tip, l, centre, r, tip]), INK, 2.0)
	_draw.draw_rect(rect, Color(1, 1, 1, 0.35), false, 2.0)


## Where a ray from `from` along `dir` leaves `rect`.
func _edge_point(rect: Rect2, from: Vector2, dir: Vector2) -> Vector2:
	var t := INF
	if dir.x > 0.0001:
		t = minf(t, (rect.end.x - from.x) / dir.x)
	elif dir.x < -0.0001:
		t = minf(t, (rect.position.x - from.x) / dir.x)
	if dir.y > 0.0001:
		t = minf(t, (rect.end.y - from.y) / dir.y)
	elif dir.y < -0.0001:
		t = minf(t, (rect.position.y - from.y) / dir.y)
	return from + dir * t


## A mission blip: a coloured square with a letter; clamped to the map edge
## (smaller) when it's out of range.
func _blip(rect: Rect2, q: Vector2, col: Color, letter: String) -> void:
	var inner := rect.grow(-9.0)
	var half := 8.0
	if not inner.has_point(q):
		q = Vector2(clampf(q.x, inner.position.x, inner.end.x), clampf(q.y, inner.position.y, inner.end.y))
		half = 5.5
	var box := Rect2(q - Vector2(half, half), Vector2(half, half) * 2.0)
	_draw.draw_rect(box.grow(2.0), INK)
	_draw.draw_rect(box, col)
	if half > 6.0:
		_draw.draw_string(_caps, q + Vector2(-half, 5), letter, HORIZONTAL_ALIGNMENT_CENTER, half * 2.0, 12, INK)


## Three segmented bars under the map: health, armour, Focus.
func _draw_status_bars() -> void:
	var p = _world.player if _world else null
	if p == null or p.get("health") == null:
		return
	var rect := map_rect()
	var y := rect.end.y + 4.0 + BAR_GAP
	var pulse := 0.75 + 0.25 * sin(Time.get_ticks_msec() / 90.0)
	var health_col := HEALTH_GREEN if p.health > 35.0 else Color("e8503a")
	_seg_bar(Rect2(rect.position.x, y, rect.size.x, BAR_H), p.health / p.MAX_HEALTH, health_col, 10)
	y += BAR_H + BAR_GAP
	_seg_bar(Rect2(rect.position.x, y, rect.size.x, BAR_H), p.armour / p.MAX_ARMOUR, ARMOUR_BLUE, 10)
	y += BAR_H + BAR_GAP
	# Map data credit (OpenStreetMap's licence asks for it).
	_draw.draw_string(_caps, Vector2(rect.position.x, y + BAR_H + 14.0), "MAP © OPENSTREETMAP CONTRIBUTORS",
		HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1, 1, 1, 0.45))
	var focus_col := FOCUS_YELLOW if not p.focus_on else Color(FOCUS_YELLOW.lightened(0.3), pulse)
	_seg_bar(Rect2(rect.position.x, y, rect.size.x, BAR_H), p.focus, focus_col, 10)


func _seg_bar(r: Rect2, frac: float, col: Color, segments: int) -> void:
	frac = clampf(frac, 0.0, 1.0)
	_draw.draw_rect(r.grow(2.0), INK)
	var gap := 3.0
	var seg_w := (r.size.x - gap * (segments - 1)) / segments
	for i in segments:
		var s := Rect2(r.position.x + i * (seg_w + gap), r.position.y, seg_w, r.size.y)
		_draw.draw_rect(s, Color(col.darkened(0.7), 0.85))
		var fill := clampf(frac * segments - i, 0.0, 1.0)
		if fill > 0.0:
			_draw.draw_rect(Rect2(s.position, Vector2(seg_w * fill, s.size.y)), col)
			_draw.draw_rect(Rect2(s.position, Vector2(seg_w * fill, 2.0)), Color(1, 1, 1, 0.25 * col.a))


# --- crosshair and lock-on --------------------------------------------------------------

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


# --- centre right: weapon wheel -------------------------------------------------------

func wheel_centre() -> Vector2:
	var size := _draw.get_rect().size
	if _touch:
		return size * 0.5
	return Vector2(size.x - 200.0 - 90.0, size.y * 0.5 + 20.0)


## 0..1 stats for the wheel's bars.
static func weapon_stats(info: Dictionary) -> Array[float]:
	var dmg: float = info.dmg * info.get("pellets", 1)
	if info.kind == "melee":
		dmg = 30.0
	var rate: float = info.rate
	return [clampf(dmg / 140.0, 0.08, 1.0), clampf(0.1 / maxf(rate, 0.01), 0.08, 1.0), clampf(1.0 - info.spread / 10.0, 0.08, 1.0)]


## Semi-transparent dark wheel, 8 slices (hold Z / hold WPN). Point at a
## slice to pick it; the picked one glows, with its stats in the hub.
func _draw_wheel() -> void:
	var w := _weapons()
	if w == null or not w.wheel_open:
		return
	var centre := wheel_centre()
	var r_out := 200.0 if not _touch else 160.0
	var r_in := 96.0 if not _touch else 76.0
	var order: Array = w.ORDER
	var n := order.size()
	var pointer := get_viewport().get_mouse_position() - centre
	if _touch:
		pointer = Input.get_vector("move_left", "move_right", "move_forward", "move_back") * 100.0
	if pointer.length() > 30.0:
		var ang := fposmod(pointer.angle() + PI * 0.5 + PI / n, TAU)
		w.hover_wheel(order[int(ang / TAU * n) % n])
	var neon: Color = StyleKit.color("hack")
	_draw.draw_circle(centre, r_out + 10.0, Color(0, 0, 0, 0.5))
	for i in n:
		var name: String = order[i]
		var a0 := -PI * 0.5 + (i - 0.5) * TAU / n
		var a1 := a0 + TAU / n
		var pts := PackedVector2Array()
		for k in 13:
			var a := lerpf(a0 + 0.012, a1 - 0.012, k / 12.0)
			pts.append(centre + Vector2(cos(a), sin(a)) * r_out)
		for k in 13:
			var a := lerpf(a1 - 0.02, a0 + 0.02, k / 12.0)
			pts.append(centre + Vector2(cos(a), sin(a)) * r_in)
		var picked := name == w.wheel_choice
		var mid := (a0 + a1) * 0.5
		var c := centre + Vector2(cos(mid), sin(mid)) * (r_in + r_out) * 0.5
		if picked:
			_draw.draw_colored_polygon(pts, Color(neon, 0.28))
			# Neon glow: soft wide arcs fading out from the slice's rim.
			for g in 4:
				var width := 16.0 - g * 4.0
				var alpha := 0.08 + g * 0.08
				_draw.draw_arc(centre, r_out + 2.0, a0 + 0.012, a1 - 0.012, 16, Color(neon, alpha), width, true)
				_draw.draw_arc(centre, r_in - 2.0, a0 + 0.02, a1 - 0.02, 12, Color(neon, alpha * 0.7), width * 0.6, true)
			_draw.draw_arc(centre, r_out + 1.0, a0 + 0.012, a1 - 0.012, 16, neon.lightened(0.4), 2.0, true)
			_icon(name, c + Vector2(0, -6), 30.0, Color(neon, 0.35), false)
		else:
			_draw.draw_colored_polygon(pts, Color(0.08, 0.08, 0.11, 0.72))
		_icon(name, c + Vector2(0, -6), 26.0, STAR_WHITE)
		var count := "" if w.mag[name] < 0 else str(w.mag[name] + w.reserve[name])
		_draw.draw_string(_caps, c + Vector2(-25, 30), count, HORIZONTAL_ALIGNMENT_CENTER, 50, 13,
			neon.lightened(0.3) if picked else Color(1, 1, 1, 0.6))
	# Hub: name and stat bars for the picked weapon.
	_draw.draw_circle(centre, r_in - 8.0, Color(0.02, 0.02, 0.04, 0.82))
	_draw.draw_arc(centre, r_in - 8.0, 0, TAU, 48, Color(1, 1, 1, 0.12), 1.5, true)
	var info: Dictionary = w.WEAPONS[w.wheel_choice]
	var hub_w := (r_in - 8.0) * 1.6
	_draw.draw_string(_bold, centre + Vector2(-hub_w * 0.5, -30), info.label.to_upper(), HORIZONTAL_ALIGNMENT_CENTER, hub_w, 15 if not _touch else 12, STAR_WHITE)
	var stats := weapon_stats(info)
	var names := ["DAMAGE", "FIRE RATE", "ACCURACY"]
	var bar_w := hub_w * 0.5
	for k in 3:
		var y := -8.0 + k * 20.0
		var left := centre + Vector2(-hub_w * 0.5, y)
		_draw.draw_string(_caps, left + Vector2(0, 4), names[k], HORIZONTAL_ALIGNMENT_LEFT, -1, 9 if not _touch else 8, Color(1, 1, 1, 0.7))
		var bar := Rect2(centre + Vector2(hub_w * 0.5 - bar_w, y - 3.0), Vector2(bar_w, 6.0))
		_draw.draw_rect(bar, Color(1, 1, 1, 0.12))
		_draw.draw_rect(Rect2(bar.position, Vector2(bar_w * stats[k], 6.0)), neon)
	var hint := "9: GADGETS (TASER / PAINT / EMP)" if not _touch else "GDG: GADGETS"
	_text(_caps, centre + Vector2(-r_out, r_out + 34.0), hint, 12, Color(1, 1, 1, 0.6), HORIZONTAL_ALIGNMENT_CENTER, r_out * 2.0)
