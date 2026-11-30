extends Node3D
## One block of Camden, built from code from a fixed seed.
## A one-way RoadGenerator loop runs round painted shopfronts with a market
## yard in the middle. Hackable devices are scattered through it.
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

const MAX_CRATERS_PER_BUILDING := 3
const MAX_CRATERS_PER_ROW := 12
const MAX_WALL_MARKS := 6
const SLAB := 1.0          # wall thickness that craters can dent into
const DENT := 0.8          # deepest dent (never through the slab)

## Loop centreline: a rounded rectangle, half-size A x B, corner radius R.
const A := 58.0
const B := 36.0
const R := 16.0
const LANE_WIDTH := 4.0
const SHOULDER := 1.0
const ROAD_HALF := LANE_WIDTH + SHOULDER          # two lanes, one way
const PAVEMENT := 5.0
const FRONT := ROAD_HALF + PAVEMENT                 # building line from centreline


@export var world_seed := 1975
@export var car_count := 11
@export var pedestrian_count := 18

var rng := RandomNumberGenerator.new()
var low_spec := false
var session: Session
var road_manager: RoadManager
var road_container: RoadContainer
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
## +1 if AI lanes run in the direction of increasing loop distance, else -1.
var traffic_sign := 1.0

var _env: Environment
var _sun: DirectionalLight3D
var _lit_meshes: Array[MeshInstance3D] = []   # hidden during a blackout
var _blackout_left := 0.0
var _street := StyleKit.Builder.new()           # kerbs, paint (no x-ray)
var _props := StyleKit.Builder.new()            # poles, trunks, stall counters
var _dirty_rows := {}                            # RowMesh -> true, rebuilt one per frame
var _phone_boxes := 0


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
	_build_environment()
	_build_ground()
	_build_road()
	_build_road_paint()
	_build_buildings()
	_build_market()
	_build_bridge()
	_build_street_props()
	_build_devices()
	_build_player_and_camera()
	# RoadGenerator finishes lane setup over the next frames.
	await get_tree().process_frame
	await get_tree().physics_frame
	_detect_traffic_direction()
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
# Loop geometry
# --------------------------------------------------------------------------

func loop_length() -> float:
	return 4.0 * (A - R) + 4.0 * (B - R) + TAU * R


## Position and travel tangent at distance s along the loop.
func loop_sample(s: float) -> Array[Vector3]:
	s = fposmod(s, loop_length())
	var lx := 2.0 * (A - R)
	var lz := 2.0 * (B - R)
	var arc := PI * 0.5 * R
	var segments := [
		["line", Vector3(-(A - R), 0, -B), Vector3.RIGHT, lx],
		["arc", Vector3(A - R, 0, -(B - R)), -PI * 0.5, arc],
		["line", Vector3(A, 0, -(B - R)), Vector3.BACK, lz],
		["arc", Vector3(A - R, 0, B - R), 0.0, arc],
		["line", Vector3(A - R, 0, B), Vector3.LEFT, lx],
		["arc", Vector3(-(A - R), 0, B - R), PI * 0.5, arc],
		["line", Vector3(-A, 0, B - R), Vector3.FORWARD, lz],
		["arc", Vector3(-(A - R), 0, -(B - R)), PI, arc],
	]
	for seg: Array in segments:
		var seg_len: float = seg[3]
		if s <= seg_len:
			if seg[0] == "line":
				var dir: Vector3 = seg[2]
				return [seg[1] + dir * s, dir]
			var angle: float = seg[2] + s / R
			var centre: Vector3 = seg[1]
			return [centre + Vector3(cos(angle), 0, sin(angle)) * R, Vector3(-sin(angle), 0, cos(angle))]
		s -= seg_len
	return [Vector3(-(A - R), 0, -B), Vector3.RIGHT]


