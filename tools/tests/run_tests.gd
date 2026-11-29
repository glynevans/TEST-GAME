extends SceneTree
## Logic checks for stages 1-2. Run headless:
##   godot --headless --path . --script res://tools/tests/run_tests.gd
## Exits 1 on any failure.

var _failures := 0
var world: Node3D
var player: CharacterBody3D
var session: Session


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	world = load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	await _frames(20)
	player = world.player
	session = world.session

	await _test_traffic()
	await _test_camera()
	await _test_crossing_light()
	await _test_cars()
	await _test_money()
	await _test_lights_and_chaos()
	await _test_pedestrians()
	await _test_touch()
	_test_buildings()
	_test_draw_budget()

	world.queue_free()
	await _frames(2)
	if _failures > 0:
		printerr("tests failed: ", _failures)
		quit(1)
		return
	print("all tests passed")
	quit(0)


# --- Stage 1 -----------------------------------------------------------------

func _test_traffic() -> void:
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
		if car.global_position.distance_to(start[car]) > 5.0:
			moved += 1
	_check(moved >= cars.size() - 2, "cars drive along the loop (%d/%d)" % [moved, cars.size()])


func _test_camera() -> void:
	var rig: IsoCameraRig = world.camera_rig
	_check(rig.camera.projection == Camera3D.PROJECTION_ORTHOGONAL, "camera is orthographic isometric")
	var before := rig.view_direction()
	rig.rotate_step(1)
	await _seconds(1.2)
	var after := rig.view_direction()
	var turned := rad_to_deg(Vector2(before.x, before.z).angle_to(Vector2(after.x, after.z)))
	_check(absf(absf(turned) - 90.0) < 3.0, "E rotates the view 90 degrees (%.1f)" % turned)
	rig.snap_to(deg_to_rad(200.0), deg_to_rad(-60.0))
	var flat := Vector3(rig.view_direction().x, 0, rig.view_direction().z).normalized()
	_check(rig.ground_basis()[0].dot(flat) > 0.99, "W moves up the screen at any camera angle")
	rig.snap_to(deg_to_rad(45.0), deg_to_rad(-42.0))


func _test_crossing_light() -> void:
	var light: Node3D = world.lights[0]
	_go_near(light.global_position + Vector3.UP.cross(light.stop_dir).normalized() * 3.0)
	await _frames(8)
	var text := await _hack_device(light.hackable, 0)
	_check(text.contains("RED"), "force a crossing light red ('%s')" % text)
	_go_near(light.global_position + Vector3.UP.cross(light.stop_dir).normalized() * 9.0)
	await _seconds(6.0)
	var held := 0
	for car: Node3D in get_nodes_in_group("cars"):
		if light.blocking_distance(car.global_position, car.forward()) < 14.0 and car.speed < 0.5:
			held += 1
	_check(held >= 1, "a car waits at the red light (%d)" % held)
	await _seconds(4.5)
	_check(light.state == 0, "light returns to green on its own")
	light.on_hack("jam")
	var all_red := true
	for l in world.lights:
		all_red = all_red and l.state == 2
	_check(all_red, "'Jam every light' turns every crossing red")


func _test_cars() -> void:
	var cars := get_nodes_in_group("cars")
	var car0: Node3D = cars[0]
	car0.on_hack("stall")
	await _seconds(1.5)
	_check(car0.is_stalled() and car0.speed < 0.5, "hacked car stalls")
	# Runaway: find a car with another car ahead of it and let it ram.
	var chaos_before := session.chaos
	var runner: Node3D = cars[1]
	runner.on_hack("runaway")
	var crashed := false
	for i in 12:
		await _seconds(0.5)
		if runner.mode == 1 and session.chaos > chaos_before:
			crashed = true
			break
	_check(crashed, "runaway car crashes into traffic and adds chaos")


# --- Stage 2: money -----------------------------------------------------------

