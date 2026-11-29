class_name HackController
extends Node3D
## Lives on the player. Picks the nearest hackable device in range, shows a
## floating prompt over it, and fires the hack with a visible beam.

signal hack_performed(message: String)

@export var hack_range := 18.0
@export var beam_time := 0.35

var current: Hackable
var _marker: Label3D
var _beam: MeshInstance3D
var _beam_mesh: ImmediateMesh
var _beam_left := 0.0
var _beam_target := Vector3.ZERO
var _cycle_offset := 0


func _ready() -> void:
	_marker = Label3D.new()
	_marker.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	_marker.no_depth_test = true
	_marker.fixed_size = true
	_marker.pixel_size = 0.0016
	_marker.font_size = 28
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
	mat.albedo_color = StyleKit.color("hack") * 2.5
	mat.no_depth_test = true
	_beam.material_override = mat
	add_child(_beam)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("hack"):
		try_hack()
	elif event.is_action_pressed("hack_next"):
		_cycle_offset += 1


## Returns the log line, or "" if nothing was hacked.
func try_hack() -> String:
	if current == null or not current.is_available():
		return ""
	var message := current.hack()
	if message != "":
		_beam_target = current.global_position
		_beam_left = beam_time
		hack_performed.emit(message)
	return message


func candidates() -> Array[Hackable]:
	var found: Array[Hackable] = []
	for node in get_tree().get_nodes_in_group("hackable"):
		var h := node as Hackable
		if h and h.is_inside_tree() and h.global_position.distance_to(global_position) <= hack_range:
			found.append(h)
	found.sort_custom(func(a: Hackable, b: Hackable) -> bool:
		return a.global_position.distance_squared_to(global_position) \
			< b.global_position.distance_squared_to(global_position))
	return found


func _process(delta: float) -> void:
	var list := candidates()
	current = null
	if not list.is_empty():
		current = list[_cycle_offset % list.size()]
	else:
		_cycle_offset = 0

	if current:
		_marker.visible = true
		_marker.global_position = current.global_position + Vector3.UP * 1.6
		var key_hint := "[F]" if current.is_available() else "..."
		var more := "   [Tab] next" if list.size() > 1 else ""
		_marker.text = "%s %s%s" % [key_hint, current.label(), more]
	else:
		_marker.visible = false

	_beam_mesh.clear_surfaces()
	if _beam_left > 0.0:
		_beam_left -= delta
		var from := global_position + Vector3.UP * 1.2
		_beam_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		# A few jittered strands read as a stylised "data zap".
		for i in 4:
			var jitter := Vector3(randf_range(-0.3, 0.3), randf_range(-0.3, 0.3), randf_range(-0.3, 0.3))
			var mid := from.lerp(_beam_target, 0.5) + jitter + Vector3.UP * 0.8
			_beam_mesh.surface_add_vertex(from)
			_beam_mesh.surface_add_vertex(mid)
			_beam_mesh.surface_add_vertex(mid)
			_beam_mesh.surface_add_vertex(_beam_target)
		_beam_mesh.surface_end()
