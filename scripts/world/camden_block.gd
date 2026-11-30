extends Node3D
## The streets round N7 0HR in Camden (Camden Road, York Way, Brecknock
## Road, Hilldrop Crescent...), built from OpenStreetMap data (see StreetMap
## and tools/osm_to_map.py; map data (c) OpenStreetMap contributors, ODbL).
## Real road lines and building footprints; the shopfronts, devices and
## people on them are made up from a fixed seed.
##
## Web/phone budget: static scenery is merged into one mesh per row (plus a
## separate "lit" mesh per row that the blackout hides), so the whole block
## draws in a few dozen calls.

const CarScript := preload("res://scripts/traffic/city_car.gd")
const LightScript := preload("res://scripts/traffic/traffic_light.gd")
const PlayerScript := preload("res://scripts/player/player.gd")
const HudScript := preload("res://scripts/ui/hud.gd")
const TouchScript := preload("res://scripts/ui/touch_controls.gd")
const LampScript := preload("res://scripts/devices/street_lamp.gd")
const JunctionScript := preload("res://scripts/devices/junction_box.gd")
const AtmScript := preload("res://scripts/devices/cash_machine.gd")
const HydrantScript := preload("res://scripts/devices/hydrant.gd")
const ReaderScript := preload("res://scripts/devices/card_reader.gd")
const PedScript := preload("res://scripts/npc/pedestrian.gd")
const EntranceScript := preload("res://scripts/devices/entrance.gd")
const WindowScript := preload("res://scripts/devices/smart_window.gd")
const PropScript := preload("res://scripts/devices/street_prop.gd")
const CanopyScript := preload("res://scripts/devices/breakable_canopy.gd")
const SmokerScript := preload("res://scripts/npc/smoker.gd")

const MAX_CRATERS_PER_BUILDING := 3
const MAX_CRATERS_PER_ROW := 12
const MAX_WALL_MARKS := 6
const SLAB := 1.0          # wall thickness that craters can dent into
const DENT := 0.8          # deepest dent (never through the slab)

## Kerb height look and how far props stand from the road edge.
const KERB_OUT := 0.7


@export var world_seed := 1975
@export var car_count := 11
@export var pedestrian_count := 18

var rng := RandomNumberGenerator.new()
var low_spec := false
var session: Session
## The real street layout (roads, lanes, footprints).
var map: StreetMap
var traffic_root: Node3D
var player: CharacterBody3D
var camera_rig: IsoCameraRig
var hud: CanvasLayer
var touch: CanvasLayer
var scanner: Scanner
var pools: LightPools
var inside: InsideController
var _alarms := {}     # building index -> [Label3D, seconds left]
var lights: Array[Node3D] = []
## Every building on the block, in build order (see BuildingData).
var buildings: Array[BuildingData] = []

var _env: Environment
var _sun: DirectionalLight3D
var _lit_meshes: Array[MeshInstance3D] = []   # hidden during a blackout
var _blackout_left := 0.0
var _street := StyleKit.Builder.new()           # kerbs, paint (no x-ray)
var _props := StyleKit.Builder.new()            # poles, trunks, stall counters
var _dirty_rows := {}                            # RowMesh -> true, rebuilt one per frame
var _phone_boxes := 0
## Bars, restaurants, cafes and takeaways: smokers step out front.
const SMOKING_VENUES := ["pub", "restaurant", "cafe", "takeaway"]
var venues: Array[BuildingData] = []
const MAX_SMOKERS := 6
const SMOKER_RANGE := 70.0
var _smoker_timer := 1.0
var _readers := 0


func _exit_tree() -> void:
	if map:
		map.release()


func _enter_tree() -> void:
	add_to_group("level")
	Controls.ensure_actions()


func _ready() -> void:
	rng.seed = world_seed
	seed(world_seed)
	low_spec = Controls.is_touch_device()
	if low_spec:
		pedestrian_count = 10
	session = Session.new()
	session.name = "Session"
	add_child(session)
	var pool := DebrisPool.new()
	pool.name = "DebrisPool"
	add_child(pool)
	var skids := SkidMarks.new()
	skids.name = "SkidMarks"
	add_child(skids)
	map = StreetMap.load_default()
	traffic_root = Node3D.new()
	traffic_root.name = "Traffic"
	add_child(traffic_root)
	_build_environment()
	_build_ground()
	_build_streets()
	_build_buildings()
	_build_street_props()
	_build_devices()
	_build_player_and_camera()
	_build_traffic_lights()
	_street.flush_to(self, "StreetPaint")
	_props.flush_to(self, "Props")
	_spawn_traffic()
	_spawn_pedestrians()
	scanner = Scanner.new()
	scanner.name = "Scanner"
	scanner.world = self
	scanner.session = session
	add_child(scanner)
	inside = InsideController.new()
	inside.name = "Inside"
	inside.world = self
	add_child(inside)
	hud = HudScript.new()
	hud.name = "HUD"
	add_child(hud)
	hud.bind(self)
	touch = TouchScript.new()
	touch.name = "TouchControls"
	add_child(touch)
	touch.bind(self)


# --------------------------------------------------------------------------
# The map
# --------------------------------------------------------------------------

## [street, district] for the HUD.
func place_name(pos: Vector3) -> Array:
	return map.place_name(pos)


## The map is a square this far each way from the origin (N7 0HR).
func map_half() -> float:
	return map.half


## A pavement spot `out` metres beyond the kerb of `road` at distance `s`
## (+out = left side of the road's direction).
func pavement_point(road: StreetMap.StreetPath, s: float, side: float, out := StreetMap.PAVEMENT_WALK) -> Vector3:
	return road.offset(s, signf(side) * (road.width * 0.5 + out))


## True if `p` is on some road other than `except` (junction mouths).
func _on_other_road(p: Vector3, except: StreetMap.StreetPath, margin := 0.0) -> bool:
	for r in map.roads:
		if r != except and r.nearest(p).z < r.width * 0.5 + margin:
			return true
	return false


# --------------------------------------------------------------------------
# Look and blackout
# --------------------------------------------------------------------------

const NIGHT_AMBIENT := 0.62
const MOON_ENERGY := 0.6


## Night in Camden: cold moonlight, warm sodium lamps and neon doing the
## real work (as fake light pools), low mist, filmic tone and a film grade.
func _build_environment() -> void:
	_env = Environment.new()
	_env.background_mode = Environment.BG_COLOR
	_env.background_color = Color("070913")
	_env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	_env.ambient_light_color = Color("3a4270")
	_env.ambient_light_energy = NIGHT_AMBIENT
	_env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	_env.tonemap_exposure = 1.15
	_env.glow_enabled = not low_spec
	_env.glow_intensity = 1.0
	_env.glow_strength = 1.1
	_env.glow_bloom = 0.12
	_env.glow_hdr_threshold = 0.85
	_env.fog_enabled = true
	_env.fog_light_color = Color("1c2340")
	_env.fog_density = 0.003
	_env.fog_height = 1.5
	_env.fog_height_density = 0.18
	_env.adjustment_enabled = true
	_env.adjustment_contrast = 1.08
	_env.adjustment_saturation = 1.1
	var world_env := WorldEnvironment.new()
	world_env.environment = _env
	add_child(world_env)

	_sun = DirectionalLight3D.new()
	_sun.name = "Moon"
	_sun.light_color = Color("8ea2ff")
	_sun.light_energy = MOON_ENERGY
	_sun.rotation_degrees = Vector3(-40, -60, 0)
	# Shadows are the most expensive thing on a phone GPU: desktop only.
	_sun.shadow_enabled = not low_spec
	_sun.directional_shadow_max_distance = 110.0
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	_sun.shadow_blur = 1.5
	add_child(_sun)
	pools = LightPools.new()
	pools.name = "LightPools"
	add_child(pools)
	_add_film_grade()
	if low_spec:
		get_viewport().scaling_3d_scale = 0.8
		# Lay the UI out for a smaller screen so text and touch buttons
		# come out big enough for thumbs on a phone.
		get_window().content_scale_size = Vector2i(960, 540)


func _add_film_grade() -> void:
	var layer := CanvasLayer.new()
	layer.name = "FilmGrade"
	layer.layer = 3          # above the 3D view, below the HUD
	var rect := ColorRect.new()
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/film_grade.gdshader")
	if low_spec:
		mat.set_shader_parameter("fringe", 0.0)
		mat.set_shader_parameter("grain", 0.03)
	rect.material = mat
	layer.add_child(rect)
	add_child(layer)


func blackout_active() -> bool:
	return _blackout_left > 0.0


func blackout(seconds: float) -> void:
	_blackout_left = seconds
	_set_power(false)
	for ped in get_tree().get_nodes_in_group("pedestrians"):
		if rng.randf() < 0.5:
			ped.panic_from(ped.global_position, 1.0)


