class_name Scanner
extends Node3D
## The scanner app. X (or the SCAN button) opens it.
##   Level 1  hackable devices marked through walls, building info labels
##   Level 2  + ground-floor interiors of nearby buildings (walls ghost out)
##   Level 3  + upper floors (PageUp/PageDown or UP/DN), people inside, and
##            each building's internal wiring
## It also shows single buildings opened up without scanning ("reveals"):
## the one you're inside, or one whose smart glass you've cleared.
## Interiors are generated only when needed, one per frame, and capped.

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

## Set by the level once any building has been blown open.
var has_breaches := false

## Building you're inside (set by the level) and which floor you're on.
var inside: BuildingData
var inside_floor := 0

var _reveals := {}           # building index -> seconds left
var _interiors := {}         # "building_index:floor" -> Node3D
var _queue: Array = []       # keys waiting to be built
var _closed_for := 0.0
var _refresh_left := 0.0
var _pulse: MeshInstance3D
var _pulse_t := 1.0
var _markers: Array[MeshInstance3D] = []
var _labels: Array[Label3D] = []
var _wires: MeshInstance3D
var _wire_mesh: ImmediateMesh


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
	_wire_mesh = ImmediateMesh.new()
	_wires = MeshInstance3D.new()
	_wires.mesh = _wire_mesh
	_wires.top_level = true
	_wires.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var wire_mat := StandardMaterial3D.new()
	wire_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	wire_mat.vertex_color_use_as_albedo = true
	wire_mat.no_depth_test = true
	_wires.material_override = wire_mat
	add_child(_wires)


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
	_hide_overlays()
	_refresh()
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


## Let the scanner see into one building for `seconds`, even at level 1
## (smart glass cleared). Interiors still only show while scanning.
func reveal(b: BuildingData, seconds: float) -> void:
	_reveals[b.index] = seconds
	_refresh_left = 0.0


func is_revealed(b: BuildingData) -> bool:
	return _reveals.has(b.index) or inside == b


## Called by the level when you go in, change floor, or leave (b = null).
func set_inside(b: BuildingData, floor_i := 0) -> void:
	inside = b
	inside_floor = floor_i
	_refresh_left = 0.0
	_refresh()
	if b:
		# Build the floor you're standing on straight away.
		var key := "%d:%d" % [b.index, floor_i]
		if not _interiors.has(key):
			_build_interior(key)
		_interiors[key].visible = true


func _apply_shader() -> void:
	# Only buildings whose rooms are actually loaded get opened up, so you
	# never see an empty shell. The old radius-based cut is off.
	StyleKit.update_scan(false, _player_pos(), radius(), cut_height())
	var rects: Array[Vector4] = []
	var cuts: Array[float] = []
	for key: String in _interiors:
		var node: Node3D = _interiors[key]
		if not node.visible or rects.size() >= 8:
			continue
		var b: BuildingData = world.buildings[node.get_meta("building")]
		if b.breached and b != inside and not is_open:
			continue      # seen through the hole, walls stay solid
		rects.append(_footprint(b))
		cuts.append(BuildingData.floor_top(node.get_meta("floor")) - 0.25)
	StyleKit.update_reveals(rects, cuts)


## World-space rectangle covering a building (walls, cap and outline).
func _footprint(b: BuildingData) -> Vector4:
	var lo := Vector3(INF, 0, INF)
	var hi := Vector3(-INF, 0, -INF)
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var p: Vector3 = b.lot * Vector3(sx * (b.width * 0.5 + 0.12), 0, sz * (b.depth * 0.5 + 0.25))
			lo = Vector3(minf(lo.x, p.x), 0, minf(lo.z, p.z))
			hi = Vector3(maxf(hi.x, p.x), 0, maxf(hi.z, p.z))
	return Vector4(lo.x, lo.z, hi.x, hi.z)


func _player_pos() -> Vector3:
	if world and world.player:
		return world.player.global_position
	return Vector3.ZERO


func _process(delta: float) -> void:
	_update_pulse(delta)
	var expired := []
	for idx: int in _reveals:
		_reveals[idx] -= delta
		if _reveals[idx] <= 0.0:
			expired.append(idx)
	for idx in expired:
		_reveals.erase(idx)
		_refresh_left = 0.0

	if not is_open and inside == null and not has_breaches:
		# Free interiors a while after closing, to give memory back.
		_closed_for += delta
		if _closed_for > 10.0 and not _interiors.is_empty():
			for key: String in _interiors:
				_interiors[key].queue_free()
			_interiors.clear()
			_queue.clear()
		_wire_mesh.clear_surfaces()
		StyleKit.update_reveals([], [])
		return
	_closed_for = 0.0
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
	_draw_wiring()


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


