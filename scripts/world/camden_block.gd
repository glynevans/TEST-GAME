extends Node3D
## Stage 1 grey-box: one block of Camden built entirely from code.
## A one-way traffic loop (RoadGenerator) runs round a block of painted
## shopfronts with a market yard in the middle, a rail bridge over the
## road, two hackable pedestrian lights and hackable traffic.
##
## Everything is generated from a fixed seed so the layout is repeatable.
## Stage 3 replaces these boxes with voxel models; the layout code stays.

const CarScript := preload("res://scripts/traffic/city_car.gd")
const LightScript := preload("res://scripts/traffic/traffic_light.gd")
const PlayerScript := preload("res://scripts/player/player.gd")
const HudScript := preload("res://scripts/ui/hud.gd")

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

var rng := RandomNumberGenerator.new()
var road_manager: RoadManager
var road_container: RoadContainer
var traffic_root: Node3D
var player: CharacterBody3D
var camera_rig: IsoCameraRig
var hud: CanvasLayer
var lights: Array[Node3D] = []
## +1 if AI lanes run in the direction of increasing loop distance, else -1.
var traffic_sign := 1.0
var _flat_mm: Dictionary = {}   # MultiMesh batches for kerbs, windows, stripes


func _enter_tree() -> void:
	Controls.ensure_actions()


func _ready() -> void:
	rng.seed = world_seed
	seed(world_seed)
	_build_environment()
	_build_ground()
	_build_road()
	_build_road_paint()
	_build_buildings()
	_build_market()
	_build_bridge()
	_build_street_props()
	_build_player_and_camera()
	_flush_batches()
	# RoadGenerator finishes lane setup over the next frames.
	await get_tree().process_frame
	await get_tree().physics_frame
	_detect_traffic_direction()
	_build_traffic_lights()
	_flush_batches()
	_spawn_traffic()
	hud = HudScript.new()
	hud.name = "HUD"
	add_child(hud)
	hud.bind(self)


# --------------------------------------------------------------------------
# Loop geometry
# --------------------------------------------------------------------------

func loop_length() -> float:
	return 4.0 * (A - R) + 4.0 * (B - R) + TAU * R


## Position and travel tangent at distance s along the loop (clockwise when
## seen from above with +x right and +z down the screen).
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
			var pos := centre + Vector3(cos(angle), 0, sin(angle)) * R
			var tangent := Vector3(-sin(angle), 0, cos(angle))
			return [pos, tangent]
		s -= seg_len
	return [Vector3(-(A - R), 0, -B), Vector3.RIGHT]


## Offset sideways from the centreline. +side = outer edge of the loop.
func loop_offset(s: float, side: float) -> Vector3:
	var sample := loop_sample(s)
	var outward := Vector3.UP.cross(sample[1]).normalized()
	return sample[0] + outward * side


func _loop_key_distances() -> Array[float]:
	var lx := 2.0 * (A - R)
	var lz := 2.0 * (B - R)
	var arc := PI * 0.5 * R
	var out: Array[float] = []
	var cursor := 0.0
	for pair in [[lx, true], [arc, false], [lz, true], [arc, false],
			[lx, true], [arc, false], [lz, true], [arc, false]]:
		var length: float = pair[0]
		out.append(cursor)
		out.append(cursor + length * 0.5)
		cursor += length
	return out


# --------------------------------------------------------------------------
# Look
# --------------------------------------------------------------------------

func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("2a1d3d")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("8f7fd6")
	env.ambient_light_energy = 0.75
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.glow_enabled = true
	env.glow_intensity = 0.7
	env.glow_bloom = 0.05
	env.glow_hdr_threshold = 1.0
	env.adjustment_enabled = true
	env.adjustment_saturation = 1.15
	env.adjustment_contrast = 1.05
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	add_child(world_env)

	var sun := DirectionalLight3D.new()
	sun.name = "Sun"
	sun.light_color = Color("ffcf9e")
	sun.light_energy = 1.7
	sun.rotation_degrees = Vector3(-52, 38, 0)
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 110.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS
	sun.shadow_blur = 1.5
	add_child(sun)