func _set_power(on: bool) -> void:
	for mi in _lit_meshes:
		mi.visible = on
	for b in buildings:
		b.powered = on
	for lamp in get_tree().get_nodes_in_group("street_lamps"):
		lamp.set_power(on)
	var tw := create_tween().set_parallel()
	tw.tween_property(_env, "ambient_light_energy", NIGHT_AMBIENT if on else 0.3, 0.6)
	tw.tween_property(_sun, "light_energy", MOON_ENERGY if on else 0.35, 0.6)
	pools.visible = on


# --------------------------------------------------------------------------
# Facade damage: craters and broken windows
# --------------------------------------------------------------------------

## Routes damage on a building's upper facade to facade_hit().
class FacadeHandler:
	extends RefCounted
	var world: Node
	var b: BuildingData

	func _init(w: Node, building: BuildingData) -> void:
		world = w
		b = building

	func on_damaged(_amount: float, kind: String, _from: Vector3) -> void:
		world.facade_hit(b, kind, b.facade_dmg.last_hit)


## A bullet or blast hit a building's upper facade at `at` (world).
func facade_hit(b: BuildingData, kind: String, at: Vector3) -> void:
	var reach := 1.8 if kind == "bullet" else 5.5
	var broke := 0
	for e: Array in b.window_entries:
		if e[3]:
			continue
		var world_pos: Vector3 = b.lot * e[2]
		if world_pos.distance_to(at) <= reach:
			_break_window(b, e)
			broke += 1
			if kind == "bullet":
				break
	if broke > 0 and b.occupants > 0:
		session.add_heat(0.3)
		for ped in get_tree().get_nodes_in_group("spookable"):
			ped.panic_from(at, 15.0)


func _break_window(b: BuildingData, e: Array) -> void:
	e[3] = true
	var row: RowMesh = e[0]
	if row.records[e[1]] != null:
		row.remove(e[1])
		_dirty_rows[row] = true
	# A dark broken pane, in the solid mesh so it stays dark after a blackout.
	var local: Vector3 = e[2]
	b.row.add(b.lot * Transform3D(Basis(), local + Vector3(0, 0, 0.05)), Vector3(1.0, 1.5, 0.05),
		Color("1a1424"), 0.0, true, 0, b.index, "decor")
	_dirty_rows[b.row] = true
	Fx.debris(self, b.lot * (local + Vector3(0, 0, -0.3)), Color("bfe9ff"), 10, 0.14, 4.0)


## One explosion, everything it does: fireball, damage to everything in
## range, walls dented or blown open, a scorch mark, camera shake, panic.
func explode(at: Vector3, radius: float, damage: float, tint := Color("2a2a2a")) -> void:
	Fx.explosion(self, at, tint)
	Damageable.blast(get_tree(), at, radius, damage)
	damage_facade(at, radius, damage / 140.0)
	scorch(at)
	var d: float = player.global_position.distance_to(at) if player else 99.0
	camera_rig.shake(clampf(0.9 - d / 40.0, 0.15, 0.9))
	session.add_heat(1.0)
	session.add_chaos(20)
	for ped in get_tree().get_nodes_in_group("spookable"):
		ped.panic_from(at, radius * 4.0)


## An explosion (or a hard crash) at `centre`: dent nearby walls, crack
## windows, or scorch them past the crater caps. Each hit wears the wall
## down; when it gives way the building is breached: blown open, with its
## ground floor visible and walkable through the hole.
func damage_facade(centre: Vector3, radius: float, power := 1.0) -> void:
	for b: BuildingData in buildings:
		var local: Vector3 = b.lot.affine_inverse() * centre
		var dx := maxf(0.0, absf(local.x) - b.width * 0.5)
		var dz := maxf(0.0, absf(local.z) - b.depth * 0.5)
		var dist := Vector2(dx, dz).length()
		if dist > radius:
			continue
		var face := -1.0 if local.z < 0.0 else 1.0
		var w := b.width - 0.15
		var u := clampf(local.x, -w * 0.5 + 1.0, w * 0.5 - 1.0)
		var v := clampf(local.y + 1.5, 1.2, b.height - 1.5)
		b.wall_hp -= 140.0 * power * clampf(1.0 - dist / radius, 0.2, 1.0)
		if not b.breached and b.wall_hp <= 0.0 and local.y < 3.0:
			_breach(b, face, clampf(local.x, -w * 0.5 + 1.8, w * 0.5 - 1.8))
			_dirty_rows[b.row] = true
			continue
		if dist < radius * 0.7 and b.craters.size() < MAX_CRATERS_PER_BUILDING and b.row.craters < MAX_CRATERS_PER_ROW:
			b.craters.append([face, u, v])
			b.row.craters += 1
			_clear_facade_near(b, face, u, v, 2.6)
			_regen_body(b)
		elif b.wall_marks < MAX_WALL_MARKS:
			b.wall_marks += 1
			var z := face * (b.depth * 0.5 + 0.03)
			b.row.add(b.lot * Transform3D(Basis(), Vector3(u, v, z)), Vector3(2.4, 2.2, 0.04),
				Color("1c1a22"), 0.0, true, 0, b.index, "decor")
		_dirty_rows[b.row] = true
		Fx.debris(self, b.lot * Vector3(u, v, face * b.depth * 0.5), b.facade_colour, 10, 0.4, 6.0)


## The wall gives way: hollow the building out, knock a walk-in hole
## through the wall, swap the collider for walls with a gap, and show the
## ground floor's rooms through it.
func _breach(b: BuildingData, face: float, u: float) -> void:
	b.breached = true
	b.breach_face = face
	b.breach_u = u
	b.craters.append([face, u, 1.6])
	_clear_facade_near(b, face, u, 1.6, 2.4)
	_regen_body(b)
	_breach_colliders(b)
	scanner.has_breaches = true
	Fx.debris(self, b.lot * Vector3(u, 1.5, face * b.depth * 0.5), b.facade_colour, 24, 0.5, 8.0)
	camera_rig.shake(0.6)
	session.say("The wall's blown open!")
	if b.alarm_armed:
		trigger_alarm(b)


## Colliders for a breached building: outer walls with a gap where the
## hole is, interior partitions, and a solid block above the ground floor.
func _breach_colliders(b: BuildingData) -> void:
	var body := b.body
	for c in body.get_children():
		if c is CollisionShape3D:
			body.remove_child(c)
			c.queue_free()
	var w := b.width - 0.15
	var d := b.depth
	var h := b.height
	var t := 0.5
	var off := Vector3(0, -h * 0.5, 0)       # lot-local -> body-local
	var add := func(centre: Vector3, size: Vector3) -> void:
		if size.x > 0.05 and size.y > 0.05 and size.z > 0.05:
			var cs := CollisionShape3D.new()
			var bs := BoxShape3D.new()
			bs.size = size
			cs.shape = bs
			cs.position = centre + off
			body.add_child(cs)
	var f := b.breach_face
	var hole_l := b.breach_u - 1.6
	var hole_r := b.breach_u + 1.6
	# Wall with the hole.
	add.call(Vector3((-w * 0.5 + hole_l) * 0.5, h * 0.5, f * (d * 0.5 - t * 0.5)), Vector3(hole_l + w * 0.5, h, t))
	add.call(Vector3((hole_r + w * 0.5) * 0.5, h * 0.5, f * (d * 0.5 - t * 0.5)), Vector3(w * 0.5 - hole_r, h, t))
	add.call(Vector3(b.breach_u, (3.6 + h) * 0.5, f * (d * 0.5 - t * 0.5)), Vector3(3.2, h - 3.6, t))
	# The other walls.
	add.call(Vector3(0, h * 0.5, -f * (d * 0.5 - t * 0.5)), Vector3(w, h, t))
	add.call(Vector3(-w * 0.5 + t * 0.5, h * 0.5, 0), Vector3(t, h, d))
	add.call(Vector3(w * 0.5 - t * 0.5, h * 0.5, 0), Vector3(t, h, d))
	# Ceiling and everything above it.
	add.call(Vector3(0, (3.9 + h) * 0.5, 0), Vector3(w, h - 3.9, d))
	for seg: Array in InteriorBuilder._partitions(b, 0, b.width * 0.5 - 0.3, b.front_z() + 0.3, -b.front_z() - 0.3):
		var a2: Vector2 = seg[0]
		var c2: Vector2 = seg[1]
		var mid := (a2 + c2) * 0.5
		add.call(Vector3(mid.x, 1.8, mid.y), Vector3(maxf(absf(c2.x - a2.x), 0.15), 3.6, maxf(absf(c2.y - a2.y), 0.15)))


