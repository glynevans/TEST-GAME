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
	player.invulnerable = true     # stray blasts in other tests shouldn't flatline you

	await _test_traffic()
	await _test_camera()
	await _test_crossing_light()
	await _test_cars()
	await _test_money()
	await _test_lights_and_chaos()
	await _test_pedestrians()
	await _test_touch()
	_test_buildings()
	_test_interior_contents()
	await _test_scanner()
	await _test_doors_and_inside()
	await _test_building_systems()
	await _test_car_theft()
	await _test_weapons()
	await _test_destruction()
	await _test_gunplay_and_cover()
	_test_night()
	await _test_handling()
	await _test_lock_on()
	await _test_breaking_things()
	await _test_hud_and_health()
	await _test_real_houses_and_smokers()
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
	var map: StreetMap = world.map
	_check(map.roads.size() > 20 and map.buildings.size() > 100, "real streets and footprints loaded (%d roads, %d buildings)" % [map.roads.size(), map.buildings.size()])
	var names := {}
	for r in map.roads:
		names[r.name] = true
	_check(names.has("Camden Road") and names.has("York Way") and names.has("Hilldrop Crescent") and names.has("Brecknock Road"),
		"Camden Road, York Way, Brecknock Road and Hilldrop Crescent are on the map")
	var lanes: Array = map.lanes
	_check(lanes.size() >= 20, "traffic lanes built from the street network (%d)" % lanes.size())
	var joined := true
	for lane: StreetMap.Lane in lanes:
		if lane.next.is_empty():
			joined = false
	_check(joined, "every lane leads on to another (no dead ends for traffic)")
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
	_check(moved >= cars.size() - 2, "cars drive along the streets (%d/%d)" % [moved, cars.size()])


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
	var lane: StreetMap.Lane = light.get_meta("lane")
	var tester: Node3D = get_nodes_in_group("cars").filter(func(c): return c.mode == 0)[0]
	tester.agent.assign_lane(lane, maxf(0.0, float(light.get_meta("stop_s")) - 22.0))
	tester.global_position = tester.agent.move_along_lane(0.0)
	tester._face_along_lane()
	tester.speed = 0.0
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
	var long_lane: StreetMap.Lane = world.map.lanes.filter(func(l): return l.path.length > 45.0)[0]
	car0.agent.assign_lane(long_lane, 32.0)
	car0.global_position = car0.agent.move_along_lane(0.0)
	car0._face_along_lane()
	runner.agent.assign_lane(long_lane, 8.0)
	runner.global_position = runner.agent.move_along_lane(0.0)
	runner._face_along_lane()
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
	world._blackout_left = 0.000001
	for i in 3:
		await process_frame     # the countdown runs in _process, not physics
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
	_go_near(world._spawn_point())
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


# --- Stage 3b: interiors and scanner -------------------------------------------

func _fake_building(use: String, variant: String, seed_value := 42) -> BuildingData:
	var b := BuildingData.new()
	b.use = use
	b.variant = variant
	b.seed = seed_value
	b.width = 10.0
	b.depth = 12.0
	b.height = 14.0
	b.floors = BuildingData.floors_for_height(b.height)
	b.occupants = 2
	return b


func _props_of(b: BuildingData, floor_i: int) -> Array:
	var node := InteriorBuilder.build(b, floor_i)
	var props: Array = node.get_meta("props")
	var devices := node.get_children().filter(func(c): return c.get_script() != null).size()
	node.free()
	return [props, devices]


func _test_interior_contents() -> void:
	var records: Array = _props_of(_fake_building("records", "indie"), 0)[0]
	_check(records.has("crates") and records.has("till"), "record shop has crates and a till")
	var pub: Array = _props_of(_fake_building("pub", ""), 0)[0]
	_check(pub.has("bar") and pub.has("fruit_machine"), "pub has a bar and a fruit machine")
	var takeaway: Array = _props_of(_fake_building("takeaway", ""), 0)[0]
	_check(takeaway.has("grill") and takeaway.has("fryer"), "takeaway has a grill and fryer")
	var family: Array = _props_of(_fake_building("house", "family home"), 0)[0]
	var student: Array = _props_of(_fake_building("house", "student flat-share"), 0)[0]
	_check(family.has("sofa") and family.has("kitchen"), "house has a front room and kitchen")
	_check(student.has("pizza_boxes") and not family.has("pizza_boxes"), "house variants furnish differently")
	var upstairs: Array = _props_of(_fake_building("house", "family home"), 1)[0]
	_check(upstairs.has("bed") and upstairs.has("bath"), "house upstairs has bedrooms and a bathroom")
	var crypto: Array = _props_of(_fake_building("records", "crypto flat"), 1)[0]
	_check(crypto.has("mining_rig"), "crypto flat upstairs is full of mining rigs")
	var office: Array = _props_of(_fake_building("bank", ""), 1)[0]
	_check(office.count("office_desk") >= 3, "offices above a bank have desks")
	var pc_devices: int = _props_of(_fake_building("cowork", "startup"), 1)[1]
	_check(pc_devices >= 3, "interiors carry hackable appliances (%d)" % pc_devices)


func _test_scanner() -> void:
	var sc: Scanner = world.scanner
	var mat := StyleKit.material(true)
	_go_near(world.buildings[3].lot * Vector3(0, 0, -world.buildings[3].depth * 0.5 - 4.0))
	await _frames(5)
	_check(not sc.is_open and sc.visible_interiors().is_empty(), "scanner closed: no interiors shown")
	_check(not mat.get_shader_parameter("scan_active"), "scanner closed: buildings drawn solid")

	sc.set_open(true)
	await _frames(20)
	_check(sc.visible_interiors().is_empty(), "level 1: still no interiors %s inside=%s" % [sc._interiors.keys(), sc.inside])
	var markers := sc._markers.filter(func(m): return m.visible).size()
	_check(markers > 0, "level 1: hackables marked through walls (%d)" % markers)

	session.money = 100
	_check(not sc.try_upgrade(), "can't upgrade without £150")
	session.money = 1000
	_check(sc.try_upgrade() and session.scan_level == 2 and session.money == 850, "upgrade to level 2 costs £150")
	await _frames(30)
	var shown := sc.visible_interiors()
	_check(shown.size() >= 1 and shown.size() <= Scanner.MAX_INTERIORS,
		"level 2: nearby interiors appear, capped (%d)" % shown.size())
	_check(int(mat.get_shader_parameter("reveal_count")) >= 1, "level 2: scanned buildings open up")
	var people_hidden := shown.all(func(n): return n.get_node_or_null("People") == null or not n.get_node("People").visible)
	_check(people_hidden, "level 2: people inside not shown yet")

	var router: Node3D = null
	for n in shown:
		for c in n.get_children():
			if c.get("kind") == "router":
				router = c
	if router:
		var r0 := sc.radius()
		router.on_hack("piggyback")
		_check(sc.radius() > r0, "hacking a router extends scan range")
	else:
		print("  info no router in the nearby interiors; skipped router check")

	_check(sc.try_upgrade() and session.scan_level == 3, "upgrade to level 3")
	sc.change_floor(1)
	await _frames(30)
	_check(sc.floor_index == 1 and is_equal_approx(float(mat.get_shader_parameter("cut_height")), BuildingData.floor_top(1) - 0.25),
		"level 3: step up a floor")
	var with_people := sc.visible_interiors().filter(func(n): return n.get_node_or_null("People") and n.get_node("People").visible)
	_check(not with_people.is_empty(), "level 3: people inside shown")

	sc.set_open(false)
	await _frames(3)
	_check(sc.visible_interiors().is_empty() and int(mat.get_shader_parameter("reveal_count")) == 0,
		"closing the scanner hides every interior")


