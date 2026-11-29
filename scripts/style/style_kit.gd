class_name StyleKit
extends RefCounted
## Shared materials and box-building helpers for the stylised look.
## Every solid object uses the same toon material; colour is set per object
## with instance uniforms, so the whole street is a handful of materials.

const PALETTE := {
	"ink": Color("1a1024"),
	"pavement": Color("c9b8a6"),
	"pavement_dark": Color("a8968a"),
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
	"red_light": Color("ff3355"),
	"amber_light": Color("ffb020"),
	"green_light": Color("3dff8a"),
	"hack": Color("7ff3ff"),
}

## Camden-style shopfront colours: loud, painted, saturated.
const FACADES: Array[Color] = [
	Color("ff5d8f"), Color("ffd23f"), Color("3bceac"), Color("7b5cff"),
	Color("ee4266"), Color("0ead69"), Color("ff8c42"), Color("4cc9f0"),
	Color("f72585"), Color("b5179e"), Color("2b2d42"), Color("e9c46a"),
]

static var _solid_xray: ShaderMaterial
static var _solid_plain: ShaderMaterial
static var _outline_xray: ShaderMaterial
static var _outline_plain: ShaderMaterial
static var _glow: ShaderMaterial
static var _xray_materials: Array[ShaderMaterial] = []


static func _ensure() -> void:
	if _solid_xray != null:
		return
	var solid_shader: Shader = load("res://shaders/toon_solid.gdshader")
	var outline_shader: Shader = load("res://shaders/toon_outline.gdshader")
	var glow_shader: Shader = load("res://shaders/window_glow.gdshader")

	_outline_xray = ShaderMaterial.new()
	_outline_xray.shader = outline_shader
	_outline_plain = ShaderMaterial.new()
	_outline_plain.shader = outline_shader
	_outline_plain.set_shader_parameter("xray_enabled", false)

	_solid_xray = ShaderMaterial.new()
	_solid_xray.shader = solid_shader
	_solid_xray.next_pass = _outline_xray
	_solid_plain = ShaderMaterial.new()
	_solid_plain.shader = solid_shader
	_solid_plain.set_shader_parameter("xray_enabled", false)
	_solid_plain.next_pass = _outline_plain

	_glow = ShaderMaterial.new()
	_glow.shader = glow_shader

	_xray_materials = [_solid_xray, _outline_xray, _glow]


## Material for solid boxes. `xray` decides whether it fades out when it
## blocks the camera's view of the player (buildings yes, ground no).
static func solid(xray := true) -> ShaderMaterial:
	_ensure()
	return _solid_xray if xray else _solid_plain


static func glow() -> ShaderMaterial:
	_ensure()
	return _glow


## Called every frame by the camera rig with the player's position.
static func update_focus(focus: Vector3, view_dir: Vector3, radius: float) -> void:
	_ensure()
	for m in _xray_materials:
		m.set_shader_parameter("focus_pos", focus)
		m.set_shader_parameter("view_dir", view_dir)
		m.set_shader_parameter("xray_radius", radius)


static func color(name: String) -> Color:
	return PALETTE.get(name, Color.MAGENTA)


## A coloured, outlined box. Centred on its position.
static func box(size: Vector3, tint: Color, xray := true) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = solid(xray)
	mi.set_instance_shader_parameter("albedo", tint)
	return mi


static func set_tint(mi: GeometryInstance3D, tint: Color) -> void:
	mi.set_instance_shader_parameter("albedo", tint)


static func set_glow(mi: GeometryInstance3D, tint: Color, energy: float) -> void:
	mi.set_instance_shader_parameter("emission", tint)
	mi.set_instance_shader_parameter("emission_energy", energy)


## Box plus a matching static collider, parented under `parent`.
static func solid_block(parent: Node3D, size: Vector3, pos: Vector3, tint: Color,
		xray := true, yaw := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.position = pos
	body.rotation.y = yaw
	var shape := CollisionShape3D.new()
	var box_shape := BoxShape3D.new()
	box_shape.size = size
	shape.shape = box_shape
	body.add_child(shape)
	body.add_child(box(size, tint, xray))
	parent.add_child(body)
	return body