## Remove facade details (windows, posters) inside a new crater.
func _clear_facade_near(b: BuildingData, face: float, u: float, v: float, r: float) -> void:
	for e: Array in b.window_entries:
		var l: Vector3 = e[2]
		if not e[3] and signf(l.z) == face and Vector2(l.x - u, l.y - v).length() < r:
			e[3] = true
			var row: RowMesh = e[0]
			row.remove(e[1])
			_dirty_rows[row] = true
	var inv := b.lot.affine_inverse()
	for i in b.row.records.size():
		var rec = b.row.records[i]
		if rec == null or rec[6] != b.index or rec[7] != "decor":
			continue
		var l: Vector3 = inv * (rec[0] as Transform3D).origin
		if signf(l.z) == face and absf(absf(l.z) - b.depth * 0.5) < 0.6 and Vector2(l.x - u, l.y - v).length() < r:
			b.row.remove(i)


## Rebuild a building's main wall box with its craters: the dented faces
## become a 1 m slab of cells pushed in by up to DENT, over a solid core.
func _regen_body(b: BuildingData) -> void:
	var row := b.row
	for i in row.records.size():
		var rec = row.records[i]
		if rec != null and rec[6] == b.index and rec[7] == "body":
			row.remove(i)
	var w := b.width - 0.15
	var h := b.height
	var d := b.depth
	var tile := b.facade_tile()
	var faces := {}
	for c: Array in b.craters:
		if not faces.has(c[0]):
			faces[c[0]] = []
		faces[c[0]].append(c)
	var z0 := -d * 0.5 + (SLAB if faces.has(-1.0) else 0.0)
	var z1 := d * 0.5 - (SLAB if faces.has(1.0) else 0.0)
	var add := func(centre: Vector3, size: Vector3, col: Color, t: int) -> void:
		if size.x > 0.01 and size.y > 0.01 and size.z > 0.01:
			row.add(b.lot * Transform3D(Basis(), centre), size, col, 0.0, true, t, b.index, "body")
	if not b.breached:
		add.call(Vector3(0, h * 0.5, (z0 + z1) * 0.5), Vector3(w, h, z1 - z0), b.facade_colour, tile)
	else:
		# Hollow shell: thin walls, a ceiling over the ground floor, and the
		# upper floors left as one solid block.
		var t := 0.45
		var inner := b.facade_colour.darkened(0.25)
		if not faces.has(-1.0):
			add.call(Vector3(0, h * 0.5, z0 + t * 0.5), Vector3(w, h, t), b.facade_colour, tile)
		if not faces.has(1.0):
			add.call(Vector3(0, h * 0.5, z1 - t * 0.5), Vector3(w, h, t), b.facade_colour, tile)
		add.call(Vector3(-w * 0.5 + t * 0.5, h * 0.5, (z0 + z1) * 0.5), Vector3(t, h, z1 - z0), b.facade_colour, tile)
		add.call(Vector3(w * 0.5 - t * 0.5, h * 0.5, (z0 + z1) * 0.5), Vector3(t, h, z1 - z0), b.facade_colour, tile)
		add.call(Vector3(0, (3.9 + h) * 0.5, (z0 + z1) * 0.5), Vector3(w - 2.0 * t, h - 3.9, z1 - z0), inner, StyleKit.Tile.CONCRETE)
	for face: float in faces:
		var list: Array = faces[face]
		var outer := face * d * 0.5
		# Crater region, snapped to a 1 m grid from the wall's corner.
		var u0 := w * 0.5
		var u1 := -w * 0.5
		var v0 := h
		var v1 := 0.0
		for c: Array in list:
			u0 = minf(u0, c[1] - 3.0)
			u1 = maxf(u1, c[1] + 3.0)
			v0 = minf(v0, c[2] - 3.0)
			v1 = maxf(v1, c[2] + 3.0)
		u0 = clampf(-w * 0.5 + floorf(u0 + w * 0.5), -w * 0.5, w * 0.5)
		u1 = clampf(-w * 0.5 + ceilf(u1 + w * 0.5), -w * 0.5, w * 0.5)
		v0 = clampf(floorf(v0), 0.0, h)
		v1 = clampf(ceilf(v1), 0.0, h)
		var slab_z := outer - face * SLAB * 0.5
		# Untouched strips round the crater region.
		add.call(Vector3((-w * 0.5 + u0) * 0.5, h * 0.5, slab_z), Vector3(u0 + w * 0.5, h, SLAB), b.facade_colour, tile)
		add.call(Vector3((u1 + w * 0.5) * 0.5, h * 0.5, slab_z), Vector3(w * 0.5 - u1, h, SLAB), b.facade_colour, tile)
		add.call(Vector3((u0 + u1) * 0.5, v0 * 0.5, slab_z), Vector3(u1 - u0, v0, SLAB), b.facade_colour, tile)
		add.call(Vector3((u0 + u1) * 0.5, (v1 + h) * 0.5, slab_z), Vector3(u1 - u0, h - v1, SLAB), b.facade_colour, tile)
		# 1 m cells, dented by distance to the nearest blast.
		var cu := u0
		while cu < u1 - 0.01:
			var cw := minf(1.0, u1 - cu)
			var cv := v0
			while cv < v1 - 0.01:
				var ch := minf(1.0, v1 - cv)
				var mid := Vector2(cu + cw * 0.5, cv + ch * 0.5)
				var depth := 0.0
				for c: Array in list:
					depth = maxf(depth, DENT * (1.0 - mid.distance_to(Vector2(c[1], c[2])) / 2.6))
				if depth > 0.0:
					depth = clampf(depth + (float(hash(mid) % 100) / 100.0 - 0.5) * 0.15, 0.0, DENT)
				if b.breached and face == b.breach_face and absf(mid.x - b.breach_u) < 1.6 and mid.y < 3.6:
					cv += 1.0
					continue          # the hole you can walk through
				var thick := SLAB - depth
				var col := b.facade_colour.darkened(depth * 0.7)
				var t := tile if depth < 0.45 else StyleKit.Tile.CONCRETE
				add.call(Vector3(mid.x, mid.y, outer - face * (depth + thick * 0.5)), Vector3(cw, ch, thick), col, t)
				cv += 1.0
			cu += 1.0
		# Rubble at the foot of each crater.
		for c: Array in list:
			for k in 3:
				var off := Vector3(c[1] - 1.0 + k, 0.2, face * (d * 0.5 + 0.5 + 0.4 * k))
				add.call(off, Vector3(0.5, 0.4, 0.5), b.facade_colour.darkened(0.3), StyleKit.Tile.CONCRETE)


## A burnt patch on the ground where something blew up.
func scorch(at: Vector3) -> void:
	var mark := StyleKit.box(Vector3(4.0, 0.03, 4.0), Color("1c1a22"), 0.0, false)
	mark.position = Vector3(at.x, 0.06, at.z)
	mark.rotation.y = rng.randf() * TAU
	mark.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mark)


## A building's burglar alarm goes off: heat, chaos, people scatter.
func trigger_alarm(b: BuildingData) -> void:
	session.add_heat(1.5)
	session.add_chaos(10)
	session.say("ALARM at %s!" % (b.sign_text if b.sign_text != "" else "a house"))
	var at := b.lot * Vector3(0, b.height + 1.0, b.front_z())
	for ped in get_tree().get_nodes_in_group("spookable"):
		ped.panic_from(at, 20.0)
	if not _alarms.has(b.index):
		var label := Fx.alert_label("ALARM", StyleKit.color("heat"))
		label.font_size = 48
		label.position = at
		add_child(label)
		_alarms[b.index] = [label, 0.0]
	_alarms[b.index][1] = 8.0


func _process(delta: float) -> void:
	_update_smokers(delta)
	if not _dirty_rows.is_empty():
		var row: RowMesh = _dirty_rows.keys()[0]
		_dirty_rows.erase(row)
		row.rebuild()
	for idx: int in _alarms.keys():
		var entry: Array = _alarms[idx]
		entry[1] -= delta
		entry[0].visible = entry[1] > 0.0 and fmod(entry[1], 0.5) < 0.3
		if entry[1] <= 0.0:
			entry[0].queue_free()
			_alarms.erase(idx)
	if _blackout_left > 0.0:
		_blackout_left -= delta
		if _blackout_left <= 0.0:
			_set_power(true)
			session.say("Power restored")


func _build_ground() -> void:
	var g := StyleKit.Builder.new()
	var span := map.half * 2.0 + 120.0
	g.box(Transform3D(Basis(), Vector3(0, -0.53, 0)), Vector3(span, 1, span), StyleKit.color("pavement"), 0.0, false, StyleKit.Tile.PAVING)
	# Parks, gardens, playgrounds.
	for a: Dictionary in map.areas:
		var poly := PackedVector2Array()
		for q: Array in a.poly:
			poly.append(Vector2(q[0], q[1]))
		var tint := Color("3e7d44") if a.kind != "playground" else Color("b05a3c")
		g.polygon(poly, 0.0, tint)
	g.flush_to(self, "Ground")
	StyleKit.collider(self, Transform3D(Basis(), Vector3(0, -0.53, 0)), Vector3(span, 1, span))
	# The edge of the map: an invisible wall a little beyond the last houses.
	var h := map.half + 4.0
	for k in 4:
		var along := Vector3(1, 0, 0) if k < 2 else Vector3(0, 0, 1)
		var at := Vector3(0, 3, h * (1.0 if k % 2 == 0 else -1.0)) if k < 2 else Vector3(h * (1.0 if k % 2 == 0 else -1.0), 3, 0)
		StyleKit.collider(self, Transform3D(Basis(), at), Vector3(1, 6, 1) + along * (h * 2.0))


