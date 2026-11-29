class_name Scanner
extends Node3D
## The scanner app. X (or the SCAN button) opens it.
##   Level 1  hackable devices marked through walls, building info labels
##   Level 2  + ground-floor interiors of nearby buildings (walls ghost out)
##   Level 3  + upper floors (PageUp/PageDown or ▲▼) and the people inside
## Interiors are generated only while scanning, a few per frame, capped so
## a phone never has more than a handful in memory.

signal opened_changed(is_open: bool)

const UPGRADE_COST := {2: 150, 3: 400}
const MAX_INTERIORS := 6
const BASE_RADIUS := 16.0
const MARKERS := 24
const INFO_LABELS := 6

var world: Node
var session: Session
var is_open := false
var floor_index := 0

var _interiors := {}         # "building_index:floor" -> Node3D
var _queue: Array = []       # keys waiting to be built
var _closed_for := 0.0
var _refresh_left := 0.0
var _pulse: MeshInstance3D
var _pulse_t := 1.0
var _markers: Array[MeshInstance3D] = []
var _labels: Array[Label3D] = []


func _ready() -> void:
	_build_pulse()
	var marker_mat := StandardMaterial3D.new()
	marker_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker_mat.albedo_color = Color(0.5, 1.0, 1.0)
	marker_mat.no_depth_test = true
	marker_mat.render_priority = 2
	var diamond := BoxMesh.new()
	diamond.size = Vector3(0.35, 0.35, 0.35)
	for i in MARKERS:
		var m := MeshInstance3D.new()
		m.mesh = diamond
		m.material_override = marker_mat
		m.rotation = Vector3(PI * 0.25, 0, PI * 0.25)
		m.top_level = true
		m.visible = false
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(m)
		_markers.append(m)
	for i in INFO_LABELS:
		var l := Fx.alert_label("", StyleKit.color("hack"))
		l.font_size = 24
		l.top_level = true
		l.visible = false
		add_child(l)
		_labels.append(l)


func level() -> int:
	return session.scan_level if session else 1


func radius() -> float:
	return BASE_RADIUS + (level() - 1) * 4.0 + (session.scan_bonus if session else 0.0)


func max_floor() -> int:
	return 0 if level() < 3 else 6


func cut_height() -> float:
	return BuildingData.floor_top(floor_index) - 0.25


func next_upgrade_cost() -> int:
	return UPGRADE_COST.get(level() + 1, 0)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("scan"):
		toggle()
	elif event.is_action_pressed("scan_upgrade"):
		try_upgrade()
	elif event.is_action_pressed("floor_up"):
		change_floor(1)
	elif event.is_action_pressed("floor_down"):
		change_floor(-1)


func toggle() -> void:
	set_open(not is_open)


func set_open(value: bool) -> void:
	if value == is_open:
		return
	is_open = value
	_closed_for = 0.0
	_refresh_left = 0.0
	if is_open:
		_pulse_t = 0.0
	else:
		floor_index = 0
	for key: String in _interiors:
		_interiors[key].visible = false
	_hide_overlays()
	_apply_shader()
	opened_changed.emit(is_open)


func try_upgrade() -> bool:
	var cost := next_upgrade_cost()
	if cost == 0 or session == null:
		return false
	if not session.spend(cost):
		session.say("Scanner L%d costs £%d" % [level() + 1, cost])
		return false
	session.scan_level += 1
	session.say("Scanner upgraded to level %d" % session.scan_level)
	_refresh_left = 0.0
	_apply_shader()
	return true


func change_floor(delta: int) -> void:
	if not is_open or level() < 3:
		return
	floor_index = clampi(floor_index + delta, 0, max_floor())
	_refresh_left = 0.0
	_apply_shader()


func _apply_shader() -> void:
	var centre := _player_pos()
	StyleKit.update_scan(is_open and level() >= 2, centre, radius(), cut_height())


func _player_pos() -> Vector3:
	if world and world.player:
		return world.player.global_position
	return Vector3.ZERO


func _process(delta: float) -> void:
	_update_pulse(delta)
	if not is_open:
		# Free interiors a while after closing, to give memory back.
		_closed_for += delta
		if _closed_for > 10.0 and not _interiors.is_empty():
			for key: String in _interiors:
				_interiors[key].queue_free()
			_interiors.clear()
			_queue.clear()
		return
	_apply_shader()
	_refresh_left -= delta
	if _refresh_left <= 0.0:
		_refresh_left = 0.25
		_refresh()
	# Build at most one interior per frame: no hitches on phones.
	if not _queue.is_empty():
		var key: String = _queue.pop_front()
		if not _interiors.has(key):
			_build_interior(key)