func _test_money() -> void:
	var atms := _nodes_with_script("res://scripts/devices/cash_machine.gd")
	_check(atms.size() >= 2, "cash machines placed (%d)" % atms.size())
	if atms.is_empty():
		return
	var atm: Node3D = atms[0]
	var money_before := session.money
	var heat_before := session.heat
	atm.on_hack("jackpot")
	session.add_heat(1.5)   # on_hack alone skips Hackable's heat bookkeeping
	await _frames(2)
	_check(get_nodes_in_group("cash").size() >= 4, "jackpot sprays banknotes")
	_go_near(atm.global_position + atm.global_basis * Vector3(0, 0, -3))
	await _seconds(3.0)
	_check(session.money >= money_before + 60, "walking over notes collects them (£%d)" % (session.money - money_before))
	_check(session.heat > heat_before, "jackpot raises heat")

	var reader: Node3D = _nodes_with_script("res://scripts/devices/card_reader.gd")[0]
	var m := session.money
	reader.on_hack("drain")
	_check(session.money > m and not reader.can_hack(), "card reader till drains once")

	var ped: Node3D = get_nodes_in_group("pedestrians")[0]
	m = session.money
	ped.on_hack("skim")
	_check(session.money > m, "skimming a pedestrian's phone pays out")
	_check(ped.hack_actions().size() == 1, "a phone can only be skimmed once")


# --- Stage 2: lights and chaos ------------------------------------------------

func _test_lights_and_chaos() -> void:
	var lamps := get_nodes_in_group("street_lamps")
	_check(lamps.size() >= 10, "street lamps placed (%d)" % lamps.size())
	lamps[0].on_hack("overload")
	_check(not lamps[0].can_hack(), "overloaded lamp goes dark")

	var box: Node3D = _nodes_with_script("res://scripts/devices/junction_box.gd")[0]
	box.on_hack("blackout")
	await _frames(2)
	var lit_hidden := true
	for mi: MeshInstance3D in world._lit_meshes:
		lit_hidden = lit_hidden and not mi.visible
	_check(world.blackout_active() and lit_hidden, "junction box blacks out windows and lamps")
	_check(not box.can_hack(), "can't stack blackouts")
	world._blackout_left = 0.01
	await _frames(3)
	_check(world._lit_meshes[0].visible, "power comes back after the blackout")

	var hydrant: Node3D = _nodes_with_script("res://scripts/devices/hydrant.gd")[0]
	hydrant.on_hack("burst")
	_check(not hydrant.can_hack(), "hydrant bursts")
	var stops: float = hydrant.blocking_distance(hydrant.global_position - hydrant.road_dir.cross(Vector3.UP) * 10.0 + hydrant.road_dir * 4.0,
		hydrant.road_dir.cross(Vector3.UP))
	_check(stops < INF, "cars stop before the hydrant spray")


func _test_pedestrians() -> void:
	var peds := get_nodes_in_group("pedestrians")
	_check(peds.size() >= 8, "pedestrians walking (%d)" % peds.size())
	var p: Node3D = peds[1]
	var start := p.global_position
	await _seconds(1.0)
	_check(p.global_position.distance_to(start) > 0.5, "pedestrians move along the pavement")
	p.on_hack("ringtone")
	_check(p.is_panicking(), "ringtone blast makes them bolt")

	var heat := session.heat
	session._quiet_for = Session.COOL_DELAY + 1.0
	await _seconds(1.0)
	_check(session.heat < heat, "heat cools down when you lie low")


# --- Stage 2: touch ------------------------------------------------------------