func _build_ground() -> void:
	StyleKit.solid_block(self, Vector3(420, 1, 420), Vector3(0, -0.53, 0),
		StyleKit.color("pavement"), false)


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
		var x := Vector3.UP.cross(z).normalized()
		rp.transform = Transform3D(Basis(x, Vector3.UP, z), sample[0])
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
		var to_prev := fposmod(dists[i] - prev_d, total)
		var to_next := fposmod(next_d - dists[i], total)
		points[i].prior_mag = to_prev / 3.0
		points[i].next_mag = to_next / 3.0

	for i in points.size():
		var nxt := points[(i + 1) % points.size()]
		points[i].connect_roadpoint(RoadPoint.PointInit.NEXT, nxt, RoadPoint.PointInit.PRIOR)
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
	# Find the loop tangent near that lane start.
	var best_s := 0.0
	var best_d := INF
	var s := 0.0
	while s < loop_length():
		var d := (loop_sample(s)[0] - a).length()
		if d < best_d:
			best_d = d
			best_s = s
		s += 1.0
	var tangent: Vector3 = loop_sample(best_s)[1]
	traffic_sign = 1.0 if (b - a).dot(tangent) >= 0.0 else -1.0


func _spawn_traffic() -> void:
	var total := loop_length()
	var kinds: Array[int] = [2, 1, 1, 0, 0, 0, 1, 0, 0, 2, 0, 0]
	for i in car_count:
		var s := total * float(i) / car_count + rng.randf_range(-3.0, 3.0)
		var side := (LANE_WIDTH * 0.5) * (1.0 if i % 2 == 0 else -1.0)
		var car := CarScript.new()
		car.kind = kinds[i % kinds.size()]
		car.name = "Car_%02d" % i
		traffic_root.add_child(car)
		if not car.place_on_road(loop_offset(s, side) + Vector3.UP * 0.05):
			push_warning("Could not place %s on a lane" % car.name)
			car.queue_free()


func _build_traffic_lights() -> void:
	# One crossing on the north straight, one on the south straight.
	var lx := 2.0 * (A - R)
	var arc := PI * 0.5 * R
	var lz := 2.0 * (B - R)
	var spots := [lx * 0.3, lx + lz + arc * 2.0 + lx * 0.6]
	for i in spots.size():
		var s: float = spots[i]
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
		# Zebra crossing.
		for k in range(-4, 5):
			var stripe_pos := loop_offset(s, k * 1.1)
			_batch_flat("zebra", Transform3D(
				Basis.looking_at(sample[1], Vector3.UP) * Basis.from_scale(Vector3(0.55, 0.02, 3.0)),
				stripe_pos + Vector3.UP * 0.03), Color(StyleKit.color("zebra"), 0.0))


# --------------------------------------------------------------------------
# Paint, kerbs and buildings
# --------------------------------------------------------------------------

func _build_road_paint() -> void:
	var total := loop_length()
	var s := 0.0
	var step := 2.0
	var i := 0
	while s < total:
		var sample := loop_sample(s + step * 0.5)
		var basis := Basis.looking_at(sample[1], Vector3.UP)
		for side in [-1.0, 1.0]:
			var pos := loop_offset(s + step * 0.5, side * (ROAD_HALF + 0.2))
			# Curved kerbs on the inside of corners are shorter.
			_batch_flat("kerb", Transform3D(basis * Basis.from_scale(Vector3(0.45, 0.22, step * 1.4)),
				pos + Vector3.UP * 0.08), Color(StyleKit.color("kerb"), 0.0))
		if i % 3 == 0:
			_batch_flat("dash", Transform3D(basis * Basis.from_scale(Vector3(0.22, 0.02, 2.4)),
				loop_offset(s, 0.0) + Vector3.UP * 0.03), Color(StyleKit.color("zebra"), 0.0))
		s += step
		i += 1