## Offset sideways from the centreline. +side = outer edge of the loop.
func loop_offset(s: float, side: float) -> Vector3:
	var sample := loop_sample(s)
	return sample[0] + Vector3.UP.cross(sample[1]).normalized() * side


## Street and district for the HUD's location readout: [street, district].
const PLACE_NAMES := [
	["CAMDEN HIGH STREET", "CAMDEN TOWN"],
	["PARKWAY", "CAMDEN TOWN"],
	["CHALK FARM ROAD", "CHALK FARM"],
	["JAMESTOWN ROAD", "CAMDEN LOCK"],
]


func place_name(pos: Vector3) -> Array:
	if absf(pos.x) < A - ROAD_HALF - 1.0 and absf(pos.z) < B - ROAD_HALF - 1.0:
		return ["CAMDEN MARKET", "CAMDEN LOCK"]
	var nx := pos.x / A
	var nz := pos.z / B
	if absf(nz) >= absf(nx):
		return PLACE_NAMES[0] if nz < 0.0 else PLACE_NAMES[2]
	return PLACE_NAMES[1] if nx > 0.0 else PLACE_NAMES[3]


func _loop_key_distances() -> Array[float]:
	var out: Array[float] = []
	var cursor := 0.0
	var arc := PI * 0.5 * R
	for length in [2.0 * (A - R), arc, 2.0 * (B - R), arc, 2.0 * (A - R), arc, 2.0 * (B - R), arc]:
		out.append(cursor)
		out.append(cursor + length * 0.5)
		cursor += length
	return out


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
		for ped in get_tree().get_nodes_in_group("pedestrians"):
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
	for ped in get_tree().get_nodes_in_group("pedestrians"):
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
	for ped in get_tree().get_nodes_in_group("pedestrians"):
		ped.panic_from(at, 20.0)
	if not _alarms.has(b.index):
		var label := Fx.alert_label("ALARM", StyleKit.color("heat"))
		label.font_size = 48
		label.position = at
		add_child(label)
		_alarms[b.index] = [label, 0.0]
	_alarms[b.index][1] = 8.0


func _process(delta: float) -> void:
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
	g.box(Transform3D(Basis(), Vector3(0, -0.53, 0)), Vector3(420, 1, 420), StyleKit.color("pavement"), 0.0, false, StyleKit.Tile.PAVING)
	g.flush_to(self, "Ground")
	StyleKit.collider(self, Transform3D(Basis(), Vector3(0, -0.53, 0)), Vector3(420, 1, 420))


# --------------------------------------------------------------------------
# Road + traffic
# --------------------------------------------------------------------------

func _build_road() -> void:
	road_manager = RoadManager.new()
	road_manager.name = "RoadManager"
	add_child(road_manager)

	var mat := StandardMaterial3D.new()
	mat.albedo_color = StyleKit.color("road")
	mat.roughness = 1.0
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_TOON
	mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED

	road_container = RoadContainer.new()
	road_container.name = "CamdenLoop"
	road_container.generate_ai_lanes = true
	road_container.material_resource = mat
	road_manager.add_child(road_container)

	var points: Array[RoadPoint] = []
	var dists := _loop_key_distances()
	for i in dists.size():
		var sample := loop_sample(dists[i])
		var rp := RoadPoint.new()
		rp.name = "RP_%02d" % i
		var z: Vector3 = sample[1]
		rp.transform = Transform3D(Basis(Vector3.UP.cross(z).normalized(), Vector3.UP, z), sample[0])
		rp.traffic_dir = [RoadPoint.LaneDir.FORWARD, RoadPoint.LaneDir.FORWARD]
		rp.lane_width = LANE_WIDTH
		rp.shoulder_width_l = SHOULDER
		rp.shoulder_width_r = SHOULDER
		rp.gutter_profile = Vector2(0.3, -0.04)
		rp.alignment = RoadPoint.Alignment.GEOMETRIC
		road_container.add_child(rp)
		points.append(rp)

	# Bezier handles: a third of the distance to each neighbour keeps the
	# straights straight and the quarter-circle corners round.
	var total := loop_length()
	for i in points.size():
		var prev_d := dists[(i - 1 + dists.size()) % dists.size()]
		var next_d := dists[(i + 1) % dists.size()]
		points[i].prior_mag = fposmod(dists[i] - prev_d, total) / 3.0
		points[i].next_mag = fposmod(next_d - dists[i], total) / 3.0
	for i in points.size():
		points[i].connect_roadpoint(RoadPoint.PointInit.NEXT, points[(i + 1) % points.size()], RoadPoint.PointInit.PRIOR)
	road_container.rebuild_segments(true)

	traffic_root = Node3D.new()
	traffic_root.name = "Traffic"
	road_manager.add_child(traffic_root)


