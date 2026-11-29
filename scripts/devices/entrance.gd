extends Node3D
## A building's way in: a smart-locked front door (homes, banks) or a shop
## doorway with a roller shutter. Hackable, and the spot where you go inside.

const DOOR := Vector3(1.2, 2.3, 0.12)

var building: BuildingData
var world: Node
var _door: Node3D          # hinge pivot for the door leaf
var _shutter: MeshInstance3D
var _shutter_size := Vector3.ONE
var _bell_label: Label3D
var _bell_left := 0.0
var _glass: MeshInstance3D
var _leaf: MeshInstance3D


func _ready() -> void:
	add_to_group("entrances")
	if _uses_door():
		var door_cols := [Color("1a1024"), Color("ee4266"), Color("0ead69"), Color("4cc9f0"), Color("ffd23f")]
		var col: Color = door_cols[building.seed % 5] if building.use == "house" else Color("2b4a5c")
		_door = Node3D.new()
		_door.position = Vector3(-DOOR.x * 0.5, 0, -0.06)
		add_child(_door)
		_leaf = StyleKit.box(DOOR, col, 0.0, true, StyleKit.Tile.FRONT_DOOR)
		_leaf.position = Vector3(DOOR.x * 0.5, DOOR.y * 0.5 + 0.1, 0)
		_door.add_child(_leaf)
	if building.is_shop() and not _uses_door():
		# Shopfront glass lives here (not in the row mesh) so it can shatter.
		var glass_size := Vector3(building.width - 1.6, 2.1, 0.12)
		if building.shuttered:
			_glass = StyleKit.box(glass_size, StyleKit.color("window_dark"), 0.0, true, StyleKit.Tile.SHOPFRONT)
		else:
			_glass = StyleKit.box(glass_size, StyleKit.color("window_lit"), 0.5, true, StyleKit.Tile.SHOPFRONT)
			if world and world.get("_lit_meshes") != null:
				world._lit_meshes.append(_glass)
		_glass.position = Vector3(0, 1.4, -0.05)
		add_child(_glass)
	var dmg := Damageable.new()
	dmg.handler = self
	dmg.immune.assign(["taser", "melee", "emp"])
	if _uses_door():
		dmg.max_hp = 40.0
		dmg.position = Vector3(0, 1.25, -0.06)
		dmg.box_half = Vector3(0.65, 1.15, 0.2)
		dmg.radius = 1.2
	else:
		dmg.max_hp = 12.0
		dmg.position = Vector3(0, 1.4, -0.05)
		dmg.box_half = Vector3(building.width * 0.5 - 0.8, 1.05, 0.2)
		dmg.radius = 1.5
	add_child(dmg)
	if building.is_shop():
		_shutter_size = Vector3(building.width - 1.6, 2.1, 0.12)
		var tagged := building.seed % 3 != 0
		var tile: int = (StyleKit.Tile.GRAFFITI_A + building.seed % 3) if tagged else StyleKit.Tile.SHUTTER
		_shutter = StyleKit.box(_shutter_size, Color.WHITE if tagged else Color("a9adb8"), 0.0, true, tile)
		add_child(_shutter)
	var h := Hackable.new()
	h.display_name = "Front door" if building.use == "house" else ("Bank doors" if building.use == "bank" else "Shopfront")
	h.cooldown = 0.8
	h.handler = self
	h.position = Vector3(0, 2.0, -0.4)
	add_child(h)
	_refresh(true)


func _uses_door() -> bool:
	return building.use in ["house", "bank"]


func hack_actions() -> Array:
	var out := []
	if _uses_door():
		if building.locked:
			out.append(Hackable.action("unlock", "Unlock smart lock", 0.2, 2))
		else:
			out.append(Hackable.action("lock", "Lock the door", 0.1, 2))
		out.append(Hackable.action("bell", "Ring the doorbell", 0.0, 1))
	elif building.shuttered:
		out.append(Hackable.action("shutter_up", "Roll up shutter", 0.3, 3))
	else:
		out.append(Hackable.action("shutter_down", "Roll down shutter", 0.2, 5))
	return out


func on_hack(id: String) -> String:
	match id:
		"unlock":
			building.locked = false
			_refresh()
			return "Smart lock opened" + (" (alarm still armed!)" if building.alarm_armed else "")
		"lock":
			building.locked = true
			_refresh()
			return "Door locked"
		"bell":
			_bell_left = 2.0
			return "Ding dong..."
		"shutter_up":
			building.shuttered = false
			_refresh()
			return "Shutter rolled up"
		"shutter_down":
			building.shuttered = true
			_refresh()
			for ped in get_tree().get_nodes_in_group("pedestrians"):
				ped.panic_from(global_position, 6.0)
			return "Shutter slammed down"
	return ""


## Shot or blown in: the door or the shopfront glass is gone, and the way
## in is open. Breaking in with the alarm armed sets it off.
func on_destroyed(_kind: String, _from: Vector3) -> void:
	if _leaf:
		Fx.debris(self, Vector3(0, 1.2, -0.2), _leaf_colour(), 16, 0.3, 6.0)
		_door.visible = false
		building.locked = false
	if _glass:
		Fx.debris(self, Vector3(0, 1.4, -0.2), Color("bfe9ff"), 24, 0.18, 6.0)
		_glass.visible = false
		if world and world.get("_lit_meshes") != null:
			world._lit_meshes.erase(_glass)
		building.window_open = true
	if building.alarm_armed and world:
		world.trigger_alarm(building)


func _leaf_colour() -> Color:
	return Color("1a1024") if building.use == "house" else Color("2b4a5c")


## Door swings open while someone is inside or it's unlocked.
func set_open(open: bool) -> void:
	if _door:
		_door.rotation.y = -1.4 if open else (-0.25 if not building.locked else 0.0)


func _refresh(instant := false) -> void:
	set_open(false)
	if _shutter:
		var down := building.shuttered
		_shutter.visible = true
		var target_y := 1.4 if down else 3.2
		var target_scale := 1.0 if down else 0.12
		if instant:
			_shutter.position = Vector3(0, target_y, -0.1)
			_shutter.scale.y = target_scale
		else:
			var tw := create_tween().set_parallel()
			tw.tween_property(_shutter, "position:y", target_y, 0.6)
			tw.tween_property(_shutter, "scale:y", target_scale, 0.6)


func _process(delta: float) -> void:
	if _bell_left > 0.0:
		_bell_left -= delta
		if _bell_label == null:
			_bell_label = Fx.alert_label("DING DONG", StyleKit.color("hack"))
			_bell_label.position = Vector3(0, 3.0, -0.5)
			add_child(_bell_label)
		_bell_label.visible = _bell_left > 0.0