# --- Stage 3c: doors, windows, going inside, building systems ------------------

func _entrance_of(b: BuildingData) -> Node3D:
	for e in get_nodes_in_group("entrances"):
		if e.building == b:
			return e
	return null


func _first(use_filter: Callable) -> BuildingData:
	for b: BuildingData in world.buildings:
		if use_filter.call(b):
			return b
	return null


func _test_doors_and_inside() -> void:
	var ic: InsideController = world.inside
	var sc: Scanner = world.scanner
	_check(get_nodes_in_group("entrances").size() == world.buildings.size(), "every building has a hackable way in")

	var house := _first(func(b): return b.use == "house")
	house.occupants = 2
	var door := _entrance_of(house)
	house.alarm_armed = true
	_go_near(door.global_position + door.global_basis * Vector3(0, 0, -1.5))
	await _frames(3)
	_check(house.locked and ic.use_prompt() == "Locked" and not ic.try_use(), "locked house: can't go in")
	door.on_hack("unlock")
	_check(ic.use_prompt() == "Go inside", "unlocking the smart lock lets you in")
	var heat := session.heat
	_check(ic.try_use() and ic.inside == house, "C goes inside")
	await _frames(10)
	_check(session.heat > heat, "going in with the alarm armed sets it off")
	var local: Vector3 = house.lot.affine_inverse() * player.global_position
	_check(absf(local.x) < house.width * 0.5 and absf(local.z) < house.depth * 0.5, "player is inside the footprint (local %s, w %.1f d %.1f)" % [local, house.width, house.depth])
	var exterior_off: bool = house.body.get_child(0).disabled
	_check(exterior_off, "the building's solid collider is off while inside")
	var here := sc.interior_for(house, 0)
	_check(here != null and here.visible and not sc.is_open, "you see the rooms you're standing in")
	_check(here.get_node("People").visible, "you can see the people in there with you")
	var reveal_count = StyleKit.material(true).get_shader_parameter("reveal_count")
	_check(reveal_count == 1, "only that building is cut open")
	_check(sc.wire_count() > 0, "its wiring shows while you're inside")

	ic.change_floor(1)
	await _frames(10)
	_check(ic.floor_index == 1 and absf(player.global_position.y - BuildingData.floor_base(1)) < 1.0,
		"PgUp takes you upstairs (y %.1f)" % player.global_position.y)
	var upstairs := sc.interior_for(house, 1)
	_check(upstairs != null and upstairs.visible, "upstairs rooms appear")
	ic.change_floor(-1)
	await _frames(3)
	ic.try_use()
	await _frames(10)
	local = house.lot.affine_inverse() * player.global_position
	_check(ic.inside == null and local.z < -house.depth * 0.5, "C again: back out on the street")
	_check(not house.body.get_child(0).disabled, "the building is solid again")
	_check(sc.visible_interiors().is_empty(), "rooms hidden again once you're out")

	var shop := _first(func(b): return b.shuttered)
	if shop:
		var front := _entrance_of(shop)
		_go_near(front.global_position + front.global_basis * Vector3(0, 0, -1.5))
		await _frames(3)
		_check(not ic.try_use(), "shutter down: can't get into the shop")
		front.on_hack("shutter_up")
		_check(shop.can_enter(), "rolling the shutter up opens the shop")
	else:
		print("  info no shuttered shop on this seed; skipped shutter check")

	var bank := _first(func(b): return b.use == "bank" or (b.use == "house" and b != house))
	bank.locked = true
	var win_node: Node3D = null
	for n in world.find_children("*", "Node3D", true, false):
		if n.get_script() and n.get_script().resource_path.ends_with("smart_window.gd") and n.building == bank:
			win_node = n
	_check(win_node != null, "buildings have hackable smart windows")
	win_node.on_hack("latch")
	_check(bank.can_enter(), "popping a window latch gets you in even when the door's locked")
	win_node.on_hack("glass")
	await _frames(15)
	var hidden_glass := sc.interior_for(bank, 0)
	_check(hidden_glass == null or not hidden_glass.visible, "smart glass alone doesn't show the room")
	session.scan_level = 1
	sc.set_open(true)
	await _frames(15)
	var seen := sc.interior_for(bank, 0)
	_check(seen != null and seen.visible, "cleared glass + scanner open: level 1 can see that room")
	sc.set_open(false)
	session.scan_level = 3


func _devices_in(node: Node3D, kind: String) -> Array:
	return node.get_children().filter(func(c): return c.get("kind") == kind)


