class_name InsideController
extends Node
## Going in and out of buildings.
##   C (or USE)   next to a door you can open: go inside. Inside: leave.
##   PgUp / PgDn  inside: go up or down a floor (scanner: scan a floor)
## Inside, the building's solid collider is swapped for walls with a doorway
## and the partition walls; the floors above and the walls are cut away so
## you can see the rooms; the camera moves in.

const USE_RANGE := 3.2
const CAR_RANGE := 3.6
const DRIVE_ZOOM := 46.0
const INSIDE_ZOOM := 18.0

var world: Node
var inside: BuildingData
var floor_index := 0
var _colliders: Node3D
var _entrance: Node3D
var _zoom_before := 34.0


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("use"):
		try_use()
	elif event.is_action_pressed("floor_up"):
		change_floor(1)
	elif event.is_action_pressed("floor_down"):
		change_floor(-1)


## The entrance you could use right now (or null).
func nearest_entrance() -> Node3D:
	var me: Vector3 = world.player.global_position
	var best: Node3D = null
	var best_d := USE_RANGE
	for e in get_tree().get_nodes_in_group("entrances"):
		var d: float = (e as Node3D).global_position.distance_to(me)
		if d < best_d:
			best = e
			best_d = d
	return best


## The nearest car you could steal (or null).
func nearest_car() -> Node3D:
	var me: Vector3 = world.player.global_position
	var best: Node3D = null
	var best_d := CAR_RANGE
	for c in get_tree().get_nodes_in_group("cars"):
		var d: float = (c as Node3D).global_position.distance_to(me)
		if d < best_d and c.can_steal():
			best = c
			best_d = d
	return best


## Text for the HUD / USE button, or "" when there's nothing to use.
func use_prompt() -> String:
	if world.player.vehicle:
		return "Get out"
	if inside:
		return "Leave"
	var car := nearest_car()
	var e := nearest_entrance()
	if car and (e == null or _closer(car, e)):
		return "Steal car" if (car.unlocked or not car.has_driver) else "Carjack"
	if e == null:
		return ""
	return "Go inside" if e.building.can_enter() else "Locked"


func _closer(a: Node3D, b: Node3D) -> bool:
	var me: Vector3 = world.player.global_position
	return a.global_position.distance_to(me) <= b.global_position.distance_to(me)


func try_use() -> bool:
	var player = world.player
	if player.vehicle:
		var car: Node3D = player.vehicle
		car.park()
		player.exit_vehicle()
		world.camera_rig.target_zoom = _zoom_before
		world.camera_rig.look_offset = Vector3.ZERO
		return true
	if inside:
		leave()
		return true
	var car := nearest_car()
	var e := nearest_entrance()
	if car and (e == null or _closer(car, e)):
		world.session.say(car.take(player))
		player.enter_vehicle(car)
		_zoom_before = world.camera_rig.target_zoom
		world.camera_rig.target_zoom = DRIVE_ZOOM
		return true
	if e == null:
		return false
	var b: BuildingData = e.building
	if not b.can_enter():
		var why := "shutter is down" if b.shuttered else "door is locked"
		world.session.say("The %s. Hack it, or pop a window latch." % why)
		return false
	enter(b, e)
	return true


func enter(b: BuildingData, entrance: Node3D) -> void:
	inside = b
	_entrance = entrance
	floor_index = 0
	if b.alarm_armed:
		world.trigger_alarm(b)
	if not b.breached:
		_set_exterior_collision(b, false)
		_build_colliders()
	var door_local: Vector3 = b.doors[0].origin
	_place_player(b.lot * Vector3(door_local.x, 0.2, b.front_z() + 1.2))
	entrance.set_open(true)
	_zoom_before = world.camera_rig.target_zoom
	world.camera_rig.target_zoom = INSIDE_ZOOM
	world.scanner.set_inside(b, 0)
	world.session.say("Inside: %s" % (b.sign_text if b.sign_text != "" else "a house (%s)" % b.variant))


## Walked in through a blown-open wall: no door, no teleport.
func enter_open(b: BuildingData) -> void:
	inside = b
	_entrance = null
	floor_index = 0
	if b.alarm_armed:
		world.trigger_alarm(b)
	_zoom_before = world.camera_rig.target_zoom
	world.camera_rig.target_zoom = INSIDE_ZOOM
	world.scanner.set_inside(b, 0)


