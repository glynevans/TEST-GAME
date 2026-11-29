extends SceneTree
## Stage 1 logic checks. Run headless:
##   godot --headless --path . --script res://tools/tests/run_tests.gd
## Exits 1 on any failure.

var _failures := 0


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var world: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await _frames(20)

	# --- Road and traffic -------------------------------------------------
	var lanes: Array = world.ai_lanes()
	_check(lanes.size() >= 2, "AI lanes generated (%d)" % lanes.size())
	var looped := true
	for lane: RoadLane in lanes:
		if lane.get_node_or_null(lane.lane_next) == null:
			looped = false
	_check(looped, "every lane continues into a next lane (closed loop)")

	var cars := get_nodes_in_group("cars")
	_check(cars.size() >= 8, "cars spawned (%d)" % cars.size())
	var start := {}
	for car: Node3D in cars:
		start[car] = car.global_position
	await _seconds(3.0)
	var moved := 0
	for car: Node3D in cars:
		if is_instance_valid(car) and car.global_position.distance_to(start[car]) > 5.0:
			moved += 1
	_check(moved >= cars.size() - 2, "cars drive along the loop (%d/%d moved > 5 m)" % [moved, cars.size()])
	var on_lane := 0
	for car in cars:
		if is_instance_valid(car) and is_instance_valid(car.agent.current_lane):
			on_lane += 1
	_check(on_lane == cars.size(), "all cars still assigned to a lane (%d/%d)" % [on_lane, cars.size()])

	# --- Camera really rotates around a 3D world ----------------------------
	var rig: IsoCameraRig = world.camera_rig
	_check(rig.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "camera is orthographic isometric")
	var before := rig.view_direction()
	rig.rotate_step(1)
	await _seconds(1.2)
	var after := rig.view_direction()
	var turned := rad_to_deg(Vector2(before.x, before.z).angle_to(Vector2(after.x, after.z)))
	_check(absf(absf(turned) - 90.0) < 3.0, "E rotates the view 90 degrees (turned %.1f)" % turned)
	rig.snap_to(deg_to_rad(200.0), deg_to_rad(-60.0))
	_check(absf(fposmod(rad_to_deg(rig.yaw), 360.0) - 200.0) < 0.5, "free rotation to any angle")
	var gb := rig.ground_basis()
	var fwd_flat := Vector3(rig.view_direction().x, 0, rig.view_direction().z).normalized()
	_check(gb[0].dot(fwd_flat) > 0.99, "W moves 'up the screen' at any camera angle")

	# --- Hacking a traffic light stops traffic ------------------------------
	var light: Node3D = world.lights[0]
	var player: CharacterBody3D = world.player
	player.global_position = light.global_position + Vector3(0, 0.2, 0) \
		+ Vector3.UP.cross(light.stop_dir).normalized() * 3.0
	player.reset_physics_interpolation()
	await _frames(5)
	var hc: HackController = player.hack
	_check(hc.current != null, "a hackable target is in range near the light")
	# Pick the light itself (Tab cycles if a car is closer).
	var tries := 0
	while hc.current != light.hackable and tries < 10:
		hc._cycle_offset += 1
		await _frames(1)
		tries += 1
	_check(hc.current == light.hackable, "can target the traffic light")
	var msg := hc.try_hack()
	_check(msg.contains("RED"), "hack forces the light red ('%s')" % msg)
	# Move the player off the road area so only the light holds traffic.
	player.global_position += Vector3.UP.cross(light.stop_dir).normalized() * 6.0
	await _seconds(6.0)
	var held := 0
	for car: Node3D in get_nodes_in_group("cars"):
		var d: float = light.blocking_distance(car.global_position, car.forward())
		if d < 14.0 and car.speed < 0.5:
			held += 1
	_check(held >= 1, "at least one car is waiting at the red light (%d)" % held)
	await _seconds(4.5)
	_check(light.state == 0, "light returns to green on its own")

	# --- Hacking a car stalls it --------------------------------------------
	var car0: Node3D = get_nodes_in_group("cars")[0]
	car0.on_hacked()
	await _seconds(1.5)
	_check(car0.is_stalled() and car0.speed < 0.5, "hacked car stalls")

	world.queue_free()
	await _frames(2)
	if _failures > 0:
		printerr("tests failed: ", _failures)
		quit(1)
		return
	print("all tests passed")
	quit(0)


func _frames(n: int) -> void:
	for i in n:
		await physics_frame


func _seconds(t: float) -> void:
	await _frames(int(t * 60.0))


func _check(ok: bool, message: String) -> void:
	if ok:
		print("  ok   ", message)
	else:
		_failures += 1
		printerr("  FAIL ", message)