func ai_lanes() -> Array[RoadLane]:
	var out: Array[RoadLane] = []
	for n in get_tree().get_nodes_in_group(road_manager.ai_lane_group):
		if n is RoadLane:
			out.append(n)
	return out


func _detect_traffic_direction() -> void:
	var lanes := ai_lanes()
	if lanes.is_empty():
		push_warning("No AI lanes were generated")
		return
	var lane := lanes[0]
	var a := lane.to_global(lane.curve.sample_baked(0.0))
	var b := lane.to_global(lane.curve.sample_baked(1.0))
	var best_s := 0.0
	var best_d := INF
	var s := 0.0
	while s < loop_length():
		var d := (loop_sample(s)[0] - a).length()
		if d < best_d:
			best_d = d
			best_s = s
		s += 1.0
	traffic_sign = 1.0 if (b - a).dot(loop_sample(best_s)[1]) >= 0.0 else -1.0


func _spawn_traffic() -> void:
	var total := loop_length()
	var kinds: Array[int] = [2, 1, 1, 0, 0, 0, 1, 0, 0, 2, 0, 0]
	for i in car_count:
		var s := total * float(i) / car_count + rng.randf_range(-3.0, 3.0)
		var car := CarScript.new()
		car.kind = kinds[i % kinds.size()]
		car.name = "Car_%02d" % i
		traffic_root.add_child(car)
		var lane_side := (LANE_WIDTH * 0.5) * (1.0 if i % 2 == 0 else -1.0)
		if not car.place_on_road(loop_offset(s, lane_side) + Vector3.UP * 0.05):
			push_warning("Could not place %s on a lane" % car.name)
			car.queue_free()


func _spawn_pedestrians() -> void:
	var total := loop_length()
	for i in pedestrian_count:
		var ped := PedScript.new()
		ped.name = "Ped_%02d" % i
		ped.world = self
		ped.s = total * float(i) / pedestrian_count + rng.randf_range(0.0, 8.0)
		ped.side = (FRONT - 1.6) * (1.0 if i % 2 == 0 else -1.0)
		ped.direction = 1.0 if rng.randf() < 0.5 else -1.0
		add_child(ped)


func _build_traffic_lights() -> void:
	# One crossing on the north straight, one on the south straight.
	var lx := 2.0 * (A - R)
	var arc := PI * 0.5 * R
	var lz := 2.0 * (B - R)
	for i in 2:
		var s: float = [lx * 0.3, lx + lz + arc * 2.0 + lx * 0.6][i]
		var sample := loop_sample(s)
		var light: Node3D = LightScript.new()
		light.name = "CrossingLight_%d" % i
		light.position = loop_offset(s - traffic_sign * 3.0, ROAD_HALF + 1.2)
		light.rotation.y = atan2(-sample[1].x, -sample[1].z)
		add_child(light)
		light.stop_point = loop_offset(s - traffic_sign * 4.0, 0.0)
		light.stop_dir = sample[1] * traffic_sign
		light.road_half_width = ROAD_HALF
		lights.append(light)
		var stripe_basis := Basis.looking_at(sample[1], Vector3.UP)
		for edge in [-1.0, 1.0]:
			for j in 3:
				_prop("bollard", loop_offset(s - 2.0 + j * 2.0, (ROAD_HALF + 0.7) * edge), s)
		for k in range(-4, 5):
			_street.box(Transform3D(stripe_basis, loop_offset(s, k * 1.1) + Vector3.UP * 0.03),
				Vector3(0.55, 0.02, 3.0), StyleKit.color("zebra"), 0.0, false)