func _build_buildings() -> void:
	var lx := A - R
	var lz := B - R
	# Outer rows face inward onto the loop; inner rows face outward.
	_build_row(Vector3(-lx + 3, 0, -B - FRONT), Vector3.RIGHT, Vector3.FORWARD, 2 * lx - 6, 12.0)
	_build_row(Vector3(A + FRONT, 0, -lz + 3), Vector3.BACK, Vector3.RIGHT, 2 * lz - 6, 12.0)
	_build_row(Vector3(lx - 3, 0, B + FRONT), Vector3.LEFT, Vector3.BACK, 2 * lx - 6, 12.0)
	_build_row(Vector3(-A - FRONT, 0, lz - 3), Vector3.FORWARD, Vector3.LEFT, 2 * lz - 6, 12.0)

	# Inner block. The south side has a gap: the way into the market.
	_build_row(Vector3(-lx, 0, -B + FRONT), Vector3.RIGHT, Vector3.BACK, 2 * lx, 9.0)
	_build_row(Vector3(A - FRONT, 0, -lz), Vector3.BACK, Vector3.LEFT, 2 * lz, 9.0)
	_build_row(Vector3(lx, 0, B - FRONT), Vector3.LEFT, Vector3.FORWARD, lx - 7, 9.0)
	_build_row(Vector3(-7, 0, B - FRONT), Vector3.LEFT, Vector3.FORWARD, lx - 7, 9.0)
	_build_row(Vector3(-A + FRONT, 0, lz), Vector3.FORWARD, Vector3.RIGHT, 2 * lz, 9.0)


const SHOP_NAMES := [
	"VINYL", "BOOTS", "TATTOO", "NOODLES", "VINTAGE", "RECORDS", "PUNK",
	"CAFE", "GUITARS", "KEBAB", "NEON", "THRIFT", "COMICS", "PIERCING",
]


## A row of shop buildings. `start` is on the building line, `dir` runs along
## the row, `out` points away from the road (into the buildings).
func _build_row(start: Vector3, dir: Vector3, out: Vector3, length: float, depth: float) -> void:
	var x := 0.0
	while x < length - 3.0:
		var w := minf(rng.randf_range(6.0, 12.0), length - x)
		var h := rng.randf_range(8.0, 17.0)
		var centre := start + dir * (x + w * 0.5) + out * (depth * 0.5)
		_build_shop(centre, out, w, h, depth)
		x += w


func _build_shop(centre: Vector3, out: Vector3, w: float, h: float, d: float) -> void:
	var lot := Node3D.new()
	lot.position = centre
	lot.rotation.y = atan2(out.x, out.z)
	add_child(lot)
	var facade: Color = StyleKit.FACADES[rng.randi() % StyleKit.FACADES.size()]
	StyleKit.solid_block(lot, Vector3(w - 0.15, h, d), Vector3(0, h * 0.5, 0), facade)

	# Parapet cap.
	var cap := StyleKit.box(Vector3(w + 0.1, 0.45, d + 0.3), facade.darkened(0.35))
	cap.position = Vector3(0, h + 0.2, 0)
	lot.add_child(cap)
	if rng.randf() < 0.4:
		var unit := StyleKit.box(Vector3(2.0, 1.2, 2.0), Color("9a9ab0"))
		unit.position = Vector3(rng.randf_range(-w * 0.3, w * 0.3), h + 1.0, 0)
		lot.add_child(unit)

	var front_z := -d * 0.5
	# Shop sign band and lit shop window at street level.
	var band_color: Color = StyleKit.FACADES[rng.randi() % StyleKit.FACADES.size()]
	var band := StyleKit.box(Vector3(w - 0.6, 1.0, 0.35), band_color)
	band.position = Vector3(0, 3.5, front_z - 0.15)
	lot.add_child(band)
	var label := Label3D.new()
	label.text = SHOP_NAMES[rng.randi() % SHOP_NAMES.size()]
	label.font_size = 96
	label.pixel_size = 0.008
	label.outline_size = 18
	label.modulate = Color("fff6e0")
	label.outline_modulate = StyleKit.color("ink")
	label.position = Vector3(0, 3.5, front_z - 0.36)
	label.rotation.y = PI
	label.shaded = false
	lot.add_child(label)

	var window := StyleKit.box(Vector3(w - 1.6, 2.1, 0.12), Color("ffd88a"))
	StyleKit.set_glow(window, Color("ffb35c"), 0.9)
	window.position = Vector3(0, 1.4, front_z - 0.05)
	lot.add_child(window)

	# Upper-floor windows, batched into one MultiMesh for the whole level.
	var cols := maxi(1, int(w / 2.6))
	var floor_y := 5.6
	while floor_y < h - 1.6:
		for c in cols:
			var wx := (c - (cols - 1) * 0.5) * (w / cols)
			var lit := rng.randf() < 0.35
			var tint := Color("ffd88a", 1.0) if lit else Color("2a2340", 0.0)
			var t := lot.global_transform * Transform3D(
				Basis().scaled(Vector3(1.1, 1.5, 0.12)), Vector3(wx, floor_y, front_z - 0.07))
			_batch_flat("window", t, tint)
		floor_y += 3.2

	# Now and then, a giant boot over the shop: Camden's oversized signage.
	if rng.randf() < 0.12:
		var boot := Node3D.new()
		boot.position = Vector3(rng.randf_range(-w * 0.2, w * 0.2), 5.2, front_z - 1.3)
		lot.add_child(boot)
		var leather := Color("161320")
		var shaft := StyleKit.box(Vector3(1.6, 2.6, 1.6), leather)
		shaft.position = Vector3(0, 1.3, 0)
		boot.add_child(shaft)
		var toe := StyleKit.box(Vector3(1.6, 1.0, 3.0), leather)
		toe.position = Vector3(0, 0.5, -0.7)
		boot.add_child(toe)
		var sole := StyleKit.box(Vector3(1.75, 0.3, 3.15), Color("f4efe6"))
		sole.position = Vector3(0, 0.0, -0.7)
		boot.add_child(sole)
		var laces := StyleKit.box(Vector3(0.5, 1.8, 0.1), Color("ff3355"))
		laces.position = Vector3(0, 1.6, -0.82)
		boot.add_child(laces)


