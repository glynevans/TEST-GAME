extends SceneTree
## Renders screenshots of the prototype. Needs a real window (not --headless):
##   godot --path . --script res://tools/capture_screens.gd -- <out_dir>

var out_dir := "res://logs/screens"
var world: Node3D
var rig: IsoCameraRig


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	for f in DirAccess.get_files_at(out_dir):
		DirAccess.remove_absolute(out_dir.path_join(f))
	world = load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await _frames(90)
	rig = world.camera_rig
	var player: Node3D = world.player

	for shot in [["01_view_045", 45.0, -42.0, 34.0], ["02_view_225", 225.0, -42.0, 34.0],
			["03_overview", 45.0, -65.0, 95.0]]:
		await _view(shot[1], shot[2], shot[3])
		_save(shot[0])

	# Cash machine jackpot.
	var atm: Node3D
	for n in world.find_children("*", "Node3D", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("cash_machine.gd"):
			atm = n
			break
	player.global_position = atm.global_position + atm.global_basis * Vector3(2, 0, -4) + Vector3.UP * 0.3
	player.reset_physics_interpolation()
	var face: Vector3 = atm.global_basis * Vector3(0, 0, -1)
	await _view(rad_to_deg(atan2(-face.x, -face.z)) + 180.0 + 30.0, -40.0, 22.0)
	atm.on_hack("jackpot")
	await _frames(12)
	_save("04_jackpot")

	# Touch layout as a phone would show it.
	world.touch.visible = true
	await _frames(4)
	_save("05_touch_controls")
	world.touch.visible = false

	# Runaway car + blackout.
	world.blackout(20.0)
	await _view(45.0, -55.0, 60.0)
	await _frames(40)
	_save("06_blackout")
	world._blackout_left = 0.01
	await _frames(5)

	# Scanner at each level, from the pavement in front of a building.
	var b: BuildingData = world.buildings[3]
	player.global_position = b.lot * Vector3(0, 0.3, -b.depth * 0.5 - 3.5)
	player.reset_physics_interpolation()
	var out_dir_v: Vector3 = b.lot.basis * Vector3(0, 0, -1)
	var face_yaw := rad_to_deg(atan2(-out_dir_v.x, -out_dir_v.z)) + 180.0
	await _view(face_yaw + 25.0, -55.0, 30.0)
	var sc: Scanner = world.scanner
	sc.set_open(true)
	await _frames(12)
	_save("07_scan_level1")
	world.session.money = 1000
	sc.try_upgrade()
	await _frames(40)
	_save("08_scan_level2")
	sc.try_upgrade()
	sc.change_floor(1)
	await _frames(40)
	_save("09_scan_level3_floor1")
	sc.change_floor(-1)
	await _frames(20)
	_save("10_scan_level3_wiring")
	sc.set_open(false)

	# Go inside a house.
	var house: BuildingData = null
	for cand: BuildingData in world.buildings:
		if cand.use == "house" and cand.floors > 1:
			house = cand
			break
	var door: Node3D = null
	for e in get_nodes_in_group("entrances"):
		if e.building == house:
			door = e
	player.global_position = door.global_position + door.global_basis * Vector3(0, 0.3, -1.5)
	player.reset_physics_interpolation()
	door.on_hack("unlock")
	house.alarm_armed = false
	world.inside.try_use()
	var hout: Vector3 = house.lot.basis * Vector3(0, 0, -1)
	await _view(rad_to_deg(atan2(-hout.x, -hout.z)) + 180.0 + 30.0, -58.0, 18.0)
	await _frames(30)
	_save("11_inside_house")
	world.inside.change_floor(1)
	await _frames(30)
	_save("12_inside_upstairs")
	world.inside.change_floor(-1)
	world.inside.try_use()
	await _frames(5)

	# Steal a car and drive it.
	var car: Node3D = null
	for c in get_nodes_in_group("cars"):
		if c.kind != 2:
			car = c
			break
	car.on_hack("unlock")
	await _frames(60)
	player.global_position = car.global_position + car.global_basis.x * -2.5
	player.reset_physics_interpolation()
	await physics_frame
	await physics_frame
	world.inside.try_use()
	print("driving: ", player.vehicle != null)
	await _view(45.0, -48.0, 46.0)
	Input.action_press("move_forward")
	await _frames(70)
	Input.action_release("move_forward")
	_save("13_driving_hud")
	if player.vehicle:
		world.inside.try_use()

	# Weapons: shotgun a car until it blows, then shoot out a shopfront.
	var w: WeaponController = player.weapons
	var target: Node3D = null
	for c in get_nodes_in_group("cars"):
		if c.mode == 0 and c.kind == 0:
			target = c
			break
	target.set_physics_process(false)
	# Stand beside the car on the road, and look from the far side of it.
	var side: Vector3 = target.global_basis.x
	player.global_position = target.global_position + side * 7.0 + Vector3(0, 0.3, 0)
	player.reset_physics_interpolation()
	var look := -side
	await _view(rad_to_deg(atan2(-look.x, -look.z)) + 35.0, -50.0, 24.0)
	w.select("shotgun")
	for i in 6:
		w._cooldown = 0.0
		w.fire(target.global_position + Vector3.UP)
		await _frames(4)
	_save("14_car_smoking")
	for i in 6:
		if target.damage.dead:
			break
		w._cooldown = 0.0
		w.fire(target.global_position + Vector3.UP)
		await _frames(2)
	await _frames(6)
	_save("15_explosion")
	await _frames(90)
	_save("16_wreck")
	quit(0)


func _view(yaw_deg: float, pitch_deg: float, zoom: float) -> void:
	rig.target_zoom = zoom
	rig.camera.size = zoom
	rig.snap_to(deg_to_rad(yaw_deg), deg_to_rad(pitch_deg))
	await _frames(20)


func _save(name: String) -> void:
	var path := "%s/%s.png" % [out_dir, name]
	root.get_texture().get_image().save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