# --------------------------------------------------------------------------
# Paint, kerbs and buildings
# --------------------------------------------------------------------------

func _build_road_paint() -> void:
	var total := loop_length()
	var step := 2.0
	var s := 0.0
	var i := 0
	while s < total:
		var basis := Basis.looking_at(loop_sample(s + step * 0.5)[1], Vector3.UP)
		for side in [-1.0, 1.0]:
			_street.box(Transform3D(basis, loop_offset(s + step * 0.5, side * (ROAD_HALF + 0.2)) + Vector3.UP * 0.08),
				Vector3(0.45, 0.22, step * 1.4), StyleKit.color("kerb"), 0.0, false, StyleKit.Tile.CONCRETE)
		if i % 3 == 0:
			_street.box(Transform3D(basis, loop_offset(s, 0.0) + Vector3.UP * 0.03),
				Vector3(0.22, 0.02, 2.4), StyleKit.color("zebra"), 0.0, false)
		s += step
		i += 1


func _build_buildings() -> void:
	var lx := A - R
	var lz := B - R
	# Outer rows face inward onto the loop; inner rows face outward.
	_build_row("OuterN", Vector3(-lx + 3, 0, -B - FRONT), Vector3.RIGHT, Vector3.FORWARD, 2 * lx - 6, 12.0)
	_build_row("OuterE", Vector3(A + FRONT, 0, -lz + 3), Vector3.BACK, Vector3.RIGHT, 2 * lz - 6, 12.0)
	_build_row("OuterS", Vector3(lx - 3, 0, B + FRONT), Vector3.LEFT, Vector3.BACK, 2 * lx - 6, 12.0)
	_build_row("OuterW", Vector3(-A - FRONT, 0, lz - 3), Vector3.FORWARD, Vector3.LEFT, 2 * lz - 6, 12.0)
	# Inner block. The south side has a gap: the way into the market.
	_build_row("InnerN", Vector3(-lx, 0, -B + FRONT), Vector3.RIGHT, Vector3.BACK, 2 * lx, 9.0)
	_build_row("InnerE", Vector3(A - FRONT, 0, -lz), Vector3.BACK, Vector3.LEFT, 2 * lz, 9.0)
	_build_row("InnerSE", Vector3(lx, 0, B - FRONT), Vector3.LEFT, Vector3.FORWARD, lx - 7, 9.0)
	_build_row("InnerSW", Vector3(-7, 0, B - FRONT), Vector3.LEFT, Vector3.FORWARD, lx - 7, 9.0)
	_build_row("InnerW", Vector3(-A + FRONT, 0, lz), Vector3.FORWARD, Vector3.RIGHT, 2 * lz, 9.0)


