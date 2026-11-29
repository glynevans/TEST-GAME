extends CanvasLayer
## Prototype HUD: controls, a hack log and a small status line.

const LOG_LINES := 5
const LOG_LIFETIME := 6.0

var _world: Node
var _status: Label
var _log: Label
var _entries: Array = []   # [text, time_left]


func _ready() -> void:
	var help := _make_label(
		"CAMDEN  //  stage 1 prototype\n"
		+ "WASD move   Shift sprint\n"
		+ "F hack   Tab next target\n"
		+ "Q / E rotate   Right-drag orbit + tilt\n"
		+ "Wheel zoom   R reset view", 18)
	help.position = Vector2(20, 16)

	_status = _make_label("", 16)
	_status.anchor_left = 1.0
	_status.anchor_right = 1.0
	_status.offset_left = -320
	_status.offset_top = 16
	_status.offset_right = -20
	_status.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT

	_log = _make_label("", 20)
	_log.anchor_top = 1.0
	_log.anchor_bottom = 1.0
	_log.offset_left = 20
	_log.offset_top = -170
	_log.offset_bottom = -20
	_log.offset_right = 700
	_log.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_log.add_theme_color_override("font_color", StyleKit.color("hack"))


func bind(world: Node) -> void:
	_world = world
	var player = world.get("player")
	if player and player.hack:
		player.hack.hack_performed.connect(push_message)
	push_message("> link established. find something to hack.")


func push_message(text: String) -> void:
	_entries.append([text, LOG_LIFETIME])
	while _entries.size() > LOG_LINES:
		_entries.pop_front()


func _make_label(text: String, size: int) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", Color("fff6e0"))
	l.add_theme_color_override("font_outline_color", StyleKit.color("ink"))
	l.add_theme_constant_override("outline_size", 8)
	add_child(l)
	return l


func _process(delta: float) -> void:
	for e in _entries:
		e[1] -= delta
	_entries = _entries.filter(func(e: Array) -> bool: return e[1] > 0.0)
	var lines: PackedStringArray = []
	for e in _entries:
		lines.append(e[0])
	_log.text = "\n".join(lines)

	if _world:
		var cars := get_tree().get_nodes_in_group("cars").size()
		var rig = _world.get("camera_rig")
		var heading := 0
		if rig:
			heading = int(fposmod(rad_to_deg(rig.yaw), 360.0))
		_status.text = "cars %d   view %d deg   %d fps" % [cars, heading, Engine.get_frames_per_second()]
