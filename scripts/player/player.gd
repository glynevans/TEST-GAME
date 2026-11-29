extends CharacterBody3D
## Placeholder blocky hacker. Built from boxes so it already reads as a
## voxel character; swap the parts for imported MagicaVoxel meshes in Stage 3.
## Movement is relative to the camera, so controls stay right at any angle.
##
## Crouch and cover (Space, or CROUCH on touch):
##   Space in the open      crouch: slower, steadier aim, smaller target
##   Space facing a car/wall take cover: back to it, slide along it, stop at
##                           the edge. Aim (right mouse / aim stick) or fire
##                           to pop out; let go to duck back. Space again, or
##                           walking away from it, leaves cover.
## While a gun is up (aiming or just fired) the body faces the aim point and
## the legs strafe, top-down shooter style.

@export var walk_speed := 6.5
@export var sprint_speed := 10.5
@export var accel := 40.0
@export var turn_rate := 14.0
@export var camera_rig_path: NodePath

var _rig: IsoCameraRig
var _visual: Node3D
var _parts := {}
var _walk_phase := 0.0
var hack: HackController
var weapons: WeaponController
## The car being driven, or null on foot.
var vehicle: Node3D
var _collision: CollisionShape3D

const CROUCH_SPEED := 3.0
const COVER_SPEED := 3.2
const AIM_SPEED := 3.6
const COVER_REACH := 1.6
const COVER_GAP := 0.5

var crouched := false
var in_cover := false
var cover_low := true           # low cover (car, counter): crouch behind it
var cover_normal := Vector3.ZERO  # points from the cover towards the player
var cover_edge := 0             # -1 / 1 when stopped at an edge, else 0
var popped := false             # out of cover, shooting
var aim_dir := Vector3.ZERO     # set by WeaponController while a gun is up
var _capsule: CapsuleShape3D
var _leave_timer := 0.0

func _ready() -> void:
	add_to_group("blockers")
	add_to_group("player")
	_rig = get_node_or_null(camera_rig_path) as IsoCameraRig

	var col := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.45
	capsule.height = 1.9
	col.shape = capsule
	col.position.y = 0.95
	add_child(col)
	_collision = col
	_capsule = capsule

	_build_body()

	StyleKit.use_player_material(_visual, true)

	hack = HackController.new()
	hack.name = "HackController"
	hack.position.y = 0.0
	add_child(hack)

	weapons = WeaponController.new()
	weapons.name = "Weapons"
	add_child(weapons)


func _build_body() -> void:
	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	# name: [size, position, colour]
	var spec := {
		"leg_l": [Vector3(0.3, 0.8, 0.32), Vector3(-0.17, 0.4, 0), StyleKit.color("jeans")],
		"leg_r": [Vector3(0.3, 0.8, 0.32), Vector3(0.17, 0.4, 0), StyleKit.color("jeans")],
		"torso": [Vector3(0.72, 0.72, 0.42), Vector3(0, 1.16, 0), StyleKit.color("hoodie")],
		"arm_l": [Vector3(0.22, 0.66, 0.24), Vector3(-0.48, 1.16, 0), StyleKit.color("hoodie")],
		"arm_r": [Vector3(0.22, 0.66, 0.24), Vector3(0.48, 1.16, 0), StyleKit.color("hoodie")],
		"head": [Vector3(0.52, 0.5, 0.5), Vector3(0, 1.78, 0), StyleKit.color("skin")],
		"beanie": [Vector3(0.56, 0.2, 0.54), Vector3(0, 2.1, 0), StyleKit.color("beanie")],
		"visor": [Vector3(0.44, 0.1, 0.06), Vector3(0, 1.84, -0.26), StyleKit.color("ink")],
	}
	for part_name: String in spec:
		var s: Array = spec[part_name]
		var pivot := Node3D.new()
		pivot.name = part_name
		var size: Vector3 = s[0]
		var pos: Vector3 = s[1]
		var is_limb := part_name.begins_with("leg") or part_name.begins_with("arm")
		# Limbs pivot from their top so they can swing.
		if is_limb:
			pivot.position = pos + Vector3.UP * size.y * 0.5
		else:
			pivot.position = pos
		var mesh := StyleKit.box(size, s[2])
		if is_limb:
			mesh.position.y = -size.y * 0.5
		pivot.add_child(mesh)
		_visual.add_child(pivot)
		_parts[part_name] = pivot

	# Glowing phone in the right hand: the hacking tool.
	var phone := StyleKit.box(Vector3(0.14, 0.24, 0.05), StyleKit.color("phone"), 0.8)
	phone.position = Vector3(0, -0.66, -0.12)
	(_parts["arm_r"] as Node3D).add_child(phone)