## Tarmac, kerbs and centre lines for every street on the map.
func _build_streets() -> void:
	var tarmac := StyleKit.Builder.new()
	for r in map.roads:
		var w := r.width
		for i in r.pts.size() - 1:
			var a := r.pts[i]
			var b := r.pts[i + 1]
			var seg := b - a
			var L := seg.length()
			if L < 0.05:
				continue
			var basis := Basis.looking_at(seg / L, Vector3.UP)
			tarmac.box(Transform3D(basis, (a + b) * 0.5), Vector3(w, 0.06, L + 0.05), StyleKit.color("road"), 0.0, false, StyleKit.Tile.ASPHALT)
			# Bends: a square patch at each joint so the tarmac has no gaps.
			if i > 0:
				var prev := (a - r.pts[i - 1]).normalized()
				var turn := Basis.looking_at((prev + seg / L).normalized() if (prev + seg / L).length() > 0.01 else seg / L, Vector3.UP)
				tarmac.box(Transform3D(turn, a), Vector3(w, 0.06, w * 0.6), StyleKit.color("road"), 0.0, false, StyleKit.Tile.ASPHALT)
		# Kerbs and a dashed centre line, except across junction mouths.
		var step := 2.0
		var s := step * 0.5
		var k := 0
		while s < r.length:
			var smp := r.sample(s)
			var basis := Basis.looking_at(smp[1], Vector3.UP)
			for side in [-1.0, 1.0]:
				var kp := r.offset(s, side * (w * 0.5 + 0.2))
				if not _on_other_road(kp, r, 0.3):
					_street.box(Transform3D(basis, kp + Vector3.UP * 0.08), Vector3(0.45, 0.22, step + 0.1),
						StyleKit.color("kerb"), 0.0, false, StyleKit.Tile.CONCRETE)
			if k % 3 == 0 and w >= 7.0 and not r.get_meta("oneway") and not _on_other_road(smp[0], r, -0.5):
				_street.box(Transform3D(basis, smp[0] + Vector3.UP * 0.04), Vector3(0.18, 0.02, 2.4), StyleKit.color("zebra"), 0.0, false)
			s += step
			k += 1
	tarmac.flush_to(self, "Roads")


func _spawn_traffic() -> void:
	# Mostly on the main roads, where London's traffic actually is.
	var main: Array[StreetMap.Lane] = []
	var side_streets: Array[StreetMap.Lane] = []
	for lane in map.lanes:
		if lane.path.length < 12.0:
			continue
		if lane.road.kind in ["trunk", "primary", "tertiary"]:
			main.append(lane)
		else:
			side_streets.append(lane)
	var kinds: Array[int] = [2, 1, 1, 0, 0, 0, 1, 0, 0, 2, 0, 0]
	var used := {}
	for i in car_count:
		var pool := main if (i % 4 != 3 or side_streets.is_empty()) else side_streets
		var lane: StreetMap.Lane = pool[(i * 7 + rng.randi() % 5) % pool.size()]
		var at := rng.randf_range(2.0, lane.path.length - 2.0)
		# Don't stack two cars on one spot.
		var key := "%d_%d" % [map.lanes.find(lane), int(at / 10.0)]
		if used.has(key):
			at = fmod(at + 10.0, lane.path.length)
		used[key] = true
		var car := CarScript.new()
		car.kind = kinds[i % kinds.size()]
		car.name = "Car_%02d" % i
		traffic_root.add_child(car)
		car.global_position = lane.path.sample(at)[0] + Vector3.UP * 0.05
		car.agent.assign_lane(lane, at)
		car.global_position = car.agent.move_along_lane(0.0)
		car.call("_face_along_lane")
		car.reset_physics_interpolation()


func _spawn_pedestrians() -> void:
	var walks := map.walk_roads()
	for i in pedestrian_count:
		var road: StreetMap.StreetPath = walks[(i * 5 + rng.randi() % 3) % walks.size()]
		var ped := PedScript.new()
		ped.name = "Ped_%02d" % i
		ped.world = self
		ped.path = road
		ped.s = rng.randf_range(0.0, road.length)
		ped.side = (road.width * 0.5 + StreetMap.PAVEMENT_WALK) * (1.0 if i % 2 == 0 else -1.0)
		ped.direction = 1.0 if rng.randf() < 0.5 else -1.0
		add_child(ped)


## Pedestrian crossing lights on the main roads, a little before the big
## junctions (Camden Road / York Way / Brecknock Road).
func _build_traffic_lights() -> void:
	var placed: Array[Vector3] = []
	for lane in map.lanes:
		if placed.size() >= 8:
			break
		if not lane.road.kind in ["trunk", "primary"] or lane.path.length < 25.0:
			continue
		var j: Dictionary = map.junctions.get(lane.to_node, {})
		if j.is_empty() or j.degree < 3:
			continue
		var s := lane.path.length - 6.0
		var smp := lane.path.sample(s)
		if placed.any(func(q: Vector3) -> bool: return q.distance_to(smp[0]) < 18.0):
			continue
		placed.append(smp[0])
		var road := lane.road
		var rh := road.nearest(smp[0])
		var light: Node3D = LightScript.new()
		light.name = "CrossingLight_%d" % lights.size()
		# On the kerb, on the driver's side (the left).
		light.position = smp[0] + Vector3.UP.cross(smp[1]).normalized() * (road.width * 0.25 + 1.4)
		light.rotation.y = atan2(-smp[1].x, -smp[1].z)
		add_child(light)
		light.stop_point = lane.path.sample(s - 1.5)[0]
		light.stop_dir = smp[1]
		light.road_half_width = road.width * 0.25 + 0.5
		light.set_meta("lane", lane)
		light.set_meta("stop_s", s - 1.5)
		lights.append(light)
		# Bollards on both kerbs at the crossing.
		for edge in [-1.0, 1.0]:
			for k in 3:
				var bs := rh.x - 2.0 + k * 2.0
				_prop("bollard", road.offset(bs, edge * (road.width * 0.5 + KERB_OUT)), road.sample(bs)[1])
		# Zebra stripes across the whole road just past the light.
		var stripe_basis := Basis.looking_at(smp[1], Vector3.UP)
		var steps := int(road.width / 1.1)
		for k in range(-steps / 2, steps / 2 + 1):
			_street.box(Transform3D(stripe_basis, road.offset(rh.x, k * 1.1) + Vector3.UP * 0.04),
				Vector3(0.55, 0.02, 3.0), StyleKit.color("zebra"), 0.0, false)


# --------------------------------------------------------------------------
# Buildings
# --------------------------------------------------------------------------

## Every footprint on the map, merged into one mesh (+ lit windows) per
## 60 m cell so the whole area draws in a few dozen calls.
func _build_buildings() -> void:
	var cells := {}
	for d: Dictionary in map.buildings:
		var c: Array = d.c
		var key := Vector2i(floori(c[0] / 60.0), floori(c[1] / 60.0))
		if not cells.has(key):
			cells[key] = []
		cells[key].append(d)
	var keys := cells.keys()
	keys.sort()
	for key: Vector2i in keys:
		var solid := RowMesh.new()
		var lit := RowMesh.new()
		var row := Node3D.new()
		row.name = "Block_%d_%d" % [key.x, key.y]
		add_child(row)
		for d: Dictionary in cells[key]:
			_add_map_building(row, solid, lit, d)
		solid.flush_to(row, "Buildings", true)
		var lit_mi := lit.flush_to(row, "LitWindows", true)
		if lit_mi:
			_lit_meshes.append(lit_mi)


func _add_map_building(row: Node3D, solid: RowMesh, lit: RowMesh, d: Dictionary) -> void:
	var style: String = d.get("style", "terrace")
	var levels: int = int(d.levels) if d.levels != null else _default_levels(style)
	levels = clampi(levels, 1, 7)
	if style == "garage":
		levels = 1
	var h := BuildingData.floor_top(levels - 1) + 0.9
	if style == "garage":
		h = 2.9
	var w: float = d.w
	var depth: float = d.d
	var force := "house"
	match style:
		"parade":
			force = d.shop if d.shop != "" else PARADE_FILL[rng.randi() % PARADE_FILL.size()]
		"modern":
			force = "cowork"
	var data := BuildingData.roll(rng, w, depth, h, force)
	data.style = style
	data.roof_levels = int(d.get("roof_levels", 0))
	data.floors = levels
	data.lot = Transform3D(Basis(Vector3.UP, d.yaw), Vector3(d.c[0], 0, d.c[1]))
	data.index = buildings.size()
	data.set_meta("street", d.street)
	buildings.append(data)
	_build_building(row, solid, lit, data)