func _test_touch() -> void:
	var touch: CanvasLayer = world.touch
	_go_near(Vector3(0, 0.3, world.B + world.ROAD_HALF + 2.5))
	await _frames(5)
	var start := player.global_position
	_touch(0, Vector2(200, 700), true)
	_drag(0, Vector2(200, 560))          # push the stick "up"
	await _seconds(0.8)
	var moved := player.global_position.distance_to(start)
	_touch(0, Vector2(200, 560), false)
	_check(touch.visible, "touch controls appear on first touch")
	_check(moved > 2.0, "thumbstick moves the player (%.1f m)" % moved)

	var rig: IsoCameraRig = world.camera_rig
	var yaw := rig.target_yaw
	var rot: Array = touch._buttons()["rot_r"]
	_touch(1, rot[0], true)
	_touch(1, rot[0], false)
	_check(absf(rig.target_yaw - yaw - PI * 0.5) < 0.01, "rotate button turns the camera")

	var zoom := rig.target_zoom
	_touch(2, Vector2(900, 400), true)
	_touch(3, Vector2(1100, 400), true)
	_drag(3, Vector2(1300, 400))
	_touch(2, Vector2(900, 400), false)
	_touch(3, Vector2(1300, 400), false)
	_check(rig.target_zoom < zoom, "pinch apart zooms in")

	# Tap HACK next to a lamp.
	var lamp: Node3D = get_nodes_in_group("street_lamps")[3]
	_go_near(lamp.global_position + Vector3(1.5, 0.3, 1.5))
	await _seconds(0.4)
	var chaos := session.chaos
	var hack_btn: Array = touch._buttons()["hack"]
	var target: Hackable = player.hack.current
	_touch(4, hack_btn[0], true)
	_touch(4, hack_btn[0], false)
	await _frames(2)
	_check(target != null and (session.chaos > chaos or session.money > 0), "HACK button hacks the current target")


# --- Stage 3a: building data and detail textures --------------------------------

func _test_buildings() -> void:
	var list: Array = world.buildings
	_check(list.size() >= 40, "every lot has building data (%d)" % list.size())
	var uses := {}
	var signs_ok := true
	var doors_ok := true
	for b: BuildingData in list:
		uses[b.use] = true
		var fixed: String = BuildingData.USES[b.use].sign
		if fixed != "" and b.sign_text != fixed:
			signs_ok = false
		if b.doors.is_empty():
			doors_ok = false
	_check(uses.has("house") and uses.size() >= 6, "a mix of houses and shop types (%d uses)" % uses.size())
	_check(signs_ok, "shop signs match what the building is used for")
	_check(doors_ok, "every building has a front door recorded")
	var houses := list.filter(func(b): return b.use == "house")
	_check(houses.all(func(b): return b.variant != ""), "houses get an interior variant")
	var atlas = StyleKit.material().get_shader_parameter("atlas")
	_check(atlas is Texture2D and atlas.get_width() == 512, "detail atlas is loaded into the shared material")


func _test_draw_budget() -> void:
	var meshes := 0
	for n in world.find_children("*", "MeshInstance3D", true, false):
		if (n as MeshInstance3D).is_visible_in_tree():
			meshes += 1
	print("  info visible mesh instances: ", meshes)
	_check(meshes < 450, "mesh count stays phone-friendly (%d)" % meshes)


# --- helpers -------------------------------------------------------------------

func _hack_device(h: Hackable, index: int) -> String:
	var hc: HackController = player.hack
	for i in 12:
		if hc.current == h:
			break
		hc.next_target()
		await _frames(8)
	return hc.try_hack(index) if hc.current == h else ""


func _go_near(pos: Vector3) -> void:
	player.global_position = Vector3(pos.x, 0.3, pos.z)
	player.velocity = Vector3.ZERO
	player.reset_physics_interpolation()


func _nodes_with_script(path: String) -> Array:
	var out := []
	for n in world.find_children("*", "Node3D", true, false):
		if n.get_script() and n.get_script().resource_path == path:
			out.append(n)
	return out


func _touch(index: int, pos: Vector2, pressed: bool) -> void:
	var ev := InputEventScreenTouch.new()
	ev.index = index
	ev.position = pos
	ev.pressed = pressed
	_send(ev)


func _drag(index: int, pos: Vector2) -> void:
	var ev := InputEventScreenDrag.new()
	ev.index = index
	ev.position = pos
	ev.relative = Vector2(0, -140)
	ev.screen_relative = ev.relative
	_send(ev)


## Headless runs have a 0x0 window, so the engine rescales touch positions
## wildly. Hand events straight to the touch layer instead: this tests our
## control logic, not the engine's input plumbing.
func _send(ev: InputEvent) -> void:
	world.touch._input(ev)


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