func enter_vehicle(car: Node3D) -> void:
	vehicle = car
	_visual.visible = false
	_collision.disabled = true
	velocity = Vector3.ZERO


func exit_vehicle() -> void:
	if vehicle == null:
		return
	var car := vehicle
	vehicle = null
	# Out of the driver's side.
	global_position = car.global_position + car.global_basis.x * -2.2 + Vector3.UP * 0.2
	reset_physics_interpolation()
	_visual.visible = true
	_collision.disabled = false


func _unhandled_input(event: InputEvent) -> void:
	if vehicle == null and event.is_action_pressed("crouch"):
		crouch_or_cover()


## Space / CROUCH: leave cover, take cover if something's right in front,
## otherwise toggle crouching.
func crouch_or_cover() -> void:
	if in_cover:
		leave_cover()
		return
	if try_take_cover():
		return
	set_crouched(not crouched)


func set_crouched(on: bool) -> void:
	crouched = on
	_capsule.height = 1.25 if on else 1.9
	_collision.position.y = _capsule.height * 0.5


## Look for a car or wall within reach (facing / moving direction first).
func try_take_cover() -> bool:
	var dirs: Array[Vector3] = []
	var h := Vector3(velocity.x, 0, velocity.z)
	if h.length() > 0.5:
		dirs.append(h.normalized())
	dirs.append(-_visual.global_basis.z)
	# Then the nearest surface in any direction.
	var around: Array = []
	for k in 8:
		var a := k * TAU / 8.0
		var d8 := Vector3(cos(a), 0, sin(a))
		var h8 := _ray(global_position + Vector3.UP * 0.7, d8, COVER_REACH)
		if not h8.is_empty():
			around.append([global_position.distance_to(h8.position), d8])
	around.sort_custom(func(x, y): return x[0] < y[0])
	for entry in around:
		dirs.append(entry[1])
	for d in dirs:
		var hit := _ray(global_position + Vector3.UP * 0.7, Vector3(d.x, 0, d.z).normalized(), COVER_REACH)
		if hit.is_empty():
			continue
		var n: Vector3 = hit.normal
		n.y = 0.0
		if n.length() < 0.5:
			continue
		in_cover = true
		cover_normal = n.normalized()
		cover_low = _cover_height(hit.collider) < 1.75
		cover_edge = 0
		set_crouched(cover_low)
		var p: Vector3 = hit.position + cover_normal * COVER_GAP
		global_position = Vector3(p.x, global_position.y, p.z)
		velocity = Vector3.ZERO
		return true
	return false


func leave_cover() -> void:
	in_cover = false
	popped = false
	cover_edge = 0
	set_crouched(false)


## Is the player shielded from a shot coming from `origin`? (For Stage 4
## police: in cover, ducked, and the shooter is on the far side.)
func is_protected_from(origin: Vector3) -> bool:
	if not in_cover or popped:
		return false
	var to_shooter := origin - global_position
	to_shooter.y = 0.0
	return to_shooter.normalized().dot(cover_normal) < -0.2


func _ray(from: Vector3, dir: Vector3, dist: float) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * dist)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)


func _cover_height(collider: Object) -> float:
	if collider == null:
		return 3.0
	if collider.has_method("can_steal"):
		return 4.5 if collider.get("kind") == 2 else 1.5   # bus = tall cover
	for c in (collider as Node).get_children():
		if c is CollisionShape3D and c.shape is BoxShape3D:
			var top: float = (c as CollisionShape3D).global_position.y + (c.shape as BoxShape3D).size.y * 0.5
			return top
	return 3.0