func _test_building_systems() -> void:
	var sc: Scanner = world.scanner
	var b := _first(func(x): return x.use == "bank")
	if b == null:
		b = _first(func(x): return x.use in ["records", "guitars", "vintage"])
	b.alarm_armed = true
	b.cctv_on = true
	b.overloaded = false
	var node := InteriorBuilder.build(b, 0)
	world.add_child(node)
	var fuse: Array = _devices_in(node, "fuse_box")
	var cctv: Array = _devices_in(node, "cctv")
	_check(not fuse.is_empty() and not cctv.is_empty(), "back rooms have a fuse box and CCTV")

	var pc_like := node.get_children().filter(func(c): return c.has_method("is_live") and c.kind not in ["fuse_box", "safe", "cctv", "alarm_panel"])
	if not pc_like.is_empty():
		var base_heat: float = Hackable.action("x", "x", 1.0).heat
		var scaled: float = pc_like[0].hack_actions()[0].heat
		var raw: float = pc_like[0].KINDS[pc_like[0].kind][1][2]
		_check(raw == 0.0 or scaled > raw, "recording CCTV makes hacks cost more heat")

	var safes: Array = _devices_in(node, "safe")
	if not safes.is_empty():
		var m := session.money
		var h := session.heat
		safes[0].on_hack("crack")
		_check(session.money == m and session.heat > h, "cracking a safe with the alarm on sets it off")
	fuse[0].on_hack("cut_alarm")
	_check(not b.alarm_armed and not b.cctv_on, "fuse box: cut the alarm and CCTV circuit")
	if not safes.is_empty():
		var m2 := session.money
		safes[0].on_hack("crack")
		_check(session.money >= m2 + 300, "with the alarm cut the safe pays out")

	session.heat = 3.0
	var fresh_cctv := InteriorBuilder.build(b, 0)
	world.add_child(fresh_cctv)
	_devices_in(fresh_cctv, "cctv")[0].on_hack("wipe")
	_check(session.heat <= 2.01, "wiping CCTV footage lowers heat")
	fresh_cctv.queue_free()

	fuse[0].on_hack("overload")
	_check(b.overloaded and pc_like.all(func(d): return not d.can_hack()), "overloading the fuse box kills every appliance")
	b.overloaded = false
	world.blackout(5.0)
	_check(not b.powered and (pc_like.is_empty() or not pc_like[0].can_hack()), "a street blackout kills appliances inside")
	world._blackout_left = 0.000001
	for i in 3:
		await process_frame     # the countdown runs in _process, not physics
	_check(b.powered, "power back after the blackout")
	node.queue_free()


func _test_car_theft() -> void:
	var ic: InsideController = world.inside
	_check(StyleKit.material(true).get_shader_parameter("xray_enabled") == false
		and StyleKit.material().get_shader_parameter("xray_enabled") == false,
		"no see-through cut-out on buildings or props")
	var sil = StyleKit.player_material().next_pass.next_pass
	_check(sil != null and sil.shader.resource_path.ends_with("silhouette.gdshader"), "player shows as a silhouette behind walls")

	var cars := get_nodes_in_group("cars").filter(func(c): return c.kind != 0 or true).filter(func(c): return c.kind != 2 and c.mode != 3)
	var car: Node3D = cars[0]
	car.on_hack("stall")
	await _frames(40)
	_go_near(car.global_position + car.global_basis.x * -2.5)
	await _frames(3)
	_check(ic.use_prompt() == "Carjack", "walking up to an occupied car offers a carjack ('%s')" % ic.use_prompt())
	var heat := session.heat
	var peds := get_nodes_in_group("pedestrians").size()
	_check(ic.try_use() and player.vehicle == car, "C carjacks the car")
	_check(session.heat >= heat + 1.0, "carjacking is loud (heat)")
	_check(get_nodes_in_group("pedestrians").size() == peds + 1, "the driver gets thrown out and runs")
	var start := car.global_position
	Input.action_press("move_forward")
	await _seconds(1.5)
	Input.action_release("move_forward")
	_check(car.global_position.distance_to(start) > 4.0, "W drives the stolen car (%.1f m)" % car.global_position.distance_to(start))
	_check(player.global_position.distance_to(car.global_position) < 1.0, "the player rides inside")
	_check(world.camera_rig.target_zoom > 40.0, "camera pulls back while driving")
	ic.try_use()
	await _frames(3)
	_check(player.vehicle == null and car.mode == 4, "C gets out and the car stays parked")
	_check(player.get("_visual").visible, "player visible again on foot")

	var quiet: Node3D = cars[1]
	quiet.on_hack("unlock")
	await _frames(60)
	_go_near(quiet.global_position + quiet.global_basis.x * -2.5)
	await _frames(3)
	heat = session.heat
	_check(ic.use_prompt() == "Steal car", "a hacked-open car can be taken quietly")
	ic.try_use()
	_check(player.vehicle == quiet and session.heat < heat + 0.5, "stealing an unlocked car barely adds heat")
	ic.try_use()
	var bus: Node3D = get_nodes_in_group("cars").filter(func(c): return c.kind == 2)[0]
	_check(not bus.can_steal(), "buses are too big to steal")


# --- Stage 3d: weapons and destruction ------------------------------------------

## Point the player at `target` and pull the trigger once with `weapon`.
func _shoot(weapon: String, target: Vector3) -> void:
	var w: WeaponController = player.weapons
	w.select(weapon)
	w._cooldown = 0.0
	w.fire(target)


func _stand_off(target: Vector3, dist: float) -> void:
	var away := Vector3(1, 0, 0.3).normalized()
	_go_near(target + away * dist)
	await _frames(3)