func _nearby_buildings() -> Array:
	var me := _player_pos()
	var near := []
	for i in world.buildings.size():
		var b: BuildingData = world.buildings[i]
		var d := Vector2(b.lot.origin.x - me.x, b.lot.origin.z - me.z).length() - b.width * 0.5
		if d < radius():
			near.append([d, i])
	near.sort_custom(func(a, c): return a[0] < c[0])
	return near


func _refresh() -> void:
	var near := _nearby_buildings()
	var wanted := {}
	if level() >= 2:
		for entry in near.slice(0, MAX_INTERIORS):
			var b: BuildingData = world.buildings[entry[1]]
			if floor_index >= b.floors:
				continue
			var key := "%d:%d" % [entry[1], floor_index]
			wanted[key] = true
			if not _interiors.has(key) and not _queue.has(key):
				_queue.append(key)
	for key: String in _interiors.keys():
		var node: Node3D = _interiors[key]
		node.visible = wanted.has(key)
		var people := node.get_node_or_null("People")
		if people:
			people.visible = level() >= 3
		# Keep the cache small: drop interiors we no longer need.
		if not wanted.has(key) and _interiors.size() > MAX_INTERIORS:
			node.queue_free()
			_interiors.erase(key)
	_update_info(near)
	_update_markers()


func _build_interior(key: String) -> void:
	var parts := key.split(":")
	var b: BuildingData = world.buildings[int(parts[0])]
	var node := InteriorBuilder.build(b, int(parts[1]))
	world.add_child(node)
	var people := node.get_node_or_null("People")
	if people:
		people.visible = level() >= 3
	_interiors[key] = node


## Interiors currently shown (for tests and the HUD).
func visible_interiors() -> Array:
	return _interiors.values().filter(func(n): return n.visible)


func _update_info(near: Array) -> void:
	for i in _labels.size():
		var l := _labels[i]
		if i >= near.size():
			l.visible = false
			continue
		var b: BuildingData = world.buildings[near[i][1]]
		var what := b.sign_text if b.sign_text != "" else "HOUSE"
		if b.variant != "":
			what += " (%s)" % b.variant
		l.text = "%s\n%d inside" % [what, b.occupants]
		l.global_position = b.lot * Vector3(0, b.height + 2.0, 0)
		l.visible = true


func _update_markers() -> void:
	var me := _player_pos()
	var r := radius()
	var n := 0
	for h in get_tree().get_nodes_in_group("hackable"):
		if n >= _markers.size():
			break
		var node := h as Hackable
		if node == null or not node.is_visible_in_tree():
			continue
		if node.global_position.distance_to(me) > r:
			continue
		_markers[n].global_position = node.global_position + Vector3.UP * 0.5
		_markers[n].visible = true
		n += 1
	for i in range(n, _markers.size()):
		_markers[i].visible = false


func _hide_overlays() -> void:
	for m in _markers:
		m.visible = false
	for l in _labels:
		l.visible = false


# --- pulse ring -----------------------------------------------------------------

func _build_pulse() -> void:
	var shader := Shader.new()
	shader.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
uniform float progress = 1.0;
void fragment() {
	float d = length(UV - 0.5) * 2.0;
	float ring = 1.0 - smoothstep(0.0, 0.04, abs(d - progress));
	float grid = step(0.94, fract(UV.x * 24.0)) + step(0.94, fract(UV.y * 24.0));
	float inside = step(d, progress) * grid * 0.25;
	float fade = 1.0 - progress;
	ALBEDO = vec3(0.35, 0.95, 1.0) * (ring + inside) * fade * 2.0;
}
"""
	var mat := ShaderMaterial.new()
	mat.shader = shader
	var quad := PlaneMesh.new()
	quad.size = Vector2(2, 2)
	_pulse = MeshInstance3D.new()
	_pulse.mesh = quad
	_pulse.material_override = mat
	_pulse.top_level = true
	_pulse.visible = false
	_pulse.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_pulse)


func _update_pulse(delta: float) -> void:
	if _pulse_t >= 1.0:
		_pulse.visible = false
		return
	_pulse_t = minf(1.0, _pulse_t + delta / 0.7)
	var r := radius()
	_pulse.visible = true
	_pulse.global_position = _player_pos() + Vector3.UP * 0.12
	_pulse.scale = Vector3(r, 1, r)
	(_pulse.material_override as ShaderMaterial).set_shader_parameter("progress", _pulse_t)