## Shops for parade units the map doesn't name a business for.
const PARADE_FILL := ["vintage", "cafe", "takeaway", "records", "grocer", "barber", "tattoo",
	"comics", "guitars", "pub", "vinyl", "piercing", "restaurant", "pub"]

const STOCK_BRICK: Array[Color] = [Color("c9ad78"), Color("bfa071"), Color("d2b98a"), Color("b39565")]
const STUCCO: Array[Color] = [Color("f1ece0"), Color("efe4c9"), Color("e6e1d6"), Color("f3e8d2")]
const PAINTED: Array[Color] = [Color("f2efe8"), Color("9fb3c8"), Color("e7b9b0"), Color("b8d4c0"), Color("e9d9a6"), Color("c7c2d6")]
const ESTATE_BRICK: Array[Color] = [Color("8a4a36"), Color("7a4030"), Color("9a5a40"), Color("6f4a3a")]
const TRIM := Color("f4f1ea")
const SLATE := Color("4a4f5c")
const RAILING := Color("1d3b2a")
const CHIMNEY_POT := Color("c06a3a")
const CONCRETE := Color("bdb8ad")


func _default_levels(style: String) -> int:
	match style:
		"parade", "villa":
			return 3
		"terrace":
			return 3 if rng.randf() < 0.65 else 2
		"estate":
			return 4
		"modern":
			return 2
	return 1


func _build_building(row: Node3D, solid: RowMesh, lit: RowMesh, b: BuildingData) -> void:
	var lot := b.lot
	var w := b.width
	var h := b.height
	var d := b.depth
	var fz := b.front_z()
	var facade := _facade_colour(b)
	var body := lot * Transform3D(Basis(), Vector3(0, h * 0.5, 0))
	b.row = solid
	b.lit_row = lit
	b.facade_colour = facade
	solid.owner = b.index
	lit.owner = b.index
	solid.kind = "body"
	solid.box(body, Vector3(w - 0.15, h, d), facade, 0.0, true, b.facade_tile())
	solid.kind = "decor"
	b.body = StyleKit.collider(row, body, Vector3(w - 0.15, h, d))
	if b.floors > 1:
		# One hit area over the upper facade: shots and blasts break windows.
		var fd := Damageable.new()
		fd.max_hp = 1e9
		fd.auto_aim = false
		fd.immune.assign(["taser", "melee", "emp", "vehicle"])
		fd.box_half = Vector3(w * 0.5, (h - 4.0) * 0.5, 0.4)
		fd.radius = w * 0.5
		fd.position = Vector3(0, 2.0, -d * 0.5)
		fd.handler = FacadeHandler.new(self, b)
		fd.is_facade = true
		b.body.add_child(fd)
		b.facade_dmg = fd

	match b.style:
		"parade":
			_style_parade(row, solid, lit, b)
		"villa":
			_style_villa(solid, lit, b)
		"estate":
			_style_estate(solid, lit, b)
		"modern":
			_style_modern(solid, lit, b)
		"garage":
			_style_garage(solid, b)
		_:
			_style_terrace(solid, lit, b)
	if b.doors.is_empty():
		b.doors.append(Transform3D(Basis(), Vector3(0, 0, fz)))

	# Hackable way in, and hackable windows.
	var entrance: Node3D = EntranceScript.new()
	entrance.building = b
	entrance.world = self
	entrance.transform = lot * b.doors[0]
	row.add_child(entrance)
	var win: Node3D = WindowScript.new()
	win.building = b
	win.world = self
	win.transform = lot * Transform3D(Basis(), Vector3(0, 5.6 if b.floors > 1 else 1.7, fz - 0.3))
	row.add_child(win)

	# Fly-posters on parades and estates.
	if b.style in ["parade", "estate", "garage"] and rng.randf() < 0.35:
		var px := (w * 0.5 - 0.55) * (1.0 if rng.randf() < 0.5 else -1.0)
		var poster: int = StyleKit.Tile.POSTER_A + rng.randi() % 4
		solid.box(lot * Transform3D(Basis(), Vector3(px, 1.6, fz - 0.03)), Vector3(0.8, 1.1, 0.06),
			Color.WHITE, 0.0, true, poster)


## Wall colour (and brick or render) for the building's style.
func _facade_colour(b: BuildingData) -> Color:
	match b.style:
		"parade":
			if rng.randf() < 0.5:
				b.tile_override = StyleKit.Tile.BRICK
				return STOCK_BRICK[rng.randi() % STOCK_BRICK.size()]
			b.tile_override = StyleKit.Tile.RENDER
			return PAINTED[rng.randi() % PAINTED.size()]
		"villa":
			b.tile_override = StyleKit.Tile.RENDER
			return STUCCO[rng.randi() % STUCCO.size()]
		"estate":
			b.tile_override = StyleKit.Tile.BRICK
			return ESTATE_BRICK[rng.randi() % ESTATE_BRICK.size()]
		"modern":
			b.tile_override = StyleKit.Tile.RENDER
			return Color("a7adb3")
		"garage":
			b.tile_override = StyleKit.Tile.CONCRETE
			return Color("8d877d")
	b.tile_override = StyleKit.Tile.BRICK
	if rng.randf() < 0.15:
		return Color("a0543c")       # the odd red-brick house
	return STOCK_BRICK[rng.randi() % STOCK_BRICK.size()]


func _t(x: float, y: float, z: float) -> Transform3D:
	return Transform3D(Basis(), Vector3(x, y, z))


## A sash window on the front wall: surround, glass (lit or dark, and
## breakable), sill, and an optional hood ("cornice" or "pediment").
## `out` pushes it forward (bay windows).
func _sash(b: BuildingData, solid: RowMesh, lit: RowMesh, x: float, y: float, size: Vector2,
		frame: Color, hood := "", out := 0.0) -> void:
	var lot := b.lot
	var fz := b.front_z() - out
	solid.box(lot * _t(x, y, fz - 0.04), Vector3(size.x + 0.28, size.y + 0.28, 0.1), frame)
	var t := lot * _t(x, y, fz - 0.1)
	var on := rng.randf() < 0.35
	var target: RowMesh = lit if on else solid
	target.kind = "window"
	if on:
		lit.box(t, Vector3(size.x, size.y, 0.08), StyleKit.color("window_lit"), 0.6, true, StyleKit.Tile.SASH_WINDOW)
	else:
		solid.box(t, Vector3(size.x, size.y, 0.08), Color("8a8fb8"), 0.0, true, StyleKit.Tile.SASH_WINDOW)
	target.kind = "decor"
	b.window_entries.append([target, target.last_index(), Vector3(x, y, fz), false])
	b.windows.append(Transform3D(Basis(), Vector3(x, y, fz)))
	solid.box(lot * _t(x, y - size.y * 0.5 - 0.16, fz - 0.14), Vector3(size.x + 0.45, 0.1, 0.24), frame)
	match hood:
		"cornice":
			solid.box(lot * _t(x, y + size.y * 0.5 + 0.24, fz - 0.15), Vector3(size.x + 0.55, 0.14, 0.26), frame)
		"pediment":
			for s in [-1.0, 1.0]:
				var tilt := Transform3D(Basis(Vector3(0, 0, 1), -s * 0.42), Vector3(x + s * (size.x * 0.25 + 0.1), y + size.y * 0.5 + 0.38, fz - 0.15))
				solid.box(lot * tilt, Vector3(size.x * 0.5 + 0.45, 0.12, 0.26), frame)


## Upper-floor windows in rows, `cols` across.
func _upper_rows(b: BuildingData, solid: RowMesh, lit: RowMesh, cols: int, size: Vector2,
		frame: Color, hoods: Array) -> void:
	var w := b.width
	for f in range(1, b.floors):
		var y := BuildingData.floor_base(f) + 1.6
		var hood: String = hoods[mini(f - 1, hoods.size() - 1)]
		for c in cols:
			_sash(b, solid, lit, (c - (cols - 1) * 0.5) * (w / cols), y, size, frame, hood)


func _parapet(b: BuildingData, solid: RowMesh, cornice: Color) -> void:
	var lot := b.lot
	solid.box(lot * _t(0, b.height - 0.35, b.front_z() - 0.16), Vector3(b.width + 0.02, 0.3, 0.34), cornice)
	solid.box(lot * _t(0, b.height + 0.15, 0), Vector3(b.width - 0.05, 0.3, b.depth + 0.1),
		b.facade_colour.darkened(0.35), 0.0, true, StyleKit.Tile.CONCRETE)