func _build_market() -> void:
	# Stalls in the yard inside the block.
	var inner_x := A - FRONT - 9.0
	var inner_z := B - FRONT - 9.0
	var x := -inner_x + 4.0
	while x < inner_x - 3.0:
		for z in [-inner_z + 4.0, -1.5, inner_z - 7.0]:
			if rng.randf() < 0.15:
				continue
			var stall := Node3D.new()
			stall.position = Vector3(x, 0, z)
			add_child(stall)
			var canopy_a: Color = StyleKit.FACADES[rng.randi() % StyleKit.FACADES.size()]
			StyleKit.solid_block(stall, Vector3(3.2, 1.0, 1.6), Vector3(0, 0.5, 0), Color("8d6e63"))
			for post_x in [-1.5, 1.5]:
				var post := StyleKit.box(Vector3(0.15, 2.6, 0.15), Color("3e2f2a"))
				post.position = Vector3(post_x, 1.3, -0.7)
				stall.add_child(post)
			for k in 4:
				var stripe := StyleKit.box(Vector3(0.8, 0.2, 2.2),
					canopy_a if k % 2 == 0 else Color("f4efe6"))
				stripe.position = Vector3(-1.2 + k * 0.8, 2.7, -0.3)
				stripe.rotation.x = -0.2
				stall.add_child(stripe)
		x += 5.0
	# String lights over the yard.
	for i in 12:
		var bulb := StyleKit.box(Vector3(0.25, 0.25, 0.25), Color("ffe08a"))
		StyleKit.set_glow(bulb, Color("ffcf6a"), 3.0)
		bulb.position = Vector3(lerpf(-inner_x, inner_x, i / 11.0), 5.0 + sin(i * 0.9) * 0.3, 0.5)
		add_child(bulb)
	var lamp := OmniLight3D.new()
	lamp.light_color = Color("ffcf6a")
	lamp.omni_range = 22.0
	lamp.light_energy = 1.2
	lamp.position = Vector3(0, 6, 0)
	add_child(lamp)


func _build_bridge() -> void:
	# Railway bridge over the east side of the loop.
	var bridge := Node3D.new()
	bridge.name = "RailBridge"
	bridge.position = Vector3(A, 0, 0)
	add_child(bridge)
	var iron := Color("2b4a5c")
	for side in [-1.0, 1.0]:
		StyleKit.solid_block(bridge, Vector3(1.6, 6.6, 6.0), Vector3(side * (FRONT - 0.5), 3.3, 0), iron.darkened(0.2))
	var deck := StyleKit.box(Vector3(FRONT * 2.0 + 4.0, 1.6, 6.4), iron)
	deck.position = Vector3(0, 7.4, 0)
	bridge.add_child(deck)
	for face in [-1.0, 1.0]:
		var sign_label := Label3D.new()
		sign_label.text = "CAMDEN"
		sign_label.font_size = 160
		sign_label.pixel_size = 0.012
		sign_label.outline_size = 24
		sign_label.modulate = Color("ffd23f")
		sign_label.outline_modulate = StyleKit.color("ink")
		sign_label.shaded = false
		sign_label.position = Vector3(0, 7.4, face * 3.25)
		sign_label.rotation.y = 0.0 if face > 0 else PI
		bridge.add_child(sign_label)