## A row of buildings merged into one mesh (+ one mesh of lit windows).
## `start` is on the building line, `dir` runs along the row, `out` points
## away from the road.
func _build_row(row_name: String, start: Vector3, dir: Vector3, out: Vector3, length: float, depth: float) -> void:
	var solid := RowMesh.new()
	var lit := RowMesh.new()
	var row := Node3D.new()
	row.name = row_name
	add_child(row)
	var x := 0.0
	while x < length - 3.0:
		var w := minf(rng.randf_range(6.0, 12.0), length - x)
		var data := BuildingData.roll(rng, w, depth, rng.randf_range(8.0, 17.0))
		if data.use == "house":
			data.height = minf(data.height, 12.0)   # terraces are lower than shops
			data.floors = BuildingData.floors_for_height(data.height)
		var centre := start + dir * (x + w * 0.5) + out * (depth * 0.5)
		data.lot = Transform3D(Basis(Vector3.UP, atan2(out.x, out.z)), centre)
		data.index = buildings.size()
		buildings.append(data)
		_build_building(row, solid, lit, data)
		x += w
	solid.flush_to(row, "Buildings", true)
	var lit_mi := lit.flush_to(row, "LitWindows", true)
	if lit_mi:
		_lit_meshes.append(lit_mi)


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
	solid.box(lot * Transform3D(Basis(), Vector3(0, h + 0.2, 0)), Vector3(w + 0.1, 0.45, d + 0.3),
		facade.darkened(0.35), 0.0, true, StyleKit.Tile.CONCRETE)
	if rng.randf() < 0.4:
		solid.box(lot * Transform3D(Basis(), Vector3(rng.randf_range(-w * 0.3, w * 0.3), h + 1.0, 0)),
			Vector3(2.0, 1.2, 2.0), Color("9a9ab0"), 0.0, true, StyleKit.Tile.CORRUGATED)

	if b.use == "house":
		_build_house_front(solid, lit, b)
	else:
		_build_shop_front(row, solid, lit, b)

	# Upper-floor sash windows: lit ones go in the blackout mesh.
	var cols := maxi(1, int(w / 2.6))
	var floor_y := 5.6
	while floor_y < h - 1.6:
		for c in cols:
			var wx := (c - (cols - 1) * 0.5) * (w / cols)
			var t := lot * Transform3D(Basis(), Vector3(wx, floor_y, fz - 0.07))
			var target: RowMesh = lit if rng.randf() < 0.35 else solid
			target.kind = "window"
			if target == lit:
				lit.box(t, Vector3(1.1, 1.6, 0.12), StyleKit.color("window_lit"), 0.6, true, StyleKit.Tile.SASH_WINDOW)
			else:
				solid.box(t, Vector3(1.1, 1.6, 0.12), Color("8a8fb8"), 0.0, true, StyleKit.Tile.SASH_WINDOW)
			target.kind = "decor"
			b.window_entries.append([target, target.last_index(), Vector3(wx, floor_y, fz), false])
			b.windows.append(Transform3D(Basis(), Vector3(wx, floor_y, fz)))
		floor_y += 3.2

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

	# Fly-posters on some ground floors.
	if rng.randf() < 0.35:
		var px := (w * 0.5 - 0.55) * (1.0 if rng.randf() < 0.5 else -1.0)
		var poster: int = StyleKit.Tile.POSTER_A + rng.randi() % 4
		solid.box(lot * Transform3D(Basis(), Vector3(px, 1.6, fz - 0.03)), Vector3(0.8, 1.1, 0.06),
			Color.WHITE, 0.0, true, poster)


func _facade_colour(b: BuildingData) -> Color:
	if b.use == "house":
		# London stock brick, red brick, or painted like the rest of Camden.
		var bricks := [Color("d9bf8f"), Color("c0644a"), Color("e8d6b5")]
		if rng.randf() < 0.6:
			return bricks[rng.randi() % bricks.size()]
	return StyleKit.facade(rng)


