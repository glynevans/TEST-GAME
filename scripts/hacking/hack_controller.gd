class_name HackController
extends Node3D
## Lives on the player. Targets the nearest hackable device in range, shows
## its hacks over it, and fires them with a visible beam.
## Keys: F = primary hack, G = secondary hack, Tab = next target.
## Touch buttons call try_hack(0 / 1) and next_target() directly.

signal hack_performed(message: String)
signal target_changed(target: Hackable)

@export var hack_range := 18.0
@export var beam_time := 0.35
const TAGGED_RANGE := 80.0

var current: Hackable
var _marker: Label3D
var _beam: MeshInstance3D
var _beam_mesh: ImmediateMesh
var _beam_left := 0.0
var _beam_target := Vector3.ZERO
var _cycle_offset := 0
var _scan_left := 0.0


func _ready() -> void:
	_marker = Label3D.new()
	_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.no_depth_test = true
	_marker.fixed_size = true
	_marker.pixel_size = 0.0016
	_marker.font_size = 26
	_marker.outline_size = 10
	_marker.modulate = StyleKit.color("hack")
	_marker.outline_modulate = StyleKit.color("ink")
	_marker.top_level = true
	_marker.visible = false
	add_child(_marker)

	_beam_mesh = ImmediateMesh.new()
	_beam = MeshInstance3D.new()
	_beam.mesh = _beam_mesh
	_beam.top_level = true
	_beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = StyleKit.color("hack")
	mat.no_depth_test = true
	_beam.material_override = mat
	add_child(_beam)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("hack"):
		try_hack(0)
	elif event.is_action_pressed("hack_alt"):
		try_hack(1)
	elif event.is_action_pressed("hack_next"):
		next_target()


func next_target() -> void:
	_cycle_offset += 1
	_scan_left = 0.0


## Returns the log line, or "" if nothing was hacked.
func try_hack(index := 0) -> String:
	if current == null or not current.is_available():
		return ""
	var target_pos := current.global_position
	var text := current.hack(index)
	if text != "":
		_beam_target = target_pos
		_beam_left = beam_time
		hack_performed.emit(text)
	return text


func candidates() -> Array[Hackable]:
	var found: Array[Hackable] = []
	var me := global_position
	for node in get_tree().get_nodes_in_group("hackable"):
		var h := node as Hackable
		# Paint-gun tagged devices can be hacked from much further away.
		var reach := TAGGED_RANGE if h and h.is_in_group("tagged") else hack_range
		if h and h.is_visible_in_tree() and h.global_position.distance_squared_to(me) <= reach * reach:
			found.append(h)
	# Prefer what you're facing: distance counts double for things behind you.
	var facing := Vector3.ZERO
	var vis = get_parent().get("_visual")
	if vis:
		facing = -(vis as Node3D).global_basis.z
	var score := func(h: Hackable) -> float:
		var v := h.global_position - me
		v.y = 0.0
		var d := v.length()
		if facing == Vector3.ZERO or d < 0.01:
			return d
		return d * (1.5 - 0.5 * facing.dot(v / d))
	found.sort_custom(func(a: Hackable, b: Hackable) -> bool: return score.call(a) < score.call(b))
	return found


## Text for the two hack buttons, e.g. ["Force red", "Jam all lights"].
func action_labels() -> PackedStringArray:
	var out := PackedStringArray()
	if current:
		for a: Dictionary in current.actions():
			out.append(a.label)
	return out


func _process(delta: float) -> void:
	# Re-scan for targets 10x a second, not every frame (cheap on phones).
	_scan_left -= delta
	if _scan_left <= 0.0:
		_scan_left = 0.1
		var list := candidates()
		var before := current
		current = list[_cycle_offset % list.size()] if not list.is_empty() else null
		if list.is_empty():
			_cycle_offset = 0
		if current != before:
			target_changed.emit(current)

	if current and is_instance_valid(current):
		_marker.visible = true
		_marker.global_position = current.global_position + Vector3.UP * 1.6
		var labels := action_labels()
		if labels.is_empty():
			_marker.visible = false
		elif not current.is_available():
			_marker.text = "%s ..." % current.display_name
		elif labels.size() > 1:
			_marker.text = "%s\n[F] %s   [G] %s" % [current.display_name, labels[0], labels[1]]
		else:
			_marker.text = "%s\n[F] %s" % [current.display_name, labels[0]]
	else:
		_marker.visible = false
		current = null

	if _beam_left > 0.0 or _beam_mesh.get_surface_count() > 0:
		_beam_mesh.clear_surfaces()
	if _beam_left > 0.0:
		_beam_left -= delta
		var from := global_position + Vector3.UP * 1.2
		_beam_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for i in 3:
			var jitter := Vector3(randf_range(-0.4, 0.4), randf_range(-0.2, 0.6), randf_range(-0.4, 0.4))
			var mid := from.lerp(_beam_target, 0.5) + jitter + Vector3.UP * 0.8
			_beam_mesh.surface_add_vertex(from)
			_beam_mesh.surface_add_vertex(mid)
			_beam_mesh.surface_add_vertex(mid)
			_beam_mesh.surface_add_vertex(_beam_target)
		_beam_mesh.surface_end()
