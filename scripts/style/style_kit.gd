class_name StyleKit
extends RefCounted
## The game's whole look in one place, tuned for WebGL / phones:
## - one toon material (+ outline pass) for every solid, colour per vertex
## - static scenery merged into a few big meshes with `Builder`
## - small dynamic parts use cached single-box meshes from `box()`

const PALETTE := {
	"ink": Color("1a1024"),
	"pavement": Color("c9b8a6"),
	"road": Color("3b3450"),
	"kerb": Color("e8dccb"),
	"zebra": Color("f4efe6"),
	"skin": Color("e0a77f"),
	"hoodie": Color("2fb5a3"),
	"jeans": Color("2b3a67"),
	"beanie": Color("ff7a3d"),
	"phone": Color("7ff3ff"),
	"tree": Color("4caf50"),
	"trunk": Color("6d4c41"),
	"pole": Color("2d2a3e"),
	"lamp": Color("ffb35c"),
	"window_lit": Color("ffc46b"),
	"window_dark": Color("2a2340"),
	"cash": Color("5dff7a"),
	"red_light": Color("ff3355"),
	"amber_light": Color("ffb020"),
	"green_light": Color("3dff8a"),
	"hack": Color("7ff3ff"),
	"heat": Color("ff3355"),
}

## Camden-style shopfront colours: loud, painted, saturated.
const FACADES: Array[Color] = [
	Color("ff5d8f"), Color("ffd23f"), Color("3bceac"), Color("7b5cff"),
	Color("ee4266"), Color("0ead69"), Color("ff8c42"), Color("4cc9f0"),
	Color("f72585"), Color("b5179e"), Color("5a5f80"), Color("e9c46a"),
]

## Detail tiles in res://art/atlas.png (made by tools/make_atlas.gd).
## 0-31 repeat across a surface; 32+ stretch to fit one face of a box.
enum Tile {
	FLAT = 0, BRICK = 1, RENDER = 2, BOARDS = 3, CORRUGATED = 4, SHUTTER = 5,
	SLATE = 6, PAVING = 7, ASPHALT = 8, CONCRETE = 9, CHECKER = 10, CARPET = 11,
	FLOORBOARDS = 12, WALL_TILES = 13,
	SASH_WINDOW = 32, SHOPFRONT = 33, FRONT_DOOR = 34, SIGN_FRAME = 35,
	POSTER_A = 36, POSTER_B = 37, POSTER_C = 38, POSTER_D = 39,
	GRAFFITI_A = 40, GRAFFITI_B = 41, GRAFFITI_C = 42,
}

static var _solid: ShaderMaterial
static var _outline: ShaderMaterial
static var _building: ShaderMaterial          # same shader; ghosts when scanning
static var _building_outline: ShaderMaterial
static var _box_cache := {}


static func color(name: String) -> Color:
	return PALETTE.get(name, Color.MAGENTA)


static func facade(rng: RandomNumberGenerator) -> Color:
	return FACADES[rng.randi() % FACADES.size()]


## The shared material. `building` = the copy used for building exteriors,
## which the scanner can turn into see-through ghosts.
static func material(building := false) -> ShaderMaterial:
	if _solid == null:
		var atlas: Texture2D = load("res://art/atlas.png")
		_outline = ShaderMaterial.new()
		_outline.shader = load("res://shaders/toon_outline.gdshader")
		_solid = ShaderMaterial.new()
		_solid.shader = load("res://shaders/toon_solid.gdshader")
		_solid.set_shader_parameter("atlas", atlas)
		_solid.next_pass = _outline
		_building_outline = _outline.duplicate()
		_building_outline.set_shader_parameter("is_building", true)
		_building = _solid.duplicate()
		_building.set_shader_parameter("is_building", true)
		_building.next_pass = _building_outline
		# No see-through cut-out around the player: buildings stay solid and
		# the player shows as a silhouette instead (player_material()).
		for m: ShaderMaterial in [_solid, _outline, _building, _building_outline]:
			m.set_shader_parameter("xray_enabled", false)
	return _building if building else _solid