## A chimney stack on a party wall, with pots.
func _chimney(b: BuildingData, solid: RowMesh, x: float, z: float, base_y := -1.0) -> void:
	var lot := b.lot
	var y0 := b.height if base_y < 0.0 else base_y
	var brick: Color = STOCK_BRICK[b.seed % STOCK_BRICK.size()].darkened(0.1)
	solid.box(lot * _t(x, y0 + 0.8, z), Vector3(0.9, 1.6, 0.7), brick, 0.0, true, StyleKit.Tile.BRICK)
	solid.box(lot * _t(x, y0 + 1.66, z), Vector3(1.0, 0.12, 0.8), brick.darkened(0.2))
	for k in 2:
		solid.box(lot * _t(x - 0.2 + k * 0.4, y0 + 1.9, z), Vector3(0.2, 0.36, 0.2), CHIMNEY_POT)


## Attic storey: a slate mansard set back from the parapet, with dormers.
func _mansard(b: BuildingData, solid: RowMesh, lit: RowMesh) -> void:
	var lot := b.lot
	var w := b.width
	var top := b.height
	solid.box(lot * _t(0, top + 1.1, 0.6), Vector3(w - 0.3, 2.2, b.depth - 2.2), SLATE, 0.0, true, StyleKit.Tile.SLATE)
	var n := maxi(1, int(w / 3.2))
	for k in n:
		var x := (k - (n - 1) * 0.5) * (w / n)
		var at := lot * _t(x, top + 1.0, b.front_z() + 1.0)
		solid.box(at, Vector3(1.3, 1.6, 1.0), TRIM.darkened(0.05))
		var glass := lot * _t(x, top + 0.95, b.front_z() + 0.48)
		if rng.randf() < 0.35:
			lit.box(glass, Vector3(0.8, 1.0, 0.06), StyleKit.color("window_lit"), 0.5, true, StyleKit.Tile.SASH_WINDOW)
		else:
			solid.box(glass, Vector3(0.8, 1.0, 0.06), Color("8a8fb8"), 0.0, true, StyleKit.Tile.SASH_WINDOW)


## Shallow slate roof (front and back slopes) over wide eaves.
func _low_roof(b: BuildingData, solid: RowMesh, pitch := 0.38) -> void:
	var lot := b.lot
	var w := b.width
	var d := b.depth
	var top := b.height
	solid.box(lot * _t(0, top + 0.1, 0), Vector3(w + 0.7, 0.22, d + 0.7), TRIM.darkened(0.12))
	var half := (d + 0.6) * 0.5
	var slope := half / cos(pitch)
	var rise := half * tan(pitch) * 0.5
	for s in [-1.0, 1.0]:
		var t := Transform3D(Basis(Vector3.RIGHT, s * pitch), Vector3(0, top + 0.25 + rise, s * half * 0.5))
		solid.box(lot * t, Vector3(w + 0.5, 0.18, slope), SLATE, 0.0, true, StyleKit.Tile.SLATE)
	# Hipped ends, so there are no open gables.
	var half_w := (w + 0.6) * 0.5
	var run := minf(half_w, half)
	for s in [-1.0, 1.0]:
		var t := Transform3D(Basis(Vector3(0, 0, 1), -s * pitch), Vector3(s * (half_w - run * 0.5), top + 0.25 + run * tan(pitch) * 0.5, 0))
		solid.box(lot * t, Vector3(run / cos(pitch), 0.18, d + 0.5), SLATE, 0.0, true, StyleKit.Tile.SLATE)


## Low front wall with a gap for the gate, and railings on top.
func _front_wall(b: BuildingData, solid: RowMesh, gate_x: float, colour: Color, piers := false) -> void:
	var lot := b.lot
	var w := b.width
	var z := b.front_z() - 1.05
	for s in [-1.0, 1.0]:
		var a := -w * 0.5 if s < 0.0 else gate_x + 0.7
		var e := gate_x - 0.7 if s < 0.0 else w * 0.5
		if e - a < 0.3:
			continue
		var mid := (a + e) * 0.5
		solid.box(lot * _t(mid, 0.3, z), Vector3(e - a, 0.6, 0.28), colour, 0.0, true, StyleKit.Tile.BRICK)
		solid.box(lot * _t(mid, 1.0, z), Vector3(e - a, 0.05, 0.05), RAILING)
		var posts := maxi(2, int((e - a) / 0.9))
		for k in posts:
			solid.box(lot * _t(lerpf(a + 0.1, e - 0.1, k / float(posts - 1)), 0.8, z), Vector3(0.05, 0.45, 0.05), RAILING)
	if piers:
		for s in [-1.0, 1.0]:
			solid.box(lot * _t(gate_x + s * 0.75, 0.65, z), Vector3(0.45, 1.3, 0.45), TRIM.darkened(0.08))
			solid.box(lot * _t(gate_x + s * 0.75, 1.36, z), Vector3(0.55, 0.12, 0.55), TRIM)


## Victorian shop parade: shopfront between pilasters, flats above with
## hooded sash windows, cornice, and sometimes an attic mansard.
func _style_parade(row: Node3D, solid: RowMesh, lit: RowMesh, b: BuildingData) -> void:
	var lot := b.lot
	var w := b.width
	var fz := b.front_z()
	_build_shop_front(row, solid, lit, b)
	var pilaster := Color("2a2433") if rng.randf() < 0.5 else TRIM
	for s in [-1.0, 1.0]:
		solid.box(lot * _t(s * (w * 0.5 - 0.22), 2.0, fz - 0.14), Vector3(0.36, 4.0, 0.3), pilaster)
	solid.box(lot * _t(0, 4.18, fz - 0.2), Vector3(w, 0.24, 0.48), TRIM)
	if b.use in ["cafe", "restaurant", "grocer", "takeaway", "pub"] and rng.randf() < 0.55:
		var awning := Transform3D(Basis(Vector3.RIGHT, -0.5), Vector3(0, 3.3, fz - 0.55))
		solid.box(lot * awning, Vector3(w - 0.9, 0.08, 1.2), StyleKit.facade(rng))
	var brick := b.facade_tile() == StyleKit.Tile.BRICK
	var cols := clampi(int(w / 2.3), 1, 3)
	_upper_rows(b, solid, lit, cols, Vector2(1.0, 1.75), TRIM,
		["pediment" if not brick else "cornice", "cornice", ""])
	_parapet(b, solid, TRIM)
	if b.roof_levels > 0:
		_mansard(b, solid, lit)
	_chimney(b, solid, (w * 0.5 - 0.5) * (1.0 if b.seed % 2 == 0 else -1.0), 0.5,
		b.height + (2.2 if b.roof_levels > 0 else 0.0))


## Victorian stock-brick terrace house: stucco ground floor, panelled door
## with a fanlight, bay window, white-framed sashes, parapet and chimneys,
## low front wall with railings.
func _style_terrace(solid: RowMesh, lit: RowMesh, b: BuildingData) -> void:
	var lot := b.lot
	var w := b.width
	var fz := b.front_z()
	var stucco: Color = STUCCO[b.seed % STUCCO.size()]
	solid.box(lot * _t(0, 1.75, fz - 0.03), Vector3(w - 0.14, 3.5, 0.06), stucco, 0.0, true, StyleKit.Tile.RENDER)
	var door_x := (w * 0.5 - 1.1) * (1.0 if b.seed % 2 == 0 else -1.0)
	b.doors.append(Transform3D(Basis(), Vector3(door_x, 0, fz)))
	solid.box(lot * _t(door_x, 1.5, fz - 0.07), Vector3(1.5, 3.0, 0.1), TRIM)
	var fan := lot * _t(door_x, 2.65, fz - 0.13)
	if rng.randf() < 0.5:
		lit.box(fan, Vector3(1.0, 0.4, 0.06), StyleKit.color("window_lit"), 0.5)
	else:
		solid.box(fan, Vector3(1.0, 0.4, 0.06), Color("8a8fb8"))
	solid.box(lot * _t(door_x, 0.1, fz - 0.4), Vector3(1.5, 0.2, 0.7), Color("cfc6bd"), 0.0, true, StyleKit.Tile.CONCRETE)
	# Bay window on the other side of the door.
	if w > 4.6:
		var bay_x := -door_x * 0.45
		solid.box(lot * _t(bay_x, 1.6, fz - 0.45), Vector3(2.6, 3.2, 0.9), stucco, 0.0, true, StyleKit.Tile.RENDER)
		_sash(b, solid, lit, bay_x, 1.75, Vector2(1.6, 1.9), TRIM, "cornice", 0.9)
	var cols := clampi(int(w / 2.6), 1, 3)
	_upper_rows(b, solid, lit, cols, Vector2(1.0, 1.8), TRIM, ["cornice", ""])
	_parapet(b, solid, TRIM)
	_chimney(b, solid, w * 0.5 - 0.5, -0.5)
	_front_wall(b, solid, door_x, STOCK_BRICK[(b.seed + 1) % STOCK_BRICK.size()])


