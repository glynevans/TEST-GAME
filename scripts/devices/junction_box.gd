extends Node3D
## Street-side power cabinet. Hack: black out the whole block for a while
## (lamps, shop windows, flats), or surge it to blow every lamp nearby.

const BLACKOUT_TIME := 20.0

var world: Node   # the level, which knows how to black itself out


func _ready() -> void:
	add_to_group("junctions")
	var b := StyleKit.Builder.new()
	b.box(Transform3D(Basis(), Vector3(0, 0.8, 0)), Vector3(1.2, 1.6, 0.6), Color("3d5a4c"))
	b.box(Transform3D(Basis(), Vector3(0, 1.2, -0.31)), Vector3(0.3, 0.3, 0.04), Color("ffd23f"), 0.4)
	b.flush_to(self, "Body")
	StyleKit.collider(self, Transform3D(Basis(), Vector3(0, 0.8, 0)), Vector3(1.2, 1.6, 0.6))
	var dmg := Damageable.new()
	dmg.max_hp = 60.0
	dmg.radius = 0.8
	dmg.position = Vector3(0, 0.8, 0)
	dmg.immune.assign(["taser", "melee"])
	dmg.handler = self
	add_child(dmg)

	var hackable := Hackable.new()
	hackable.display_name = "Junction box"
	hackable.cooldown = 4.0
	hackable.handler = self
	hackable.position = Vector3(0, 1.4, 0)
	add_child(hackable)


func can_hack() -> bool:
	return world != null and not world.blackout_active()


func hack_actions() -> Array:
	return [
		Hackable.action("blackout", "Blackout block", 1.0, 30),
		Hackable.action("surge", "Surge: pop lamps", 0.6, 15),
	]


## Shot to bits: it blows and takes the block's power with it.
func on_destroyed(_kind: String, _from: Vector3) -> void:
	Fx.explosion(get_parent(), global_position + Vector3.UP, Color("3d5a4c"))
	world.camera_rig.shake(0.4)
	world.damage_facade(global_position, 4.0)
	if not world.blackout_active():
		world.blackout(BLACKOUT_TIME)
	Damageable.blast(get_tree(), global_position, 3.0, 20.0)


func on_hack(id: String) -> String:
	if id == "blackout":
		world.blackout(BLACKOUT_TIME)
		return "BLACKOUT: the block goes dark"
	var popped := 0
	for lamp in get_tree().get_nodes_in_group("street_lamps"):
		if lamp.global_position.distance_to(global_position) < 30.0 and lamp.can_hack():
			lamp.on_hack("overload")
			popped += 1
	return "Power surge popped %d lamps" % popped
