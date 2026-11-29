extends Node3D
## The breakable top of a market stall (posts + striped canopy) or a tree
## (leafy canopy). The base stays in the merged street mesh; this part
## breaks:
##   stall  the canopy collapses, goods scatter, its card reader dies
##   tree   the leaves are blown off, the trunk stays

var kind := "stall"
var colour := Color("ff5d8f")
var reader: Node3D           # stall's card reader, if any
var broken := false
var _mesh: MeshInstance3D


func _ready() -> void:
	var b := StyleKit.Builder.new()
	var dmg := Damageable.new()
	dmg.handler = self
	dmg.auto_aim = false
	if kind == "stall":
		for post_x in [-1.5, 1.5]:
			b.box(Transform3D(Basis(), Vector3(post_x, 1.3, -0.7)), Vector3(0.15, 2.6, 0.15), Color("3e2f2a"))
		for k in 4:
			b.box(Transform3D(Basis(Vector3.RIGHT, -0.2), Vector3(-1.2 + k * 0.8, 2.7, -0.3)),
				Vector3(0.8, 0.2, 2.2), colour if k % 2 == 0 else Color("f4efe6"))
		dmg.max_hp = 60.0
		dmg.radius = 1.6
		dmg.position = Vector3(0, 1.6, 0)
		dmg.immune.assign(["taser", "emp"])
	else:
		b.box(Transform3D(Basis(), Vector3(0, 3.0, 0)), Vector3(2.6, 1.6, 2.6), colour)
		b.box(Transform3D(Basis(), Vector3(0, 4.3, 0)), Vector3(1.7, 1.2, 1.7), colour.lightened(0.15))
		dmg.max_hp = 60.0
		dmg.radius = 1.4
		dmg.position = Vector3(0, 3.4, 0)
		dmg.immune.assign(["taser", "melee", "emp"])
	_mesh = b.flush_to(self, "Canopy")
	add_child(dmg)


func on_destroyed(_kind: String, _from: Vector3) -> void:
	broken = true
	if kind == "stall":
		Fx.debris(self, Vector3(0, 1.2, 0), colour, 14, 0.25, 6.0)
		var tw := create_tween()
		tw.tween_property(_mesh, "rotation:z", 0.5, 0.3)
		tw.parallel().tween_property(_mesh, "position:y", -1.4, 0.35).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		if reader and reader.get("till") != null:
			reader.till = 0
	else:
		Fx.debris(self, Vector3(0, 3.4, 0), colour, 20, 0.35, 6.0)
		_mesh.visible = false