func _build_house_front(solid: StyleKit.Builder, lit: StyleKit.Builder, b: BuildingData) -> void:
	var lot := b.lot
	var fz := b.front_z()
	var door_x := (b.width * 0.5 - 1.3) * (1.0 if b.seed % 2 == 0 else -1.0)
	solid.box(lot * Transform3D(Basis(), Vector3(door_x, 0.12, fz - 0.5)), Vector3(1.6, 0.24, 0.9),
		Color("cfc6bd"), 0.0, true, StyleKit.Tile.CONCRETE)
	b.doors.append(Transform3D(Basis(), Vector3(door_x, 0, fz)))
	# Bay window on the other side of the door.
	var bay_x := -door_x * 0.55
	solid.box(lot * Transform3D(Basis(), Vector3(bay_x, 1.5, fz - 0.6)), Vector3(2.8, 3.0, 1.2),
		Color.from_hsv(float(b.seed % 360) / 360.0, 0.12, 0.95), 0.0, true, StyleKit.Tile.RENDER)
	var glass := lot * Transform3D(Basis(), Vector3(bay_x, 1.7, fz - 1.24))
	if rng.randf() < 0.5:
		lit.box(glass, Vector3(2.2, 1.8, 0.08), StyleKit.color("window_lit"), 0.5, true, StyleKit.Tile.SASH_WINDOW)
	else:
		solid.box(glass, Vector3(2.2, 1.8, 0.08), Color("8a8fb8"), 0.0, true, StyleKit.Tile.SASH_WINDOW)
	# Low front wall.
	solid.box(lot * Transform3D(Basis(), Vector3(bay_x, 0.35, fz - 1.9)), Vector3(b.width - 2.4, 0.7, 0.3),
		Color("b8a99a"), 0.0, true, StyleKit.Tile.BRICK)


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


func _build_market() -> void:
	var inner_x := A - FRONT - 9.0
	var inner_z := B - FRONT - 9.0
	var x := -inner_x + 4.0
	while x < inner_x - 3.0:
		for z in [-inner_z + 4.0, -1.5, inner_z - 7.0]:
			if rng.randf() < 0.15:
				continue
			var stall := Transform3D(Basis(), Vector3(x, 0, z))
			var canopy := StyleKit.facade(rng)
			_props.box(stall * Transform3D(Basis(), Vector3(0, 0.5, 0)), Vector3(3.2, 1.0, 1.6), Color("8d6e63"), 0.0, true, StyleKit.Tile.BOARDS)
			StyleKit.collider(self, stall * Transform3D(Basis(), Vector3(0, 0.5, 0)), Vector3(3.2, 1.0, 1.6))
			var top: Node3D = CanopyScript.new()
			top.kind = "stall"
			top.colour = canopy
			top.position = stall.origin
			add_child(top)
			if rng.randf() < 0.5:
				var reader: Node3D = ReaderScript.new()
				reader.position = stall.origin + Vector3(0.9, 1.0, 0.5)
				add_child(reader)
				top.reader = reader
		x += 5.0
	# String lights over the yard (part of the blackout).
	var bulbs := StyleKit.Builder.new()
	for i in 12:
		bulbs.box(Transform3D(Basis(), Vector3(lerpf(-inner_x, inner_x, i / 11.0), 5.0 + sin(i * 0.9) * 0.3, 0.5)),
			Vector3(0.25, 0.25, 0.25), Color("ffe08a"), 1.0)
	_lit_meshes.append(bulbs.flush_to(self, "StringLights"))


func _build_bridge() -> void:
	var at := Transform3D(Basis(), Vector3(A, 0, 0))
	var iron := Color("2b4a5c")
	for side in [-1.0, 1.0]:
		var pier := at * Transform3D(Basis(), Vector3(side * (FRONT - 0.5), 3.3, 0))
		_props.box(pier, Vector3(1.6, 6.6, 6.0), Color("a0603f"), 0.0, true, StyleKit.Tile.BRICK)
		StyleKit.collider(self, pier, Vector3(1.6, 6.6, 6.0))
	_props.box(at * Transform3D(Basis(), Vector3(0, 7.4, 0)), Vector3(FRONT * 2.0 + 4.0, 1.6, 6.4), iron, 0.0, true, StyleKit.Tile.CORRUGATED)
	for face in [-1.0, 1.0]:
		var sign_label := Label3D.new()
		sign_label.text = "CAMDEN"
		sign_label.font_size = 160
		sign_label.pixel_size = 0.012
		sign_label.outline_size = 24
		sign_label.modulate = Color("ffd23f")
		sign_label.outline_modulate = StyleKit.color("ink")
		sign_label.shaded = false
		sign_label.position = at.origin + Vector3(0, 7.4, face * 3.25)
		sign_label.rotation.y = 0.0 if face > 0 else PI
		add_child(sign_label)


