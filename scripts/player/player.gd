extends CharacterBody3D
## Placeholder blocky hacker. Built from boxes so it already reads as a
## voxel character; swap the parts for imported MagicaVoxel meshes in Stage 3.
## Movement is relative to the camera, so controls stay right at any angle.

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
	var speed := sprint_speed if Input.is_action_pressed("sprint") else walk_speed

	var horizontal := Vector3(velocity.x, 0, velocity.z)
	horizontal = horizontal.move_toward(wish * speed, accel * delta)
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	if not is_on_floor():
		velocity.y -= 24.0 * delta
	else:
		velocity.y = -0.5
	move_and_slide()

	if horizontal.length() > 0.3:
		var target_yaw := atan2(-horizontal.x, -horizontal.z)
		_visual.rotation.y = lerp_angle(_visual.rotation.y, target_yaw, 1.0 - exp(-turn_rate * delta))
	_animate(delta, horizontal.length())


func _animate(delta: float, speed: float) -> void:
	var moving := clampf(speed / walk_speed, 0.0, 1.6)
	_walk_phase += delta * (4.0 + speed * 1.3)
	var swing := sin(_walk_phase) * 0.7 * moving
	(_parts["leg_l"] as Node3D).rotation.x = swing
	(_parts["leg_r"] as Node3D).rotation.x = -swing
	(_parts["arm_l"] as Node3D).rotation.x = -swing * 0.8
	# Right arm stays raised a little, holding the phone up.
	(_parts["arm_r"] as Node3D).rotation.x = lerpf(-0.9, swing * 0.4, moving * 0.6)
	# Bouncy stylised bob instead of a realistic gait.
	_visual.position.y = absf(sin(_walk_phase)) * 0.12 * moving
