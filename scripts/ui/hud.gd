extends CanvasLayer
## HUD: wallet, chaos score, heat stars, a hack log, and key help on desktop.

const LOG_LINES := 5
const LOG_LIFETIME := 6.0

var _world: Node
var _session: Session
var _stats: Label
var _heat: Label
var _scan: Label
var _use: Label
var _log: Label
var _entries: Array = []   # [text, time_left]


func _ready() -> void:
	if not Controls.is_touch_device():
		var help := _make_label(
			"WASD move   Shift sprint\n"
			+ "F hack   G alt hack   Tab next target\n"
			+ "X scanner   U upgrade scanner   PgUp/PgDn floor   C go in / out\n"
			+ "Q / E rotate   Right-drag orbit   Wheel zoom", 17)
		help.position = Vector2(20, 16)

	_stats = _make_label("", 30)
	_anchor_top_right(_stats, 16)
	_heat = _make_label("", 30)
	_anchor_top_right(_heat, 56)
	_heat.add_theme_color_override("font_color", StyleKit.color("heat"))
	_scan = _make_label("", 22)
	_anchor_top_right(_scan, 96)
	_scan.add_theme_color_override("font_color", StyleKit.color("hack"))
	_use = _make_label("", 26)
	_use.anchor_left = 0.5
	_use.anchor_right = 0.5
	_use.anchor_top = 1.0
	_use.anchor_bottom = 1.0
	_use.offset_left = -300
	_use.offset_right = 300
	_use.offset_top = -70
	_use.offset_bottom = -30
	_use.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER

	_log = _make_label("", 20)
	_log.anchor_top = 1.0
	_log.anchor_bottom = 1.0
	_log.offset_left = 20
	_log.offset_top = -170
	_log.offset_bottom = -20
	_log.offset_right = 700
	_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_log.add_theme_color_override("font_color", StyleKit.color("hack"))
	if Controls.is_touch_device():
		# Keep the log clear of the thumbstick.
		_log.anchor_top = 0.0
		_log.anchor_bottom = 0.0
		_log.offset_top = 20
		_log.offset_bottom = 200
		_log.vertical_alignment = VERTICAL_ALIGNMENT_TOP


func _anchor_top_right(l: Label, top: float) -> void:
	l.offset_top = top
	if Controls.is_touch_device():
		# Top centre on phones: the corners belong to the touch buttons.
		l.anchor_left = 0.5
		l.anchor_right = 0.5
		l.offset_left = -220
		l.offset_right = 220
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	else:
		l.anchor_left = 1.0
		l.anchor_right = 1.0
		l.offset_left = -420
		l.offset_right = -20
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT


func bind(world: Node) -> void:
	_world = world
	_session = world.session
	_session.message.connect(push_message)
	_session.changed.connect(_refresh)
	if world.player and world.player.hack:
		world.player.hack.hack_performed.connect(push_message)
	if world.scanner:
		world.scanner.opened_changed.connect(func(_o): _refresh())
	push_message("> link established. hack anything.")
	_refresh()


func push_message(text: String) -> void:
	_entries.append([text, LOG_LIFETIME])
	while _entries.size() > LOG_LINES:
		_entries.pop_front()
	_redraw_log()


func _refresh() -> void:
	if _session == null:
		return
	_stats.text = "£%d   chaos %d" % [_session.money, _session.chaos]
	_refresh_scan()
	var stars := _session.stars()
	# Plain characters: the web build's default font has no star glyphs.
	_heat.text = "HEAT [" + "#".repeat(stars) + "-".repeat(5 - stars) + "]"


func _refresh_scan() -> void:
	var sc: Scanner = _world.scanner if _world else null
	if sc == null:
		_scan.text = ""
		return
	var text := "SCAN L%d" % sc.level()
	if sc.is_open:
		text = "SCANNING L%d" % sc.level()
		if sc.level() >= 3:
			text += "  floor %d" % sc.floor_index
	var cost := sc.next_upgrade_cost()
	if cost > 0:
		text += "   upgrade £%d" % cost
	_scan.text = text


func _make_label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color("fff6e0"))
	l.add_theme_color_override("font_outline_color", StyleKit.color("ink"))
	l.add_theme_constant_override("outline_size", 8)
	add_child(l)
	return l


func _redraw_log() -> void:
	var lines := PackedStringArray()
	for e in _entries:
		lines.append(e[0])
	_log.text = "\n".join(lines)


func _process(delta: float) -> void:
	if _scan:
		_refresh_scan()
	if _use and _world and _world.inside:
		var prompt: String = _world.inside.use_prompt()
		var key := "" if Controls.is_touch_device() else "[C] "
		_use.text = "" if prompt == "" else key + prompt
	if _entries.is_empty():
		return
	for e in _entries:
		e[1] -= delta
	var before := _entries.size()
	_entries = _entries.filter(func(e: Array) -> bool: return e[1] > 0.0)
	if _entries.size() != before:
		_redraw_log()