## Which interiors should be on screen right now.
func _wanted() -> Dictionary:
	var wanted := {}
	if inside:
		wanted["%d:%d" % [inside.index, inside_floor]] = true
	# Blown-open buildings show their ground floor through the hole.
	if has_breaches:
		var me := _player_pos()
		for b: BuildingData in world.buildings:
			if b.breached and b.lot.origin.distance_to(me) < 50.0:
				wanted["%d:0" % b.index] = true
	# Cleared smart glass only helps while you're scanning.
	if is_open:
		for idx: int in _reveals:
			wanted["%d:0" % idx] = true
	if is_open and level() >= 2:
		for entry in _nearby_buildings().slice(0, MAX_INTERIORS):
			var b: BuildingData = world.buildings[entry[1]]
			if floor_index < b.floors and b != inside:
				wanted["%d:%d" % [entry[1], floor_index]] = true
	return wanted


func _refresh() -> void:
	if world == null:
		return
	var wanted := _wanted()
	for key: String in wanted:
		if not _interiors.has(key) and not _queue.has(key):
			_queue.append(key)
	for key: String in _interiors.keys():
		var node: Node3D = _interiors[key]
		node.visible = wanted.has(key)
		_show_people(node)
		if not wanted.has(key) and _interiors.size() > MAX_INTERIORS + 2:
			node.queue_free()
			_interiors.erase(key)
	if is_open:
		var near := _nearby_buildings()
		_update_info(near)
		_update_markers()
	else:
		_hide_overlays()


func _show_people(node: Node3D) -> void:
	var people := node.get_node_or_null("People")
	if people == null:
		return
	var b: BuildingData = world.buildings[node.get_meta("building")]
	# You can see people when you're in the room with them, or with L3.
	people.visible = (is_open and level() >= 3) or inside == b


func _build_interior(key: String) -> void:
	var parts := key.split(":")
	var b: BuildingData = world.buildings[int(parts[0])]
	var node := InteriorBuilder.build(b, int(parts[1]))
	world.add_child(node)
	_interiors[key] = node
	_show_people(node)


## Interiors currently shown (for tests and the HUD).
func visible_interiors() -> Array:
	return _interiors.values().filter(func(n): return n.visible)


func interior_for(b: BuildingData, floor_i: int) -> Node3D:
	return _interiors.get("%d:%d" % [b.index, floor_i])


# --- wiring (level 3 scanning, or inside a building) ---------------------------

func _draw_wiring() -> void:
	_wire_mesh.clear_surfaces()
	var show_all := is_open and level() >= 3
	var lines := 0
	for node: Node3D in visible_interiors():
		var b: BuildingData = world.buildings[node.get_meta("building")]
		if not show_all and b != inside:
			continue
		var devices := node.get_children().filter(func(c): return c.has_method("is_live"))
		if devices.is_empty():
			continue
		var floor_i: int = node.get_meta("floor")
		var ceiling := BuildingData.floor_top(floor_i) - 0.45
		var source: Vector3 = node.global_transform * Vector3(b.width * 0.5 - 0.5, BuildingData.floor_base(floor_i) + 1.6, b.depth * 0.5 - 0.5)
		for dev in devices:
			if dev.kind == "fuse_box":
				source = dev.global_position
		var col := Color(0.4, 1.0, 1.0)
		if not b.powered:
			col = Color(0.45, 0.45, 0.55)
		elif b.overloaded:
			col = Color(1.0, 0.25, 0.35)
		if lines == 0:
			_wire_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
		for dev in devices:
			if dev.kind == "fuse_box":
				continue
			# Up into the ceiling, across, and down to the appliance.
			var a := Vector3(source.x, ceiling, source.z)
			var d: Vector3 = dev.global_position
			var c := Vector3(d.x, ceiling, d.z)
			for seg in [[source, a], [a, c], [c, d]]:
				_wire_mesh.surface_set_color(col)
				_wire_mesh.surface_add_vertex(seg[0])
				_wire_mesh.surface_set_color(col)
				_wire_mesh.surface_add_vertex(seg[1])
			lines += 1
	if lines > 0:
		_wire_mesh.surface_end()


func wire_count() -> int:
	return _wire_mesh.get_surface_count()


# --- overlays ---------------------------------------------------------------------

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
		var flags := ""
		if b.alarm_armed:
			flags += "  ALARM"
		if b.cctv_on:
			flags += "  CCTV"
		l.text = "%s\n%d inside%s" % [what, b.occupants, flags]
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