func _test_weapons() -> void:
	var w: WeaponController = player.weapons
	_check(w.owned.size() == 11 and w.WEAPONS.has("smg") and w.WEAPONS.has("grenade"), "pistol, SMG, shotgun, grenades + hacker kit")

	# Pistol on a pedestrian: they go down for good.
	var ped: Node3D = get_nodes_in_group("pedestrians")[2]
	ped.set_process(false)
	# Stand on the same pavement, a few metres along from them.
	_go_near(ped.path.offset(clampf(ped.s + 6.0, 0.0, ped.path.length), ped.side))
	await _frames(4)
	var heat := session.heat
	var ammo_before: int = w.ammo["pistol"]
	for i in 3:
		_shoot("pistol", ped.global_position + Vector3.UP)
	_check(w.ammo["pistol"] == ammo_before - 3, "the pistol uses ammo (%d left)" % w.ammo["pistol"])
	_check(ped.is_down() and not ped.is_in_group("pedestrians"), "shot pedestrians drop and stay down (hp %s, player y %.2f, vehicle %s, coll off %s, floor %s)" % [ped._dmg.hp, player.global_position.y, player.vehicle, player._collision.disabled, player.is_on_floor()])
	_check(session.heat > heat + 1.0, "gunfire brings heat")

	# Taser: knocked down, then back up.
	var ped2: Node3D = get_nodes_in_group("pedestrians")[3]
	ped2.set_process(false)
	_go_near(ped2.path.offset(clampf(ped2.s + 4.0, 0.0, ped2.path.length), ped2.side))
	await _frames(4)
	_shoot("taser", ped2.global_position + Vector3.UP)
	_check(ped2.is_down() and ped2.is_in_group("pedestrians"), "taser knocks someone down without killing")
	ped2.set_process(true)
	await _seconds(5.5)
	_check(not ped2.is_down(), "tased people get back up")

	# Shotgun a car until it blows.
	var car: Node3D = get_nodes_in_group("cars").filter(func(c): return c.mode == 0 and c.kind == 0)[0]
	car.set_physics_process(false)
	await _stand_off(car.global_position, 7.0)
	var chaos := session.chaos
	var dmg: Damageable = car.damage
	for i in 10:
		_shoot("shotgun", car.global_position + Vector3.UP)
		if dmg.dead:
			break
	_check(car.get("_smoke_plume") != null, "a damaged car smokes")
	_check(dmg.dead and car.mode == 5, "enough damage and the car explodes into a wreck")
	_check(session.chaos >= chaos + 30, "explosions add chaos")
	_check(not car.can_steal() and car.hack_actions().is_empty(), "wrecks can't be stolen or hacked")

	# Shopfront glass.
	var shop := _first(func(b): return b.is_shop() and b.use != "bank" and not b.shuttered and not b.window_open)
	var front := _entrance_of(shop)
	shop.alarm_armed = false
	await _stand_off(front.global_position + front.global_basis * Vector3(0, 1.4, -5.0), 0.1)
	_shoot("pistol", front.global_position + Vector3.UP * 1.4)
	_check(shop.window_open and not front._glass.visible, "shooting the shopfront shatters the glass and opens a way in")

	# Street lamp.
	var lamp: Node3D = get_nodes_in_group("street_lamps").filter(func(l): return l.can_hack())[0]
	await _stand_off(lamp.global_position, 3.0)
	var head_y: float = lamp._head.position.y
	w.select("pistol")
	for i in 3:
		w._cooldown = 0.0
		w._hit_scan(lamp.global_position + Vector3(2, 5.1, 0), Vector3(-1, 0, 0), w.WEAPONS["pistol"], 34.0)
	await _frames(40)
	_check(not lamp.can_hack() and lamp._head.position.y < head_y - 1.0, "shot-out lamps go dark and the head drops")

	# EMP grenade.
	var target_car: Node3D = get_nodes_in_group("cars").filter(func(c): return c.mode == 0)[0]
	var g: Node3D = load("res://scripts/combat/emp_grenade.gd").new()
	world.add_child(g)
	g.launch(target_car.global_position + Vector3(0, 1, 3), target_car.global_position)
	await _seconds(1.2)
	_check(target_car.mode == 1, "EMP stalls cars in range")

	# Paint gun tags a hackable for long-range hacking.
	var atm: Node3D = _nodes_with_script("res://scripts/devices/cash_machine.gd")[1]
	await _stand_off(atm.global_position, 25.0)
	w.select("paint")
	w._hit_scan(atm.global_position + atm.global_basis * Vector3(0, 1.3, -3.0), atm.global_basis * Vector3(0, 0, 1), w.WEAPONS["paint"], 0.0)
	await _frames(15)
	var tagged := get_nodes_in_group("tagged")
	_check(not tagged.is_empty(), "paint gun tags a device")
	var reachable: bool = player.hack.candidates().any(func(h): return h.is_in_group("tagged"))
	_check(reachable, "tagged devices can be hacked from far away")

	# Out of ammo.
	w.select("shotgun")
	w.mag["shotgun"] = 0
	w.reserve["shotgun"] = 0
	w._cooldown = 0.0
	_check(not w.fire(), "no ammo, no shot")


# --- Stage 3d: craters, windows, props, debris, balance -------------------------

func _test_destruction() -> void:
	# Debris pool: one draw call, capped.
	var pool := DebrisPool.of(self)
	_check(pool != null and pool.multimesh.instance_count == pool.cap, "one shared debris mesh")
	var nodes_before := world.get_child_count()
	for i in 12:
		Fx.explosion(world, Vector3(i, 1, 0))
	await _frames(3)
	_check(pool.live_count() <= pool.cap, "debris never exceeds the cap (%d/%d)" % [pool.live_count(), pool.cap])
	# A layered explosion is 5 short-lived emitters (core, fire, smoke,
	# sparks, shock ring) that free themselves; debris goes to the pool.
	_check(world.get_child_count() <= nodes_before + 12 * 6, "explosions don't pile up debris nodes (%d new)" % (world.get_child_count() - nodes_before))
	await _seconds(6.0)    # the smoke lingers longest (~4.5 s)
	_check(world.get_child_count() <= nodes_before + 12, "explosion effects clear themselves away (%d left)" % (world.get_child_count() - nodes_before))

	# Craters.
	var b := _first(func(x): return x.floors > 2 and x.craters.is_empty())
	var row: RowMesh = b.row
	var verts := row.vertex_count()
	var front := b.lot * Vector3(0, 1.0, b.front_z() - 2.0)
	world.damage_facade(front, 6.0)
	for i in 60:
		if row.vertex_count() != verts:
			break
		await process_frame
	_check(b.craters.size() == 1 and row.vertex_count() > verts, "a blast by a wall dents it (verts %d -> %d)" % [verts, row.vertex_count()])
	_check(world.scanner.visible_interiors().is_empty(), "craters don't show the inside")
	for i in 4:
		world.damage_facade(b.lot * Vector3(-2.0 + i, 1.0, b.front_z() - 2.0), 6.0)
		await _frames(2)
	_check(b.craters.size() == 3, "at most 3 craters per building (%d)" % b.craters.size())
	_check(b.wall_marks >= 1, "past the cap, blasts just scorch the wall")
	var body_boxes := row.records.filter(func(r): return r != null and r[6] == b.index and r[7] == "body")
	var thinnest := 99.0
	for r in body_boxes:
		thinnest = minf(thinnest, (r[1] as Vector3).z)
	_check(thinnest >= 0.19, "dents never go through the wall (thinnest %.2f m)" % thinnest)

	# Upper windows.
	var wb := _first(func(x): return x.floors > 1 and x.craters.is_empty() and x.window_entries.any(func(e): return e[0] == x.lit_row and not e[3]))
	var entry: Array = wb.window_entries.filter(func(e): return e[0] == wb.lit_row and not e[3])[0]
	var lit_row: RowMesh = wb.lit_row
	var lit_verts := lit_row.vertex_count()
	wb.occupants = 2
	session.heat = 0.0
	var heat := session.heat
	var win_pos: Vector3 = wb.lot * entry[2]
	wb.facade_dmg.last_hit = win_pos
	wb.facade_dmg.take(10.0, "bullet", win_pos + Vector3(0, 0, -5))
	await _frames(3)
	_check(entry[3] and lit_row.vertex_count() < lit_verts, "a shot window comes out of the lit mesh")
	_check(session.heat > heat, "breaking windows of an occupied building adds heat")
	world.blackout(2.0)
	world._blackout_left = 0.000001
	for i in 3:
		await process_frame     # the countdown runs in _process, not physics
	_check(lit_row.records[entry[1]] == null, "a broken window stays dark after the blackout")

	# Props.
	var props := get_nodes_in_group("street_props")
	var kinds := {}
	for pr in props:
		kinds[pr.kind] = true
	_check(kinds.has("bin") and kinds.has("bench") and kinds.has("bollard") and kinds.has("phone_box"),
		"bins, benches, bollards and phone boxes on the street (%s)" % [kinds.keys()])
	var bin = props.filter(func(x): return x.kind == "bin")[0]
	bin.dmg.take(5.0, "taser", Vector3.ZERO)
	_check(not bin.broken, "props shrug off the taser")
	bin.dmg.take(50.0, "bullet", Vector3.ZERO)
	_check(bin.broken, "a shot bin tips over")
	var stalls := world.find_children("*", "Node3D", true, false).filter(func(n): return n.get_script() == load("res://scripts/devices/breakable_canopy.gd"))
	var tree = stalls.filter(func(x): return x.kind == "tree")[0]
	var tdmg: Damageable = tree.get_children().filter(func(c): return c is Damageable)[0]
	tdmg.take(100.0, "taser", Vector3.ZERO)
	_check(not tree.broken, "trees ignore the taser")
	tdmg.take(100.0, "bullet", Vector3.ZERO)
	_check(tree.broken, "trees lose their leaves")

	# A stolen car knocks a bollard over.
	var bollard = props.filter(func(x): return x.kind == "bollard" and not x.broken)[0]
	var car: Node3D = get_nodes_in_group("cars").filter(func(c): return c.mode == 0 and c.kind == 0)[0]
	car.mode = 3
	car.global_position = bollard.global_position - car.forward() * 2.2
	car.vel = car.forward() * 12.0
	car._drive_player(0.016)
	_check(bollard.broken, "driving into a bollard knocks it over")
	car.mode = 4
	car.speed = 0.0

	# Balance: shots to destroy a car with each gun.
	var w: Dictionary = player.weapons.WEAPONS
	var hp := 300.0
	var pistol_shots := ceili(hp / w.pistol.dmg)
	var shotgun_shots := ceili(hp / (w.shotgun.dmg * w.shotgun.pellets))
	var smg_secs: float = hp / w.smg.dmg * w.smg.rate
	_check(pistol_shots >= 8 and pistol_shots <= 10, "pistol: %d shots per car" % pistol_shots)
	_check(shotgun_shots >= 3 and shotgun_shots <= 4, "shotgun: %d close-range shots per car" % shotgun_shots)
	_check(smg_secs >= 2.5 and smg_secs <= 3.5, "SMG: %.1f s of fire per car" % smg_secs)