func _build_street_props() -> void:
	var total := loop_length()
	var s := 6.0
	var i := 0
	while s < total:
		var side := ROAD_HALF + 1.0
		for edge in [1.0, -1.0]:
			if i % 2 == 0:
				_street_lamp(loop_offset(s, side * edge), i % 4 == 0)
			elif rng.randf() < 0.55:
				_tree(loop_offset(s, (ROAD_HALF + 2.6) * edge))
		s += 9.0
		i += 1
	# Road name signs, nods to the streets round the real block.
	var names := ["CAMDEN HIGH ST  NW1", "PARKWAY  NW1", "CHALK FARM RD  NW1", "JAMESTOWN RD  NW1"]
	var lx := 2.0 * (A - R)
	var arc := PI * 0.5 * R
	var lz := 2.0 * (B - R)
	var starts := [lx * 0.5, lx + arc + lz * 0.5 + 12.0, lx * 1.5 + arc * 2 + lz, lx * 2 + arc * 3 + lz * 1.5 + 10.0]
	for k in names.size():
		var p := loop_offset(starts[k], FRONT - 1.0)
		var post := StyleKit.box(Vector3(0.15, 2.8, 0.15), Color("2d2a3e"))
		post.position = p + Vector3.UP * 1.4
		add_child(post)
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


func _street_lamp(pos: Vector3, with_light: bool) -> void:
	var pole := StyleKit.box(Vector3(0.22, 5.0, 0.22), Color("2d2a3e"))
	pole.position = pos + Vector3.UP * 2.5
	add_child(pole)
	var head := StyleKit.box(Vector3(0.6, 0.35, 0.6), Color("ffe6a8"))
	StyleKit.set_glow(head, Color("ffd27a"), 2.5)
	head.position = pos + Vector3.UP * 5.1
	add_child(head)
	if with_light:
		var omni := OmniLight3D.new()
		omni.light_color = Color("ffc875")
		omni.light_energy = 1.6
		omni.omni_range = 11.0
		omni.position = pos + Vector3.UP * 4.6
		add_child(omni)


func _tree(pos: Vector3) -> void:
	var trunk := StyleKit.box(Vector3(0.45, 2.4, 0.45), StyleKit.color("trunk"))
	trunk.position = pos + Vector3.UP * 1.2
	add_child(trunk)
	var leaf := StyleKit.color("tree")
	var low := StyleKit.box(Vector3(2.6, 1.6, 2.6), leaf)
	low.position = pos + Vector3.UP * 3.0
	add_child(low)
	var top := StyleKit.box(Vector3(1.7, 1.2, 1.7), leaf.lightened(0.15))
	top.position = pos + Vector3.UP * 4.3
	add_child(top)


func _build_player_and_camera() -> void:
	player = PlayerScript.new()
	player.name = "Player"
	player.position = Vector3(0, 0.2, B + ROAD_HALF + 2.5)
	camera_rig = IsoCameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(player)
	add_child(camera_rig)
	player.camera_rig_path = player.get_path_to(camera_rig)
	camera_rig.target_path = camera_rig.get_path_to(player)
	# Both scripts read their paths in _ready, which ran on add_child;
	# hook them up directly now that both exist.
	player.set("_rig", camera_rig)
	camera_rig.set("_target", player)
	camera_rig.snap_to(deg_to_rad(45.0))


# --------------------------------------------------------------------------
# Batching of thin flat pieces (kerbs, stripes, windows)
# --------------------------------------------------------------------------

func _batch_flat(key: String, t: Transform3D, tint: Color) -> void:
	if not _flat_mm.has(key):
		_flat_mm[key] = []
	_flat_mm[key].append([t, tint])


func _flush_batches() -> void:
	for key: String in _flat_mm:
		var items: Array = _flat_mm[key]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		var cube := BoxMesh.new()
		cube.size = Vector3.ONE
		mm.mesh = cube
		mm.instance_count = items.size()
		for idx in items.size():
			mm.set_instance_transform(idx, items[idx][0])
			mm.set_instance_color(idx, items[idx][1])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "Batch_%s" % key
		mmi.multimesh = mm
		mmi.material_override = StyleKit.glow()
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mmi)
	_flat_mm.clear()