## Italianate stucco villa (Camden Road, Hilldrop Crescent): rusticated
## ground floor, columned porch up a few steps, bay window, tall sashes
## with cornices and a balustrade, wide eaves and a slate roof, front
## garden behind gate piers and a hedge.
func _style_villa(solid: RowMesh, lit: RowMesh, b: BuildingData) -> void:
	var lot := b.lot
	var w := b.width
	var fz := b.front_z()
	var stucco := b.facade_colour
	for k in 3:
		solid.box(lot * _t(0, 1.0 + k * 1.0, fz - 0.03), Vector3(w - 0.14, 0.06, 0.08), stucco.darkened(0.14))
	var door_x := (w * 0.5 - 1.6) * (1.0 if b.seed % 2 == 0 else -1.0)
	if w < 6.0:
		door_x = 0.0
	b.doors.append(Transform3D(Basis(), Vector3(door_x, 0, fz)))
	# Porch: two columns and an entablature over three steps.
	for s in [-1.0, 1.0]:
		solid.box(lot * _t(door_x + s * 0.85, 1.7, fz - 1.0), Vector3(0.3, 3.2, 0.3), TRIM)
	solid.box(lot * _t(door_x, 3.45, fz - 0.6), Vector3(2.2, 0.4, 1.3), TRIM)
	for k in 3:
		solid.box(lot * _t(door_x, 0.08 + k * 0.16, fz - 1.1 + k * 0.3), Vector3(2.0, 0.16, 0.7 - k * 0.15),
			Color("dcd6cb"), 0.0, true, StyleKit.Tile.CONCRETE)
	if w > 6.5:
		var bay_x := -door_x * 0.55
		solid.box(lot * _t(bay_x, 1.8, fz - 0.5), Vector3(3.0, 3.6, 1.0), stucco, 0.0, true, StyleKit.Tile.RENDER)
		_sash(b, solid, lit, bay_x, 1.9, Vector2(1.8, 2.0), TRIM, "cornice", 1.0)
	var cols := clampi(int(w / 2.8), 1, 4)
	for f in range(1, b.floors):
		var y := BuildingData.floor_base(f) + 1.7
		for c in cols:
			var x := (c - (cols - 1) * 0.5) * (w / cols)
			_sash(b, solid, lit, x, y, Vector2(1.05, 2.0 if f == 1 else 1.7), TRIM, "cornice" if f == 1 else "")
			if f == 1:
				solid.box(lot * _t(x, BuildingData.floor_base(1) + 0.35, fz - 0.25), Vector3(1.6, 0.6, 0.4), TRIM)
	_low_roof(b, solid)
	for s in [-1.0, 1.0]:
		_chimney(b, solid, s * (w * 0.5 - 0.6), 0.0, b.height + 0.5)
	_front_wall(b, solid, door_x, stucco.darkened(0.1), true)
	var hedge := Color("2f6b35")
	var hx := -door_x * 0.5 if door_x != 0.0 else w * 0.3
	solid.box(lot * _t(hx, 0.6, fz - 0.7), Vector3(minf(2.4, w * 0.35), 1.2, 0.6), hedge)


## Post-war council block: brown brick, concrete floor bands, rows of
## white-framed windows, sometimes deck-access walkways, flat roof with a
## lift housing.
func _style_estate(solid: RowMesh, lit: RowMesh, b: BuildingData) -> void:
	var lot := b.lot
	var w := b.width
	var fz := b.front_z()
	b.doors.append(Transform3D(Basis(), Vector3(0, 0, fz)))
	solid.box(lot * _t(0, 2.9, fz - 0.7), Vector3(2.8, 0.2, 1.4), CONCRETE)
	var decks := rng.randf() < 0.5 and b.floors > 2
	var cols := maxi(1, int(w / 2.7))
	for f in b.floors:
		var base := BuildingData.floor_base(f)
		if f > 0:
			solid.box(lot * _t(0, base, fz - 0.05), Vector3(w + 0.05, 0.28, 0.12), CONCRETE)
		for c in cols:
			var x := (c - (cols - 1) * 0.5) * (w / cols)
			if f == 0 and absf(x) < 1.6:
				continue        # the entrance
			_sash(b, solid, lit, x, base + (1.6 if f > 0 else 1.7), Vector2(1.5, 1.3), TRIM)
		if decks and f > 0:
			solid.box(lot * _t(0, base + 0.05, fz - 0.75), Vector3(w, 0.2, 1.4), CONCRETE)
			solid.box(lot * _t(0, base + 0.6, fz - 1.42), Vector3(w, 1.0, 0.08), Color("e8e4da"))
	_parapet(b, solid, CONCRETE)
	solid.box(lot * _t(w * 0.25, b.height + 1.2, 0), Vector3(3.0, 2.0, 3.0), CONCRETE.darkened(0.1), 0.0, true, StyleKit.Tile.CONCRETE)


## Offices, the school, the storage depot: render, ribbon windows.
func _style_modern(solid: RowMesh, lit: RowMesh, b: BuildingData) -> void:
	var lot := b.lot
	var w := b.width
	var fz := b.front_z()
	b.doors.append(Transform3D(Basis(), Vector3(0, 0, fz)))
	solid.box(lot * _t(0, 1.4, fz - 0.05), Vector3(3.0, 2.8, 0.1), Color("2a3340"))
	for f in b.floors:
		var y := BuildingData.floor_base(f) + (1.6 if f > 0 else 2.4)
		var size := Vector2(w - 1.2, 1.3 if f > 0 else 0.8)
		var t := lot * _t(0, y, fz - 0.06)
		var on := rng.randf() < 0.5
		var target: RowMesh = lit if on else solid
		target.kind = "window"
		target.box(t, Vector3(size.x, size.y, 0.08), StyleKit.color("window_lit") if on else Color("5d6f86"), 0.5 if on else 0.0)
		target.kind = "decor"
		b.window_entries.append([target, target.last_index(), Vector3(0, y, fz), false])
		b.windows.append(Transform3D(Basis(), Vector3(0, y, fz)))
	_parapet(b, solid, Color("8d939a"))


## A row of lock-up garages with up-and-over doors.
func _style_garage(solid: RowMesh, b: BuildingData) -> void:
	var lot := b.lot
	var w := b.width
	var fz := b.front_z()
	var n := maxi(1, int(w / 3.0))
	for k in n:
		var x := (k - (n - 1) * 0.5) * (w / n)
		solid.box(lot * _t(x, 1.05, fz - 0.05), Vector3(w / n - 0.5, 2.1, 0.08),
			[Color("6d7a8a"), Color("9a8f7a"), Color("4f6b5a"), Color("8a5a4a")][(b.seed + k) % 4], 0.0, true, StyleKit.Tile.CORRUGATED)
	b.doors.append(Transform3D(Basis(), Vector3(0, 0, fz)))
	solid.box(lot * _t(0, b.height + 0.08, 0), Vector3(w + 0.2, 0.16, b.depth + 0.2), Color("5a5650"))


func _build_shop_front(row: Node3D, solid: StyleKit.Builder, lit: StyleKit.Builder, b: BuildingData) -> void:
	var lot := b.lot
	var w := b.width
	var fz := b.front_z()
	solid.box(lot * Transform3D(Basis(), Vector3(0, 3.5, fz - 0.15)), Vector3(w - 0.6, 1.0, 0.35),
		StyleKit.facade(rng), 0.0, true, StyleKit.Tile.SIGN_FRAME)
	if b.sign_text != "":
		var label := Label3D.new()
		label.text = b.sign_text
		label.font_size = 96 if b.sign_text.length() < 9 else 72
		label.pixel_size = 0.008
		label.outline_size = 18
		label.modulate = Color("fff6e0")
		label.outline_modulate = StyleKit.color("ink")
		label.transform = lot * Transform3D(Basis(Vector3.UP, PI), Vector3(0, 3.5, fz - 0.36))
		label.shaded = false
		row.add_child(label)

	var glass_size := Vector3(w - 1.6, 2.1, 0.12)
	solid.box(lot * Transform3D(Basis(), Vector3(0, 1.4, fz - 0.02)), Vector3(w - 1.6, 2.1, 0.08), StyleKit.color("window_dark"))
	# Warm light (or neon colour) spilling out of open shops onto the pavement.
	if pools and rng.randf() < 0.85:
		var spill: Color = [Color("ffb25c"), Color("ff4fa3"), Color("4cd6ff"), Color("ffd23f")][rng.randi() % 4]
		pools.add(lot * Vector3(0, 0, fz - 2.2), spill, 3.6, 0.45)
	# Some shops are closed. The Entrance node draws the shutter and the
	# shopfront glass (so the glass can be shot out).
	b.shuttered = rng.randf() < 0.2 and b.use != "bank"
	b.doors.append(Transform3D(Basis(), Vector3(0, 0, fz)))
	if b.use in SMOKING_VENUES and not b.shuttered:
		venues.append(b)

	# Contactless card readers at cafes and takeaways (hack: drain the till).
	if b.use in ["cafe", "takeaway"] and _readers < 6:
		_readers += 1
		_props.box(lot * Transform3D(Basis(), Vector3(-w * 0.5 + 1.0, 0.5, fz - 0.7)), Vector3(0.5, 1.0, 0.5), Color("8d6e63"), 0.0, true, StyleKit.Tile.BOARDS)
		var reader: Node3D = ReaderScript.new()
		reader.transform = lot * Transform3D(Basis(), Vector3(-w * 0.5 + 1.0, 1.0, fz - 0.7))
		row.add_child(reader)

	# Cash machines: always at a bank, sometimes elsewhere.
	if b.use == "bank" or (rng.randf() < 0.15 and w > 7.0):
		var atm: Node3D = AtmScript.new()
		atm.transform = lot * Transform3D(Basis(), Vector3(w * 0.5 - 1.0, 0, fz - 0.15))
		row.add_child(atm)

	# Now and then, a giant boot over the shop: Camden's oversized signage.
	if rng.randf() < 0.12:
		var boot := lot * Transform3D(Basis(), Vector3(rng.randf_range(-w * 0.2, w * 0.2), 5.2, fz - 1.3))
		var leather := Color("161320")
		solid.box(boot * Transform3D(Basis(), Vector3(0, 1.3, 0)), Vector3(1.6, 2.6, 1.6), leather)
		solid.box(boot * Transform3D(Basis(), Vector3(0, 0.5, -0.7)), Vector3(1.6, 1.0, 3.0), leather)
		solid.box(boot * Transform3D(Basis(), Vector3(0, 0.0, -0.7)), Vector3(1.75, 0.3, 3.15), Color("f4efe6"))
		solid.box(boot * Transform3D(Basis(), Vector3(0, 1.6, -0.82)), Vector3(0.5, 1.8, 0.1), Color("ff3355"))