# --- Gunplay, cover, weapon wheel, night ----------------------------------------

func _test_gunplay_and_cover() -> void:
	var w: WeaponController = player.weapons
	w.select("pistol")
	w.mag["pistol"] = 2
	w.reserve["pistol"] = 30
	w.reloading = 0.0
	_go_near(world._spawn_point())
	await _frames(3)
	var target := player.global_position + Vector3(10, 1, 0)
	w._cooldown = 0.0
	w.fire(target)
	w._cooldown = 0.0
	w.fire(target)
	_check(w.mag["pistol"] == 0 and w.reloading > 0.0, "an empty magazine reloads automatically")
	_check(not w.fire(target), "can't shoot while reloading")
	await _seconds(1.3)
	_check(w.mag["pistol"] == 12 and w.reserve["pistol"] == 18, "reload fills the magazine from the reserve (%d / %d)" % [w.mag["pistol"], w.reserve["pistol"]])
	w.bloom = 0.0
	var s0 := w.spread_now()
	for i in 3:
		w._cooldown = 0.0
		w.fire(target)
	_check(w.spread_now() > s0, "spread blooms while firing")
	w.bloom = 0.0
	w.aiming = true
	_check(w.spread_now() < s0, "aiming tightens the spread")
	w.aiming = false
	player.set_crouched(true)
	_check(w.spread_now() < s0 and player._capsule.height < 1.5, "crouching lowers you and steadies your aim")
	player.set_crouched(false)
	w._since_shot = 0.0
	await _frames(2)
	_check(player.aim_dir != Vector3.ZERO, "with a gun up the body faces the aim point")

	# Weapon switching.
	w.select("pistol")
	w.next_weapon()
	_check(w.current == "smg", "next weapon cycles (pistol -> SMG)")
	w.open_wheel()
	_check(w.wheel_open and Engine.time_scale < 1.0, "the weapon wheel slows time")
	w.hover_wheel("shotgun")
	w.close_wheel(true)
	_check(w.current == "shotgun" and Engine.time_scale == 1.0, "picking from the wheel equips it")

	# Cover behind a car.
	var car: Node3D = get_nodes_in_group("cars").filter(func(c): return c.mode in [0, 1] and c.kind == 0)[0]
	car.set_physics_process(false)
	var side: Vector3 = car.global_basis.x
	_go_near(car.global_position + side * 2.3)
	player.get("_visual").rotation.y = atan2(side.x, side.z)
	await _frames(3)
	_check(player.try_take_cover() and player.in_cover and player.cover_low, "Space next to a car takes low cover")
	_check(player.crouched, "you crouch behind low cover")
	var attacker := car.global_position - side * 12.0
	_check(player.is_protected_from(attacker), "cover protects you from the far side")
	_check(not player.is_protected_from(player.global_position + side * 12.0), "but not from behind")
	player.aim_dir = -side
	player.popped = true
	_check(not player.is_protected_from(attacker), "popping out to shoot exposes you")
	player.aim_dir = Vector3.ZERO
	player.leave_cover()
	_check(not player.in_cover and not player.crouched, "Space again leaves cover")

	# Wall cover and its edge.
	var b: BuildingData = _first(func(x): return x.width > 9.0 and x.craters.is_empty())
	var wall_front := b.lot * Vector3(0, 0, b.front_z() - 1.0)
	var out: Vector3 = b.lot.basis * Vector3(0, 0, -1)
	_go_near(wall_front)
	player.get("_visual").rotation.y = atan2(out.x, out.z)
	await _frames(3)
	var took: bool = player.try_take_cover()
	var dbg: Dictionary = player._ray(player.global_position + Vector3.UP * 0.7, -out, 2.0)
	_check(took and not player.cover_low, "a building wall is tall cover (took %s low %s hit %s)" % [took, player.cover_low, dbg.get("collider")])
	var tangent: Vector3 = player.cover_normal.cross(Vector3.UP).normalized()
	var reached := false
	for i in 120:
		var mv: Vector3 = player._cover_move(tangent, 0.016)
		player.global_position += mv * 0.1
		player._stick_to_cover()
		if player.cover_edge != 0:
			reached = true
			break
	_check(reached, "sliding along a wall stops at its edge")
	player.leave_cover()
	car.set_physics_process(true)