func _build_street_props() -> void:
	var total := loop_length()
	var s := 6.0
	var i := 0
	while s < total:
		for edge in [1.0, -1.0]:
			if i % 2 == 0:
				var p := loop_offset(s, (ROAD_HALF + 1.0) * edge)
				_props.box(Transform3D(Basis(), p + Vector3.UP * 2.5), Vector3(0.22, 5.0, 0.22), StyleKit.color("pole"))
				var lamp: Node3D = LampScript.new()
				lamp.position = p
				lamp.pool = pools.add(p, Color("ffae55"), 6.5, 0.6)
				lamp.pools = pools
				add_child(lamp)
			else:
				var roll := rng.randf()
				var at := loop_offset(s, (ROAD_HALF + 2.6) * edge)
				if roll < 0.45:
					_tree(at)
				elif roll < 0.85:
					_prop("bin" if roll < 0.68 else "bench", at, s)
				elif _phone_boxes < 4:
					_phone_boxes += 1
					_prop("phone_box", loop_offset(s, (ROAD_HALF + 3.2) * edge), s)
		s += 9.0
		i += 1
	var names := ["CAMDEN HIGH ST  NW1", "PARKWAY  NW1", "CHALK FARM RD  NW1", "JAMESTOWN RD  NW1"]
	var lx := 2.0 * (A - R)
	var arc := PI * 0.5 * R
	var lz := 2.0 * (B - R)
	var starts := [lx * 0.5, lx + arc + lz * 0.5 + 12.0, lx * 1.5 + arc * 2 + lz, lx * 2 + arc * 3 + lz * 1.5 + 10.0]
	for k in names.size():
		var p := loop_offset(starts[k], FRONT - 1.0)
		_props.box(Transform3D(Basis(), p + Vector3.UP * 1.4), Vector3(0.15, 2.8, 0.15), StyleKit.color("pole"))
		var plate := Label3D.new()
		plate.text = names[k]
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


## A breakable bit of street furniture facing the road.
func _prop(kind: String, at: Vector3, s: float) -> void:
	var p: Node3D = PropScript.new()
	p.kind = kind
	p.position = at
	var t: Vector3 = loop_sample(s)[1]
	p.rotation.y = atan2(-t.x, -t.z)
	add_child(p)


## Junction boxes and hydrants on the pavements.
func _build_devices() -> void:
	var total := loop_length()
	var lx := 2.0 * (A - R)
	var arc := PI * 0.5 * R
	var lz := 2.0 * (B - R)
	for s in [lx * 0.75, lx * 1.5 + arc * 2 + lz + 8.0]:
		var box: Node3D = JunctionScript.new()
		box.world = self
		box.position = loop_offset(s, FRONT - 0.6)
		var t: Vector3 = loop_sample(s)[1]
		box.rotation.y = atan2(t.z, -t.x)
		add_child(box)
	for k in 5:
		var hs := 20.0 + total * k / 5.0
		var edge := 1.0 if k % 2 == 0 else -1.0
		var hydrant: Node3D = HydrantScript.new()
		hydrant.position = loop_offset(hs, (ROAD_HALF + 0.9) * edge)
		hydrant.road_dir = (loop_offset(hs, 0.0) - hydrant.position).normalized()
		add_child(hydrant)


func _build_player_and_camera() -> void:
	player = PlayerScript.new()
	player.name = "Player"
	player.position = Vector3(0, 0.2, B + ROAD_HALF + 2.5)
	camera_rig = IsoCameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(player)
	add_child(camera_rig)
	player.set("_rig", camera_rig)
	camera_rig.set("_target", player)
	camera_rig.snap_to(deg_to_rad(45.0))