static var _player: ShaderMaterial


## Material for the player (and the car they drive): normal look, plus a
## cyan silhouette wherever something hides them.
static func player_material() -> ShaderMaterial:
	if _player == null:
		material()
		var sil := ShaderMaterial.new()
		sil.shader = load("res://shaders/silhouette.gdshader")
		sil.render_priority = 1
		var outline: ShaderMaterial = _outline.duplicate()
		outline.next_pass = sil
		_player = _solid.duplicate()
		_player.next_pass = outline
	return _player


## Give every mesh under `node` the player material (or back to normal).
static func use_player_material(node: Node, on: bool) -> void:
	for mi in node.find_children("*", "MeshInstance3D", true, false):
		if mi.material_override is ShaderMaterial and mi.material_override.shader == material().shader:
			mi.material_override = player_material() if on else material()


static func _all_materials() -> Array[ShaderMaterial]:
	material()
	return [_solid, _outline, _building, _building_outline]


## Called every frame by the camera rig with the player's position.
static func update_focus(focus: Vector3, view_dir: Vector3, radius: float) -> void:
	for m in _all_materials():
		m.set_shader_parameter("focus_pos", focus)
		m.set_shader_parameter("view_dir", view_dir)
		m.set_shader_parameter("xray_radius", radius)


## Called by the scanner: ghost buildings within `radius` of `centre` and cut
## them away above `cut_height`.
static func update_scan(active: bool, centre: Vector3, radius: float, cut_height: float) -> void:
	for m: ShaderMaterial in [_building, _building_outline]:
		if m == null:
			material()
		m.set_shader_parameter("scan_active", active)
		m.set_shader_parameter("scan_center", centre)
		m.set_shader_parameter("scan_radius", radius)
		m.set_shader_parameter("cut_height", cut_height)


## Open up to 8 buildings (the scanned ones whose rooms are loaded, or the
## one you're inside). rects: world (min x, min z, max x, max z).
static func update_reveals(rects: Array[Vector4], cuts: Array[float]) -> void:
	material()
	var r := PackedVector4Array()
	var c := PackedFloat32Array()
	for i in 8:
		r.append(rects[i] if i < rects.size() else Vector4.ZERO)
		c.append(cuts[i] if i < cuts.size() else 0.0)
	for m: ShaderMaterial in [_building, _building_outline]:
		m.set_shader_parameter("reveal_rects", r)
		m.set_shader_parameter("reveal_cuts", c)
		m.set_shader_parameter("reveal_count", mini(rects.size(), 8))


## A burnt copy of a mesh made by Builder (wrecks).
static func scorched(mesh: ArrayMesh) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var cols: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in cols.size():
		var c := cols[i]
		var g := (c.r + c.g + c.b) / 3.0
		cols[i] = Color(g * 0.25 + 0.02, g * 0.22 + 0.02, g * 0.22 + 0.02, 0.0)
	arrays[Mesh.ARRAY_COLOR] = cols
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return out


static func instance(mesh: Mesh, building := false) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = material(building)
	return mi


## A single cached box mesh. Same args = same mesh object, so swapping a
## lamp between on/off is just assigning a different cached mesh.
static func box_mesh(size: Vector3, tint: Color, glow := 0.0, xray := true, tile := 0) -> ArrayMesh:
	var key := "%s|%s|%s|%s|%s" % [size, tint.to_html(), glow, xray, tile]
	if not _box_cache.has(key):
		var b := Builder.new()
		b.box(Transform3D.IDENTITY, size, tint, glow, xray, tile)
		_box_cache[key] = b.commit()
	return _box_cache[key]


static func box(size: Vector3, tint: Color, glow := 0.0, xray := true, tile := 0) -> MeshInstance3D:
	return instance(box_mesh(size, tint, glow, xray, tile))


## Recolour a box made by box(): swaps in the cached mesh for that colour.
static func recolor(mi: MeshInstance3D, size: Vector3, tint: Color, glow := 0.0) -> void:
	mi.mesh = box_mesh(size, tint, glow)


