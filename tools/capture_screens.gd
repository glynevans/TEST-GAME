extends SceneTree
## Renders screenshots of the prototype from several camera angles.
## Needs a real window (not --headless):
##   godot --path . --script res://tools/capture_screens.gd -- <out_dir>

var out_dir := "res://logs/screens"


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		out_dir = args[0]
	call_deferred("_run")


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(out_dir)
	var world: Node3D = load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await _frames(90)
	var rig: IsoCameraRig = world.camera_rig
	var player: Node3D = world.player

	var shots := [
		["01_view_045", 45.0, -42.0, 34.0],
		["02_view_135", 135.0, -42.0, 34.0],
		["03_view_225", 225.0, -42.0, 34.0],
		["04_view_315", 315.0, -42.0, 34.0],
		["05_low_tilt", 80.0, -26.0, 30.0],
		["06_overview", 45.0, -65.0, 95.0],
	]
	for shot in shots:
		rig.target_zoom = shot[3]
		rig.camera.size = shot[3]
		rig.snap_to(deg_to_rad(shot[1]), deg_to_rad(shot[2]))
		await _frames(20)
		_save(shot[0])

	# Hack the first crossing light and show the beam + red light.
	var light: Node3D = world.lights[0]
	player.global_position = light.global_position + Vector3.UP.cross(light.stop_dir).normalized() * 3.0
	player.reset_physics_interpolation()
	rig.target_zoom = 24.0
	rig.camera.size = 24.0
	rig.snap_to(deg_to_rad(20.0), deg_to_rad(-40.0))
	await _frames(10)
	var hc: HackController = player.hack
	var tries := 0
	while hc.current != light.hackable and tries < 10:
		hc._cycle_offset += 1
		await _frames(1)
		tries += 1
	await _frames(2)
	_save("07_hack_target")
	hc.try_hack()
	await _frames(6)
	_save("08_hack_beam")
	await _frames(240)
	_save("09_traffic_waiting")
	quit(0)


func _save(name: String) -> void:
	var img := root.get_texture().get_image()
	var path := "%s/%s.png" % [out_dir, name]
	img.save_png(path)
	print("saved ", path)


func _frames(n: int) -> void:
	for i in n:
		await process_frame