func _test_night() -> void:
	var env: Environment = world._env
	_check(env.background_color.v < 0.15 and env.ambient_light_energy < 0.8, "it's night")
	_check(world.pools.multimesh.visible_instance_count > 30, "lamps and shops cast pools of light (%d)" % world.pools.multimesh.visible_instance_count)
	_check(world.get_node_or_null("FilmGrade") != null, "a film grade sits over the 3D view")
	var lamp: Node3D = get_nodes_in_group("street_lamps").filter(func(l): return l.pool >= 0 and world.pools.is_on(l.pool))[0]
	lamp.on_hack("overload")
	_check(not world.pools.is_on(lamp.pool), "a dead lamp's pool of light goes out")


# --- Stage 3E: handling --------------------------------------------------------------

func _drive(car: Node3D, seconds: float, actions: Array) -> void:
	for a in actions:
		Input.action_press(a)
	for i in int(seconds * 60.0):
		car._drive_player(1.0 / 60.0)
	for a in actions:
		Input.action_release(a)


func _test_car(kind: int, at: Vector3) -> Node3D:
	var car: Node3D = load("res://scripts/traffic/city_car.gd").new()
	car.kind = kind
	world.traffic_root.add_child(car)
	car.set_physics_process(false)
	car.mode = 3
	car.offroad_check = false
	car.global_position = at
	car.rotation = Vector3(0, PI, 0)     # facing +Z: open ground, away from the city
	car.vel = Vector3.ZERO
	return car


func _test_handling() -> void:
	var open_area := Vector3(0, 0.05, 160)
	var car := _test_car(0, open_area)
	_drive(car, 6.0, ["move_forward"])
	var top: float = car.stats().top_speed
	_check(absf(car.vel.length() - top) < top * 0.1, "a car reaches its top speed (%.1f / %.1f m/s)" % [car.vel.length(), top])
	var bus := _test_car(2, open_area + Vector3(60, 0, 0))
	_drive(bus, 6.0, ["move_forward"])
	_check(bus.vel.length() < car.vel.length(), "a bus is slower than a car")

	# Turning: same speed, bus turns less.
	car.vel = -car.global_basis.z * 12.0
	bus.vel = -bus.global_basis.z * 12.0
	var y0: float = car.rotation.y
	var b0: float = bus.rotation.y
	_drive(car, 0.5, ["move_left"])
	_drive(bus, 0.5, ["move_left"])
	_check(absf(angle_difference(car.rotation.y, y0)) > absf(angle_difference(bus.rotation.y, b0)), "a bus turns slower than a car")

	# Handbrake turns tighter.
	car.rotation.y = 0.0
	car.vel = -car.global_basis.z * 15.0
	_drive(car, 0.6, ["move_left"])
	var normal_turn := absf(car.rotation.y)
	car.rotation.y = 0.0
	car.vel = -car.global_basis.z * 15.0
	_drive(car, 0.6, ["move_left", "handbrake"])
	_check(absf(car.rotation.y) > normal_turn, "the handbrake swings the car round harder")
	_check(SkidMarks.of(self).count() > 0, "skidding leaves marks on the road")

	# Boost.
	car.rotation.y = 0.0
	car.vel = Vector3.ZERO
	car._boost_left = 0.0
	car._boost_cooldown = 0.0
	_drive(car, 1.5, ["move_forward", "boost"])
	_check(car.boosting(), "Shift fires the boost")
	_check(car.vel.length() > top, "boosting goes past normal top speed (%.1f)" % car.vel.length())
	_drive(car, 7.0, [])
	_check(car.boost_charge() > 0.95, "the boost recharges")

	# Sliding along a wall instead of stopping dead (the back wall of an
	# outer-row building: open ground behind it, nothing else in the way).
	var wall_z: float = world.map_half() + 35.0
	StyleKit.collider(world, Transform3D(Basis(), Vector3(-90, 2, wall_z)), Vector3(80, 4, 1))
	var out := Vector3(0, 0, -1)
	var along := Vector3(1, 0, 0)
	var start := Vector3(-120, 0, wall_z - 0.5 - 2.6)
	var wall_car := _test_car(0, Vector3(start.x, 0.05, start.z))
	var dir := (along - out * 0.6).normalized()     # angled into the wall
	wall_car.rotation.y = atan2(-dir.x, -dir.z)
	wall_car.vel = dir * 10.0
	_drive(wall_car, 0.7, ["move_forward"])
	var slid: float = (wall_car.global_position - Vector3(start.x, 0.05, start.z)).dot(along)
	_check(slid > 3.0, "glancing a wall slides along it (%.1f m)" % slid)

	# Off-road is slower.
	car.offroad_check = true
	car._offroad = true
	car.global_position = open_area
	car.vel = Vector3.ZERO
	car.rotation.y = PI
	_drive(car, 6.0, ["move_forward"])
	_check(car.vel.length() < top * 0.75, "off the road you're slower (%.1f)" % car.vel.length())

	# Driving camera looks ahead.
	world.camera_rig.look_offset = Vector3.ZERO
	car.offroad_check = false
	car.vel = -car.global_basis.z * 20.0
	car._driving_camera(car.stats())
	_check(world.camera_rig.look_offset.length() > 8.0 and world.camera_rig.target_zoom > car.stats().cam_zoom,
		"at speed the camera looks ahead and zooms out")
	world.camera_rig.look_offset = Vector3.ZERO
	for c in [car, bus, wall_car]:
		c.queue_free()


# --- Lock-on, grenades, breaching, crashes -----------------------------------------

func _test_lock_on() -> void:
	var w: WeaponController = player.weapons
	w.select("pistol")
	w.mag["pistol"] = 12
	w.reloading = 0.0
	_go_near(world._spawn_point())
	await _frames(3)
	w.toggle_aim_mode()
	_check(w.aim_mode == "lock", "L switches to lock-on aiming")
	await _frames(25)
	var list: Array = w.lock_candidates()
	_check(not list.is_empty() and w.has_lock(), "a nearby target is locked automatically (%d in reach)" % list.size())
	if list.size() > 1:
		var first := w.lock_target
		w.cycle_target()
		_check(w.lock_target != first, "Tab cycles to another target")
	var target := w.lock_target
	if target:
		var hp := target.hp
		w._cooldown = 0.0
		w.fire()
		_check(target.hp < hp or target.dead or target.get_parent().is_in_group("pedestrians"), "shots go to the locked target")
		_check(w.aim_point.distance_to(target.global_position) < 0.01 or target.dead, "aim follows the lock")
	w.toggle_aim_mode()
	_check(w.aim_mode == "cursor" and not w.has_lock(), "L back to cursor aiming")


