extends AnimatableBody3D
## A car that drives the RoadGenerator AI lanes with a RoadLaneAgent,
## keeps its distance from cars and pedestrians ahead, brakes for red
## lights, and can be hacked to stall in the road.

enum Kind { CAR, CAB, BUS }

@export var kind := Kind.CAR
@export var cruise_speed := 11.0
@export var accel := 5.0
@export var brake := 16.0
@export var stall_time := 6.0

var speed := 0.0
var agent: RoadLaneAgent
var length := 4.2
var _stall_left := 0.0
var _hazards: Array[MeshInstance3D] = []
var _blink := 0.0
var tint := Color.WHITE


func _ready() -> void:
	add_to_group("cars")
	add_to_group("blockers")
	sync_to_physics = false
	_build_body()
	agent = RoadLaneAgent.new()
	agent.name = "RoadLaneAgent"
	add_child(agent)

	var hackable := Hackable.new()
	hackable.display_name = ["Car", "Black cab", "Bus"][kind]
	hackable.handler = self
	hackable.position = Vector3(0, 1.6 if kind != Kind.BUS else 4.0, 0)
	add_child(hackable)


func _build_body() -> void:
	var size := Vector3(2.0, 1.1, 4.2)
	var cabin := Vector3(1.8, 0.8, 2.2)
	match kind:
		Kind.CAB:
			tint = Color("1d1b26")
			size = Vector3(2.0, 1.2, 4.4)
			cabin = Vector3(1.85, 1.0, 2.6)
		Kind.BUS:
			tint = Color("e63946")
			size = Vector3(2.6, 4.2, 10.5)
			cruise_speed = 8.5
		_:
			if tint == Color.WHITE:
				tint = StyleKit.FACADES[randi() % StyleKit.FACADES.size()]
	length = size.z

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position.y = size.y * 0.5 + 0.35
	add_child(col)

	var chassis := StyleKit.box(size, tint)
	chassis.position.y = size.y * 0.5 + 0.35
	add_child(chassis)
	if kind != Kind.BUS:
		var top := StyleKit.box(cabin, tint.lightened(0.15))
		top.position = Vector3(0, size.y + 0.35 + cabin.y * 0.5, 0.2)
		add_child(top)
		var glass := StyleKit.box(cabin * Vector3(1.02, 0.6, 0.9), Color("9fd8ff"))
		glass.position = top.position + Vector3(0, 0.05, 0)
		add_child(glass)
		if kind == Kind.CAB:
			var sign_box := StyleKit.box(Vector3(0.8, 0.25, 0.35), Color("ffd23f"))
			StyleKit.set_glow(sign_box, Color("ffd23f"), 1.5)
			sign_box.position = top.position + Vector3(0, cabin.y * 0.5 + 0.12, 0)
			add_child(sign_box)
	else:
		# Double-decker: two bands of windows and a white stripe.
		for row in [1.6, 3.4]:
			var band := StyleKit.box(Vector3(2.64, 0.75, 9.6), Color("9fd8ff"))
			band.position = Vector3(0, row, 0)
			add_child(band)
		var stripe := StyleKit.box(Vector3(2.66, 0.18, 10.52), Color("f4efe6"))
		stripe.position = Vector3(0, 2.45, 0)
		add_child(stripe)

	# Wheels: chunky dark blocks.
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			var wheel := StyleKit.box(Vector3(0.4, 0.75, 0.75), StyleKit.color("ink"))
			wheel.position = Vector3(x * (size.x * 0.5), 0.38, z * (size.z * 0.33))
			add_child(wheel)

	# Hazard lights for when the car is hacked.
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			var lamp := StyleKit.box(Vector3(0.35, 0.22, 0.1), Color("ffb020").darkened(0.6))
			lamp.position = Vector3(x * (size.x * 0.5 - 0.3), size.y * 0.6 + 0.35, z * (size.z * 0.5 + 0.02))
			add_child(lamp)
			_hazards.append(lamp)


## Put the car on the nearest lane to `pos`. Returns false if no lane found.
func place_on_road(pos: Vector3) -> bool:
	global_position = pos
	if agent.assign_nearest_lane() != OK:
		return false
	global_position = agent.move_along_lane(0.0)
	_face_along_lane()
	reset_physics_interpolation()
	return true


func hack_label() -> String:
	return "Stall %s" % ["car", "cab", "bus"][kind] if _stall_left <= 0.0 else "Restart engine"


func on_hacked() -> String:
	if _stall_left > 0.0:
		_stall_left = 0.0
		_set_hazards(false)
		return "Engine restarted"
	_stall_left = stall_time
	return "%s engine killed for %ds" % [["Car", "Cab", "Bus"][kind], int(stall_time)]


func is_stalled() -> bool:
	return _stall_left > 0.0


func forward() -> Vector3:
	return -global_basis.z


func _physics_process(delta: float) -> void:
	if not is_instance_valid(agent.current_lane):
		if agent.assign_nearest_lane() != OK:
			return

	var desired := cruise_speed
	if _stall_left > 0.0:
		_stall_left -= delta
		desired = 0.0
		_blink += delta
		_set_hazards(fmod(_blink, 0.6) < 0.3)
		if _stall_left <= 0.0:
			_set_hazards(false)
	else:
		var gap := _gap_ahead()
		# Ease off from 14 m out, stop about 2 m short of the obstacle.
		desired = cruise_speed * clampf((gap - 2.0) / 12.0, 0.0, 1.0)

	if desired < speed:
		speed = maxf(desired, speed - brake * delta)
	else:
		speed = minf(desired, speed + accel * delta)

	if speed > 0.01:
		global_position = agent.move_along_lane(speed * delta)
		_face_along_lane()


func _face_along_lane() -> void:
	var ahead := agent.test_move_along_lane(1.5)
	if not ahead.is_equal_approx(global_position):
		look_at(Vector3(ahead.x, global_position.y, ahead.z), Vector3.UP)


## Free distance in front of this car's nose before something blocks it.
func _gap_ahead() -> float:
	var pos := global_position
	var fwd := forward()
	var nose := length * 0.5
	var best := INF
	for node in get_tree().get_nodes_in_group("blockers"):
		if node == self:
			continue
		var other := node as Node3D
		var v := other.global_position - pos
		var along := v.dot(fwd)
		if along <= 0.0 or along > 40.0:
			continue
		var lateral := (v - fwd * along).length()
		if lateral > 2.0:
			continue
		var other_half := 0.5
		if other.has_method("forward"):
			other_half = other.get("length") * 0.5
		best = minf(best, along - nose - other_half)
	for node in get_tree().get_nodes_in_group("stop_lines"):
		var d: float = node.blocking_distance(pos, fwd)
		best = minf(best, d - nose)
	return best


func _set_hazards(on: bool) -> void:
	for lamp in _hazards:
		StyleKit.set_tint(lamp, Color("ffb020") if on else Color("ffb020").darkened(0.6))
		StyleKit.set_glow(lamp, Color("ffb020"), 3.0 if on else 0.0)