func leave() -> void:
	if inside == null:
		return
	var b := inside
	if b.breached:
		# Walked back out through the hole (or pressed C): stay where you are.
		if _entrance == null:
			world.camera_rig.target_zoom = _zoom_before
			inside = null
			floor_index = 0
			world.scanner.set_inside(null)
			return
	else:
		_free_colliders()
		_set_exterior_collision(b, true)
	var door_local: Vector3 = b.doors[0].origin
	_place_player(b.lot * Vector3(door_local.x, 0.3, b.front_z() - 1.6))
	if _entrance:
		_entrance.set_open(false)
	world.camera_rig.target_zoom = _zoom_before
	inside = null
	floor_index = 0
	world.scanner.set_inside(null)


func change_floor(delta: int) -> void:
	if inside == null:
		world.scanner.change_floor(delta)
		return
	if inside.breached:
		world.session.say("The upper floors have caved in")
		return
	var target := clampi(floor_index + delta, 0, inside.floors - 1)
	if target == floor_index:
		return
	floor_index = target
	_build_colliders()
	var p: Vector3 = world.player.global_position
	_place_player(Vector3(p.x, BuildingData.floor_base(floor_index) + 0.3, p.z))
	world.scanner.set_inside(inside, floor_index)


func _place_player(pos: Vector3) -> void:
	world.player.global_position = pos
	world.player.velocity = Vector3.ZERO
	world.player.reset_physics_interpolation()


func _set_exterior_collision(b: BuildingData, on: bool) -> void:
	if b.body == null:
		return
	for c in b.body.get_children():
		if c is CollisionShape3D:
			# Immediately, so physics never shoves the player back out of
			# the doorway before the collider goes away.
			c.disabled = not on


## Outer walls (doorway in the front), partitions, and a floor slab.
func _build_colliders() -> void:
	_free_colliders()
	_colliders = Node3D.new()
	_colliders.name = "InsideColliders"
	world.add_child(_colliders)
	var b := inside
	var y0 := BuildingData.floor_base(floor_index)
	var h := BuildingData.floor_top(floor_index) - y0
	var lot := b.lot
	var hw := b.width * 0.5 - 0.1
	var hd := b.depth * 0.5 - 0.1
	var t := 0.2
	var door_x: float = b.doors[0].origin.x
	var walls := [
		[Vector3(0, y0 + h * 0.5, hd), Vector3(hw * 2.0, h, t)],                      # back
		[Vector3(-hw, y0 + h * 0.5, 0), Vector3(t, h, hd * 2.0)],                     # left
		[Vector3(hw, y0 + h * 0.5, 0), Vector3(t, h, hd * 2.0)],                      # right
	]
	# Front wall, with a doorway on the ground floor.
	if floor_index == 0:
		var left_w := (door_x - 0.8) + hw
		var right_w := hw - (door_x + 0.8)
		if left_w > 0.1:
			walls.append([Vector3(-hw + left_w * 0.5, y0 + h * 0.5, -hd), Vector3(left_w, h, t)])
		if right_w > 0.1:
			walls.append([Vector3(hw - right_w * 0.5, y0 + h * 0.5, -hd), Vector3(right_w, h, t)])
	else:
		walls.append([Vector3(0, y0 + h * 0.5, -hd), Vector3(hw * 2.0, h, t)])
		walls.append([Vector3(0, y0 - 0.1, 0), Vector3(hw * 2.0, 0.2, hd * 2.0)])      # floor
	for w in walls:
		StyleKit.collider(_colliders, lot * Transform3D(Basis(), w[0]), w[1])
	for seg: Array in InteriorBuilder._partitions(b, floor_index, b.width * 0.5 - 0.3, b.front_z() + 0.3, -b.front_z() - 0.3):
		var a: Vector2 = seg[0]
		var c: Vector2 = seg[1]
		var mid := (a + c) * 0.5
		var size := Vector3(maxf(absf(c.x - a.x), 0.15), h, maxf(absf(c.y - a.y), 0.15))
		StyleKit.collider(_colliders, lot * Transform3D(Basis(), Vector3(mid.x, y0 + h * 0.5, mid.y)), size)


func _free_colliders() -> void:
	if _colliders:
		_colliders.queue_free()
		_colliders = null


func _physics_process(_delta: float) -> void:
	if inside == null:
		# Walking in through a blown-open wall.
		if world.scanner.has_breaches and world.player.vehicle == null:
			for b: BuildingData in world.buildings:
				if b.breached:
					var l: Vector3 = b.lot.affine_inverse() * world.player.global_position
					if absf(l.x) < b.width * 0.5 - 0.6 and absf(l.z) < b.depth * 0.5 - 0.6:
						enter_open(b)
						return
		return
	# Safety net: if you somehow end up outside the footprint, you've left.
	var local: Vector3 = inside.lot.affine_inverse() * world.player.global_position
	if absf(local.x) > inside.width * 0.5 + 1.5 or absf(local.z) > inside.depth * 0.5 + 1.5:
		leave()