## Now and then someone steps out of a bar, restaurant or cafe near you for
## a smoke. Only near the player, a handful at a time.
func _update_smokers(delta: float) -> void:
	_smoker_timer -= delta
	if _smoker_timer > 0.0 or player == null or venues.is_empty():
		return
	_smoker_timer = 2.5
	var me := player.global_position
	var alive := get_tree().get_nodes_in_group("smokers")
	for s in alive:
		if (s as Node3D).global_position.distance_to(me) > SMOKER_RANGE + 40.0:
			s.queue_free()
	if alive.size() >= MAX_SMOKERS or rng.randf() > 0.4:
		return
	var near := venues.filter(func(b: BuildingData) -> bool:
		return not b.shuttered and not b.breached and b.lot.origin.distance_to(me) < SMOKER_RANGE)
	if near.is_empty():
		return
	var venue: BuildingData = near[rng.randi() % near.size()]
	spawn_smokers(venue, 2 if rng.randf() < 0.3 else 1)


## Put `count` smokers outside `b`'s shopfront. Returns them.
func spawn_smokers(b: BuildingData, count := 1) -> Array:
	var out := []
	var fz := b.front_z()
	for k in count:
		var side := 1.0 if (k + b.seed) % 2 == 0 else -1.0
		var spot := b.lot * Vector3(side * maxf(0.6, b.width * 0.5 - 0.8), 0.0, fz - 1.3 - k * 0.15)
		var taken := false
		for s in get_tree().get_nodes_in_group("smokers"):
			if (s as Node3D).global_position.distance_to(spot) < 0.9:
				taken = true
		if taken:
			continue
		var smoker: Node3D = SmokerScript.new()
		smoker.building = b
		add_child(smoker)
		smoker.global_position = spot
		var street: Vector3 = b.lot.basis * Vector3(-side * 0.6, 0, -1)
		smoker.face(street.normalized())
		out.append(smoker)
	return out


## Lamps, trees, bins, benches and phone boxes along every pavement, plus a
## street-name plate per street.
func _build_street_props() -> void:
	var named := {}
	for r in map.walk_roads():
		var s := 7.0
		var i := 0
		while s < r.length - 4.0:
			for side in [1.0, -1.0]:
				var smp := r.sample(s)
				var kerb := pavement_point(r, s, side, KERB_OUT)
				if _on_other_road(kerb, r, 1.0):
					continue
				if (i + (0 if side > 0.0 else 1)) % 2 == 0:
					_props.box(Transform3D(Basis(), kerb + Vector3.UP * 2.5), Vector3(0.22, 5.0, 0.22), StyleKit.color("pole"))
					var lamp: Node3D = LampScript.new()
					lamp.position = kerb
					lamp.pool = pools.add(kerb, Color("ffae55"), 6.5, 0.6)
					lamp.pools = pools
					add_child(lamp)
				else:
					var roll := rng.randf()
					var at := pavement_point(r, s, side, 2.2)
					if roll < 0.4:
						_tree(at)
					elif roll < 0.85:
						_prop("bin" if roll < 0.68 else "bench", at, smp[1])
					elif _phone_boxes < 4:
						_phone_boxes += 1
						_prop("phone_box", pavement_point(r, s, side, 2.4), smp[1])
			s += 22.0
			i += 1
		if r.name != "" and (not named.has(r.name) or (named[r.name] as StreetMap.StreetPath).length < r.length):
			named[r.name] = r
	for street_name: String in named:
		var r: StreetMap.StreetPath = named[street_name]
		var p := pavement_point(r, r.length * 0.5, 1.0, 2.6)
		_props.box(Transform3D(Basis(), p + Vector3.UP * 1.4), Vector3(0.15, 2.8, 0.15), StyleKit.color("pole"))
		var plate := Label3D.new()
		plate.text = street_name.to_upper()
		plate.font_size = 48
		plate.pixel_size = 0.01
		plate.outline_size = 10
		plate.modulate = StyleKit.color("ink")
		plate.outline_modulate = Color("f4efe6")
		plate.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
		plate.position = p + Vector3.UP * 3.1
		add_child(plate)


func _tree(pos: Vector3) -> void:
	_props.box(Transform3D(Basis(), pos + Vector3.UP * 1.2), Vector3(0.45, 2.4, 0.45), StyleKit.color("trunk"))
	var top: Node3D = CanopyScript.new()
	top.kind = "tree"
	top.colour = StyleKit.color("tree")
	top.position = pos
	add_child(top)


## A breakable bit of street furniture facing along the road.
func _prop(kind: String, at: Vector3, along: Vector3) -> void:
	var p: Node3D = PropScript.new()
	p.kind = kind
	p.position = at
	p.rotation.y = atan2(-along.x, -along.z)
	add_child(p)


## Junction boxes and hydrants on the pavements.
func _build_devices() -> void:
	var walks := map.walk_roads()
	walks.sort_custom(func(a: StreetMap.StreetPath, b: StreetMap.StreetPath) -> bool: return a.length > b.length)
	for k in 3:
		var r: StreetMap.StreetPath = walks[k % walks.size()]
		var s := r.length * (0.35 + 0.2 * k)
		var box: Node3D = JunctionScript.new()
		box.world = self
		box.position = pavement_point(r, s, -1.0 if k % 2 == 0 else 1.0, 2.6)
		var t: Vector3 = r.sample(s)[1]
		box.rotation.y = atan2(t.z, -t.x)
		add_child(box)
	for k in 8:
		var r: StreetMap.StreetPath = walks[(k * 3) % walks.size()]
		var s := r.length * (0.2 + 0.07 * k)
		var hydrant: Node3D = HydrantScript.new()
		hydrant.position = pavement_point(r, s, 1.0 if k % 2 == 0 else -1.0, 0.9)
		hydrant.road_dir = (r.sample(s)[0] - hydrant.position).normalized()
		add_child(hydrant)


## Start on the Camden Road pavement, at the N7 0HR end of the block.
func _spawn_point() -> Vector3:
	# Web builds: ?at=x,z in the page address starts you there (for checking
	# other streets).
	if OS.has_feature("web"):
		var at = JavaScriptBridge.eval("new URLSearchParams(location.search).get('at') || ''")
		var parts := str(at).split(",")
		if parts.size() == 2 and parts[0].is_valid_float() and parts[1].is_valid_float():
			return Vector3(parts[0].to_float(), 0, parts[1].to_float())
	var best := Vector3(0, 0, 0)
	var best_d := INF
	for r in map.roads:
		if r.name != "Camden Road":
			continue
		var v := r.nearest(Vector3.ZERO)
		if v.z < best_d:
			best_d = v.z
			best = pavement_point(r, v.x, 1.0 if v.y >= 0.0 else -1.0)
	return best


func _build_player_and_camera() -> void:
	player = PlayerScript.new()
	player.name = "Player"
	player.position = _spawn_point() + Vector3.UP * 0.2
	camera_rig = IsoCameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(player)
	add_child(camera_rig)
	player.set("_rig", camera_rig)
	camera_rig.set("_target", player)
	camera_rig.snap_to(deg_to_rad(45.0))