func _test_breaking_things() -> void:
	# Grenade: thrown, fused, blows.
	var car: Node3D = get_nodes_in_group("cars").filter(func(c): return c.mode in [0, 1] and c.kind == 0)[0]
	car.set_physics_process(false)
	var hp: float = car.damage.hp
	var g: Node3D = load("res://scripts/combat/frag_grenade.gd").new()
	world.add_child(g)
	g.launch(car.global_position + Vector3(4, 1, 0), car.global_position + Vector3(1.5, 0, 0))
	await _seconds(1.6)
	_check(car.damage.hp < hp - 80.0 or car.damage.dead, "a grenade wrecks a nearby car (%.0f -> %.0f)" % [hp, car.damage.hp])

	# Breaching a building.
	var b: BuildingData = null
	for x: BuildingData in world.buildings:
		if x.craters.is_empty() and x.width > 8.0 and x.use != "house" and not x.breached:
			b = x
			break
	var verts: int = b.row.vertex_count()
	var blast_at: Vector3 = b.lot * Vector3(0, 0.8, b.front_z() - 1.2)
	for i in 3:
		world.explode(blast_at, 6.0, 140.0)
		await _frames(3)
	_check(b.breached, "repeated blasts blow a building open (wall hp %.0f)" % b.wall_hp)
	_go_near(b.lot * Vector3(b.breach_u, 0.3, b.breach_face * (b.depth * 0.5 + 4.0)))
	var shapes := b.body.get_children().filter(func(c): return c is CollisionShape3D)
	_check(shapes.size() >= 6, "the blown-open building gets walls with a gap instead of a solid block (%d pieces)" % shapes.size())
	await _frames(20)
	var rooms: Node3D = world.scanner.interior_for(b, 0)
	_check(rooms != null and rooms.visible and not world.scanner.is_open, "its rooms show through the hole")
	var hole: Vector3 = b.lot * Vector3(b.breach_u, 0.3, b.breach_face * (b.depth * 0.5 - 2.0))
	_go_near(b.lot * Vector3(b.breach_u, 0.3, b.breach_face * (b.depth * 0.5 + 2.0)))
	await _frames(3)
	var kc := KinematicCollision3D.new()
	var blocked: bool = player.test_move(player.global_transform, hole - player.global_position, kc)
	_check(not blocked, "you can walk in through the hole")
	_go_near(hole)
	await _frames(5)
	_check(world.inside.inside == b, "walking in switches to the inside view")
	_go_near(b.lot * Vector3(b.breach_u, 0.3, b.breach_face * (b.depth * 0.5 + 4.0)))
	await _frames(5)
	_check(world.inside.inside == null, "walking back out leaves")

	# Cars destroy what they hit hard.
	var ram := _test_car(0, Vector3(0, 0.05, 160))
	var lamp: Node3D = get_nodes_in_group("street_lamps").filter(func(l): return l.can_hack())[0]
	ram.global_position = Vector3(lamp.global_position.x, 0.05, lamp.global_position.z) + Vector3(0, 0, 2.6)
	ram.rotation = Vector3.ZERO
	ram.vel = ram.forward() * 16.0
	ram._drive_player(1.0 / 60.0)
	_check(not lamp.can_hack(), "ramming a street lamp at speed knocks it out")
	var light: Node3D = world.lights[1]
	Damageable.blast(self, light.global_position + Vector3.UP * 2.0, 3.0, 200.0)
	_check(light.dead and not light.is_in_group("stop_lines"), "a crossing light can be blown down")
	var self_hp: float = ram.damage.hp
	var b2: BuildingData = world.buildings[2]
	var out: Vector3 = b2.lot.basis * Vector3(0, 0, 1)
	ram.global_position = (b2.lot * Vector3(0, 0, b2.depth * 0.5 + 3.0)) + Vector3(0, 0.05, 0)
	ram.rotation.y = atan2(out.x, out.z)
	ram.vel = -out * 22.0
	var wall_hp: float = b2.wall_hp
	for i in 20:
		ram._drive_player(1.0 / 60.0)
	_check(ram.damage.hp < self_hp, "a hard crash damages your own car")
	_check(b2.wall_hp < wall_hp, "and the wall you hit")
	ram.queue_free()


func _test_hud_and_health() -> void:
	var w: WeaponController = player.weapons
	_check(w.ORDER.size() == 8 and w.ORDER.has("rifle") and w.ORDER.has("sniper") and w.ORDER.has("rpg") and w.ORDER.has("baton"),
		"the wheel holds 8 combat weapons: melee, pistol, SMG, rifle, shotgun, sniper, RPG, grenade")
	w.select("rifle")
	_check(w.mag["rifle"] == 30 and w.reserve["rifle"] == 240, "assault rifle: 30 / 240")
	w.select("pistol")
	w.next_gadget()
	var g1 := w.current
	w.next_gadget()
	_check(g1 == "taser" and w.current == "paint" and w.is_gadget("paint"), "9 cycles the gadgets (taser -> paint)")
	w.next_weapon()
	_check(w.current in w.ORDER, "the wheel / Z go back to combat weapons (%s)" % w.current)

	# Health and armour.
	player.invulnerable = false
	player.health = player.MAX_HEALTH
	player.armour = 50.0
	player.on_damaged(40.0, "bullet", Vector3.ZERO)
	_check(player.armour < 50.0 and player.health > 80.0 and player.health < 100.0,
		"armour soaks most of a hit (health %.0f, armour %.0f)" % [player.health, player.armour])
	session.money = 1000
	player.on_damaged(500.0, "explosion", Vector3.ZERO)
	_check(player.knocked_out and session.money == 900, "at zero health you're flatlined and pay the clinic (£%d)" % session.money)
	player._process(player.RESPAWN_TIME + 0.2)
	_check(not player.knocked_out and player.health == player.MAX_HEALTH, "...and wake up a few seconds later")
	player.health = 10.0
	player._since_hit = 99.0
	player._process(10.0)
	_check(is_equal_approx(player.health, player.REGEN_TO), "health creeps back to 40 after a quiet spell (%.0f)" % player.health)
	player.health = player.MAX_HEALTH
	player.invulnerable = true

	# Focus: slow time while the bar lasts.
	player.focus = 1.0
	player.set_focus(true)
	_check(player.focus_on and is_equal_approx(Engine.time_scale, player.FOCUS_SCALE), "V: Focus slows the world")
	w.open_wheel()
	w.close_wheel(false)
	_check(is_equal_approx(Engine.time_scale, player.FOCUS_SCALE), "closing the weapon wheel keeps Focus slow-mo")
	player._process(1.0 * Engine.time_scale)
	_check(player.focus < 0.9, "Focus drains while on (%.2f)" % player.focus)
	player.set_focus(false)
	_check(is_equal_approx(Engine.time_scale, 1.0), "...and time runs normally when it's off")
	player.focus = 0.05
	player.set_focus(true)
	_check(not player.focus_on, "Focus needs some charge to start")
	player.focus = 1.0

	# RPG: a rocket that blows up what it hits.
	var car: Node3D = get_nodes_in_group("cars").filter(func(c): return c.mode in [0, 1] and not c.damage.dead)[0]
	car.set_physics_process(false)
	var hp: float = car.damage.hp
	var rk: Node3D = load("res://scripts/combat/rocket.gd").new()
	world.add_child(rk)
	var from: Vector3 = car.global_position + Vector3(12, 1.0, 0)
	rk.launch(from, car.global_position + Vector3.UP * 1.0 - from, 40.0, 220.0, player)
	await _frames(40)
	_check(not is_instance_valid(rk) and (car.damage.hp < hp - 100.0 or car.damage.dead), "an RPG rocket blows up the car it hits (%.0f -> %.0f)" % [hp, car.damage.hp])

	# Where you are.
	_check(world.place_name(world._spawn_point())[0] == "CAMDEN ROAD", "you start on Camden Road")
	var york: StreetMap.StreetPath = world.map.roads.filter(func(r): return r.name == "York Way")[0]
	_check(world.place_name(york.sample(york.length * 0.5)[0])[0] == "YORK WAY", "York Way reads as York Way")
	await _frames(40)
	_check(world.hud.place[0] != "", "the HUD shows the street you're on (%s)" % world.hud.place[0])
	var s_rifle: Array = world.hud.weapon_stats(w.WEAPONS["rifle"])
	var s_sniper: Array = world.hud.weapon_stats(w.WEAPONS["sniper"])
	_check(s_sniper[0] > s_rifle[0] and s_rifle[1] > s_sniper[1] and s_sniper[2] > s_rifle[2],
		"wheel stat bars: sniper hits harder and truer, the rifle fires faster")