## Static collider with no visuals (visuals go into a merged Builder mesh).
static func collider(parent: Node3D, t: Transform3D, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.transform = t
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	parent.add_child(body)
	return body


## Accumulates coloured boxes into one ArrayMesh (one draw call + outline).
class Builder:
	extends RefCounted

	const FACES := [
		# normal, then the 4 corner signs in counter-clockwise order
		[Vector3.RIGHT, [Vector3(1, -1, 1), Vector3(1, -1, -1), Vector3(1, 1, -1), Vector3(1, 1, 1)]],
		[Vector3.LEFT, [Vector3(-1, -1, -1), Vector3(-1, -1, 1), Vector3(-1, 1, 1), Vector3(-1, 1, -1)]],
		[Vector3.UP, [Vector3(-1, 1, 1), Vector3(1, 1, 1), Vector3(1, 1, -1), Vector3(-1, 1, -1)]],
		[Vector3.DOWN, [Vector3(-1, -1, -1), Vector3(1, -1, -1), Vector3(1, -1, 1), Vector3(-1, -1, 1)]],
		[Vector3.BACK, [Vector3(-1, -1, 1), Vector3(1, -1, 1), Vector3(1, 1, 1), Vector3(-1, 1, 1)]],
		[Vector3.FORWARD, [Vector3(1, -1, -1), Vector3(-1, -1, -1), Vector3(-1, 1, -1), Vector3(1, 1, -1)]],
	]

	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var indices := PackedInt32Array()

	## `tile` picks a detail tile from the atlas (StyleKit.Tile); 0 = plain.
	func box(t: Transform3D, size: Vector3, tint: Color, glow := 0.0, xray := true, tile := 0) -> void:
		var half := size * 0.5
		var rot := t.basis.orthonormalized()
		var c := tint.srgb_to_linear()
		c.a = glow
		var flag := float(tile) + (0.0 if xray else 0.5)
		for face: Array in FACES:
			var base := verts.size()
			var n: Vector3 = rot * (face[0] as Vector3)
			for corner: Vector3 in face[1]:
				verts.append(t * (corner * half))
				normals.append(n)
				colors.append(c)
				var push: Vector3 = rot * corner
				uv.append(Vector2(push.x, push.y))
				uv2.append(Vector2(push.z, flag))
			indices.append_array([base, base + 2, base + 1, base, base + 3, base + 2])

	## A flat polygon facing up at height `y` (parks, playgrounds), xz points.
	func polygon(points: PackedVector2Array, y: float, tint: Color, tile := 0) -> void:
		var tris := Geometry2D.triangulate_polygon(points)
		if tris.is_empty():
			return
		var c := tint.srgb_to_linear()
		c.a = 0.0
		var flag := float(tile) + 0.5
		var base := verts.size()
		for p in points:
			verts.append(Vector3(p.x, y, p.y))
			normals.append(Vector3.UP)
			colors.append(c)
			uv.append(Vector2.ZERO)
			uv2.append(Vector2(0.0, flag))
		for i in range(0, tris.size(), 3):
			var a := verts[base + tris[i]]
			var b := verts[base + tris[i + 1]]
			var d := verts[base + tris[i + 2]]
			# Same winding as the box faces: (b - a) x (c - a) points down.
			if (b - a).cross(d - a).y < 0.0:
				indices.append_array([base + tris[i], base + tris[i + 1], base + tris[i + 2]])
			else:
				indices.append_array([base + tris[i], base + tris[i + 2], base + tris[i + 1]])

	func is_empty() -> bool:
		return verts.is_empty()

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_TEX_UV] = uv
		arrays[Mesh.ARRAY_TEX_UV2] = uv2
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh

	## Commit and add as a MeshInstance3D under `parent`.
	func flush_to(parent: Node, name := "Batch", building := false) -> MeshInstance3D:
		if is_empty():
			return null
		var mi := StyleKit.instance(commit(), building)
		mi.name = name
		parent.add_child(mi)
		return mi
