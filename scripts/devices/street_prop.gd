extends Node3D
## Small breakable street furniture: wheelie bins, benches, bollards and
## red phone boxes. Shoot them, blow them up, or drive through them.
##   bin        tips over and spills rubbish
##   bench      breaks into planks
##   bollard    sinks into the pavement
##   phone_box  glass shatters (and it can be hacked: "Ring it")

var kind := "bin"
var broken := false
var dmg: Damageable
var _mesh: MeshInstance3D
var _glass: MeshInstance3D


func _ready() -> void:
	add_to_group("street_props")
	var b := StyleKit.Builder.new()
	var hp := 30.0
	var radius := 0.6
	var centre_y := 0.6
	match kind:
		"bin":
			var col: Color = [Color("2e7d32"), Color("263238"), Color("1565c0")][randi() % 3]
			b.box(Transform3D(Basis(), Vector3(0, 0.55, 0)), Vector3(0.7, 1.1, 0.75), col)
			b.box(Transform3D(Basis(), Vector3(0, 1.14, 0.05)), Vector3(0.75, 0.1, 0.85), col.darkened(0.3))
			hp = 20.0
		"bench":
			for i in 3:
				b.box(Transform3D(Basis(), Vector3(0, 0.48, -0.25 + i * 0.25)), Vector3(1.8, 0.08, 0.2), Color("8d6e63"), 0.0, true, StyleKit.Tile.BOARDS)
			b.box(Transform3D(Basis(), Vector3(0, 0.85, 0.38)), Vector3(1.8, 0.4, 0.08), Color("8d6e63"), 0.0, true, StyleKit.Tile.BOARDS)
			for x in [-0.8, 0.8]:
				b.box(Transform3D(Basis(), Vector3(x, 0.24, 0)), Vector3(0.1, 0.48, 0.7), Color("2d2a3e"))
			hp = 30.0
			radius = 0.9
			centre_y = 0.5
		"bollard":
			b.box(Transform3D(Basis(), Vector3(0, 0.5, 0)), Vector3(0.25, 1.0, 0.25), Color("2d2a3e"))
			b.box(Transform3D(Basis(), Vector3(0, 0.85, 0)), Vector3(0.27, 0.12, 0.27), Color("ffd23f"))
			hp = 60.0
			radius = 0.4
			centre_y = 0.5
		"phone_box":
			b.box(Transform3D(Basis(), Vector3(0, 1.3, 0)), Vector3(1.0, 2.6, 1.0), Color("d62828"))
			b.box(Transform3D(Basis(), Vector3(0, 2.7, 0)), Vector3(1.1, 0.2, 1.1), Color("b71c1c"))
			_glass = StyleKit.box(Vector3(0.8, 1.6, 1.04), Color("bfe9ff"), 0.15, true, StyleKit.Tile.SASH_WINDOW)
			_glass.position = Vector3(0, 1.35, 0)
			add_child(_glass)
			hp = 40.0
			radius = 0.8
			centre_y = 1.3
			var h := Hackable.new()
			h.display_name = "Phone box"
			h.handler = self
			h.position = Vector3(0, 2.2, 0)
			add_child(h)
	_mesh = b.flush_to(self, "Body")
	dmg = Damageable.new()
	dmg.max_hp = hp
	dmg.radius = radius
	dmg.position = Vector3(0, centre_y, 0)
	dmg.handler = self
	dmg.auto_aim = false
	dmg.immune.assign(["taser", "emp"])
	add_child(dmg)


func hack_actions() -> Array:
	return [Hackable.action("ring", "Ring it", 0.0, 2)] if not broken else []


func on_hack(_id: String) -> String:
	for ped in get_tree().get_nodes_in_group("pedestrians"):
		ped.panic_from(global_position, 6.0)
	return "The phone box rings and rings..."


func on_destroyed(_kind: String, _from: Vector3) -> void:
	broken = true
	var tw := create_tween()
	match kind:
		"bin":
			Fx.debris(self, Vector3(0, 0.6, 0), Color("6d6a5a"), 12, 0.22, 5.0)
			tw.tween_property(self, "rotation:x", -PI * 0.5, 0.35).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			tw.parallel().tween_property(self, "position:y", position.y + 0.35, 0.35)
		"bench":
			Fx.debris(self, Vector3(0, 0.5, 0), Color("8d6e63"), 6, 0.5, 5.0)
			_mesh.visible = false
		"bollard":
			tw.tween_property(self, "position:y", position.y - 0.95, 0.5)
		"phone_box":
			Fx.debris(self, Vector3(0, 1.4, 0), Color("bfe9ff"), 16, 0.16, 5.0)
			_glass.visible = false