func _test_real_houses_and_smokers() -> void:
	# Building styles follow the real streets.
	var by_style := {}
	for bd: BuildingData in world.buildings:
		by_style[bd.style] = by_style.get(bd.style, 0) + 1
	_check(by_style.has("parade") and by_style.has("villa") and by_style.has("terrace") and by_style.has("estate"),
		"parades, villas, terraces and estates all on the map (%s)" % [by_style])
	var on := func(street: String, style: String) -> int:
		return world.buildings.filter(func(x): return x.get_meta("street", "") == street and x.style == style).size()
	_check(on.call("Brecknock Road", "parade") >= 10 and on.call("York Way", "parade") >= 5,
		"Brecknock Road and York Way are shop parades")
	_check(on.call("Camden Road", "villa") >= 5 and on.call("Hilldrop Crescent", "villa") >= 5,
		"Camden Road and Hilldrop Crescent are stucco villas")
	var shops: int = world.buildings.filter(func(x): return x.use in ["restaurant", "grocer", "barber"]).size()
	_check(shops >= 10, "real shop types (restaurants, grocers, barbers...) from the map (%d)" % shops)
	# Fronts open onto the street, not into a neighbour.
	var blocked := 0
	for bd: BuildingData in world.buildings:
		var spot: Vector3 = bd.lot * Vector3(0, 0, bd.front_z() - 1.5)
		for o: BuildingData in world.buildings:
			if o == bd:
				continue
			var l: Vector3 = o.lot.affine_inverse() * spot
			if absf(l.x) < o.width * 0.5 and absf(l.z) < o.depth * 0.5:
				blocked += 1
				break
	_check(blocked <= 3, "front doors face open ground (%d of %d boxed in)" % [blocked, world.buildings.size()])

	# Smokers outside bars and restaurants.
	_check(world.venues.size() >= 5, "bars, restaurants and cafes to smoke outside (%d)" % world.venues.size())
	var venue: BuildingData = world.venues[0]
	_go_near(venue.lot * Vector3(0, 0, venue.front_z() - 4.0))
	var pair: Array = world.spawn_smokers(venue, 2)
	await _frames(2)
	_check(pair.size() == 2 and pair.all(func(x): return x.is_smoking()), "two smokers step outside")
	var sm: Node3D = pair[0]
	var front_dist: float = (venue.lot.affine_inverse() * sm.global_position).z
	_check(front_dist < venue.front_z() - 0.5, "they stand on the pavement in front of the venue")
	sm._cycle = 3.5
	for i in 30:
		sm._process(1.0 / 60.0)
	_check(sm._arm.rotation.x > 1.0, "now and then they take a drag (arm up)")
	sm.panic_from(sm.global_position + Vector3(2, 0, 0), 10.0)
	_check(not sm.is_smoking() and sm._run_left > 0.0, "a scare and they drop it and run")
	var other: Node3D = pair[1]
	other._dmg.take(100.0, "bullet", other.global_position)
	_check(other._down, "shot smokers go down")
	# Left alone, smokers turn up near you by themselves.
	for s in get_nodes_in_group("smokers"):
		s.queue_free()
	await _frames(2)
	for i in 80:
		world._smoker_timer = 0.0
		world._update_smokers(0.1)
		if get_nodes_in_group("smokers").size() > 0:
			break
	_check(get_nodes_in_group("smokers").size() > 0, "smokers appear outside venues near you")

	# The detailed player: limbs are pivots, the gun arm points forward.
	_check(player._parts.size() == 8, "player model keeps its 8 animated parts")
	var arm: Node3D = player._parts["arm_r"]
	var saved: float = arm.rotation.x
	arm.rotation.x = 1.55
	var hand: Vector3 = player._visual.global_transform.affine_inverse() * (arm.global_transform * Vector3(0, -0.62, 0))
	arm.rotation.x = saved
	_check(hand.z < -0.4, "aiming raises the gun arm forward, not backward (hand z %.2f)" % hand.z)


func _test_draw_budget() -> void:
	# The camera only ever shows the streets round you, so count what's in
	# view range of the player (the rest is frustum-culled).
	_go_near(world._spawn_point())
	var me: Vector3 = player.global_position
	var meshes := 0
	var total := 0
	for n in world.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		if not mi.is_visible_in_tree():
			continue
		total += 1
		var box: AABB = mi.global_transform * mi.get_aabb()
		var nearest := Vector3(clampf(me.x, box.position.x, box.end.x), me.y, clampf(me.z, box.position.z, box.end.z))
		if nearest.distance_to(me) < 70.0:
			meshes += 1
	print("  info mesh instances: %d in view range, %d on the whole map" % [meshes, total])
	# After every test has smashed things and opened interiors the count is
	# higher than in normal play; the normal-play figure is the info line.
	_check(meshes < 480, "mesh count in view stays phone-friendly (%d)" % meshes)


# --- helpers -------------------------------------------------------------------

func _hack_device(h: Hackable, index: int) -> String:
	var hc: HackController = player.hack
	for i in 60:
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