func _physics_process(delta: float) -> void:
	if vehicle:
		# Ride along inside the car (keeps the camera and hacking with you).
		global_position = vehicle.global_position + Vector3.UP * 0.3
		return
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var fwd := Vector3.FORWARD
	var right := Vector3.RIGHT
	if _rig:
		var gb := _rig.ground_basis()
		fwd = gb[0]
		right = gb[1]
	var wish := (right * input.x - fwd * input.y)
	if wish.length() > 1.0:
		wish = wish.normalized()
	var armed := aim_dir != Vector3.ZERO
	popped = in_cover and armed

	var speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed
	if crouched:
		speed = CROUCH_SPEED
	if armed:
		speed = minf(speed, AIM_SPEED)
	if in_cover:
		wish = _cover_move(wish, delta)
		speed = COVER_SPEED

	var horizontal := Vector3(velocity.x, 0, velocity.z)
	horizontal = horizontal.move_toward(wish * speed, accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if not is_on_floor():
		velocity.y -= 24.0 * delta
	else:
		velocity.y = -0.5
	move_and_slide()
	if in_cover:
		_stick_to_cover()

	# Facing: the aim point while a gun is up, the cover's open side while
	# hiding, else the way you walk.
	var face := Vector3.ZERO
	if armed:
		face = aim_dir
	elif in_cover:
		face = cover_normal
	elif horizontal.length() > 0.3:
		face = horizontal.normalized()
	if face != Vector3.ZERO:
		var target_yaw := atan2(-face.x, -face.z)
		var rate := turn_rate * (2.0 if armed else 1.0)
		_visual.rotation.y = lerp_angle(_visual.rotation.y, target_yaw, 1.0 - exp(-rate * delta))
	_animate(delta, horizontal.length())


## Slide along the cover; stop at its edges; walking away for a moment leaves.
func _cover_move(wish: Vector3, delta: float) -> Vector3:
	if wish.dot(cover_normal) > 0.6:
		_leave_timer += delta
		if _leave_timer > 0.18:
			leave_cover()
			return wish
	else:
		_leave_timer = 0.0
	var tangent := cover_normal.cross(Vector3.UP).normalized()
	var along := wish.dot(tangent)
	if absf(along) < 0.1:
		return Vector3.ZERO
	var side := signf(along)
	# Is there still cover a step further along?
	var probe := global_position + tangent * side * 0.55 + Vector3.UP * 0.7
	if _ray(probe, -cover_normal, COVER_GAP + 0.6).is_empty():
		cover_edge = int(side)
		return Vector3.ZERO
	cover_edge = 0
	return tangent * along


## Keep a fixed gap to the cover surface (it can be a moving car).
func _stick_to_cover() -> void:
	var hit := _ray(global_position + Vector3.UP * 0.7, -cover_normal, COVER_GAP + 1.2)
	if hit.is_empty():
		leave_cover()
		return
	var n: Vector3 = hit.normal
	n.y = 0.0
	if n.length() > 0.5:
		cover_normal = n.normalized()
	var p: Vector3 = hit.position + cover_normal * COVER_GAP
	global_position = Vector3(p.x, global_position.y, p.z)


func _animate(delta: float, speed: float) -> void:
	var moving := clampf(speed / walk_speed, 0.0, 1.6)
	_walk_phase += delta * (4.0 + speed * 1.3)
	var swing := sin(_walk_phase) * 0.7 * moving
	var low := crouched and not (in_cover and popped and cover_low)
	var bend := 1.2 if low else 0.0
	(_parts["leg_l"] as Node3D).rotation.x = swing * (0.5 if low else 1.0) + bend
	(_parts["leg_r"] as Node3D).rotation.x = -swing * (0.5 if low else 1.0) - bend * 0.3
	(_parts["arm_l"] as Node3D).rotation.x = -swing * 0.8
	var armed := aim_dir != Vector3.ZERO
	# Gun arm points forward when aiming; otherwise holds the phone up.
	var arm_target := -1.55 if armed else lerpf(-0.9, swing * 0.4, moving * 0.6)
	var arm_r := _parts["arm_r"] as Node3D
	arm_r.rotation.x = lerpf(arm_r.rotation.x, arm_target, 1.0 - exp(-20.0 * delta))
	# Crouch lowers the body; popping out of tall cover leans out at the edge.
	var base_y := -0.55 if low else 0.0
	_visual.position.y = base_y + absf(sin(_walk_phase)) * 0.12 * moving
	var lean := Vector3.ZERO
	if in_cover and popped and not cover_low and cover_edge != 0:
		lean = cover_normal.cross(Vector3.UP).normalized() * cover_edge * 0.75
	_visual.position.x = lean.x
	_visual.position.z = lean.z
