extends SceneTree
## Saves screenshots of one building of each style, camera in front of it.
## Needs a real renderer (not --headless):
##   godot --path . --script res://tools/capture_views.gd -- <out_dir> [style:street ...]
## Default picks: a parade on Brecknock Road, a villa on Hilldrop Crescent,
## a terrace, an estate, the player close up.

const DEFAULT := ["parade:Brecknock Road", "parade:York Way", "villa:Hilldrop Crescent", "villa:Camden Road",
	"terrace:Belmore Lane", "estate:Hargrave Place", "player:", "player:aim", "player:smokers"]


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var out_dir: String = args[0] if args.size() > 0 else "user://views"
	var picks: Array = Array(args.slice(1)) if args.size() > 1 else DEFAULT
	DirAccess.make_dir_recursive_absolute(out_dir)
	root.size = Vector2i(1280, 720)
	var world: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(world)
	for i in 30:
		await process_frame
	world.hud.visible = false
	if world.touch:
		world.touch.visible = false
	var player: Node3D = world.player
	player.set_process_unhandled_input(false)
	var rig: IsoCameraRig = world.camera_rig
	for pick: String in picks:
		var parts := pick.split(":")
		var style := parts[0]
		var street := parts[1] if parts.size() > 1 else ""
		if style == "fx":
			# Traffic (headlights, tail lights) plus an explosion going off.
			var car: Node3D = world.get_tree().get_nodes_in_group("cars")[0]
			player.global_position = car.global_position + Vector3(4, 0.2, 4)
			rig.target_zoom = 16.0
			rig.snap_to(deg_to_rad(45.0), deg_to_rad(-40.0))
			for i in 20:
				await process_frame
			Fx.explosion(world, car.global_position + Vector3(6, 0.5, -3))
			for i in 8:
				await process_frame
			var shot := root.get_texture().get_image()
			shot.save_png(out_dir.path_join("fx.png"))
			print("saved ", out_dir.path_join("fx.png"))
			continue
		if style == "player":
			# Middle of Camden Road, looking along it, traffic hidden.
			world.traffic_root.visible = false
			var road: StreetMap.StreetPath = world.map.roads.filter(func(r): return r.name == "Camden Road").reduce(
				func(a, r): return r if a == null or r.length > a.length else a, null)
			var smp: Array = road.sample(road.length * 0.5)
			player.global_position = smp[0] + Vector3.UP * 0.2
			var cam_yaw := atan2(-smp[1].x, -smp[1].z)
			rig.snap_to(cam_yaw, deg_to_rad(-24.0))
			player.get_node("Visual").rotation.y = cam_yaw + PI + 0.6
			rig.target_zoom = 5.0
			if street == "aim":
				player.aim_dir = player.get_node("Visual").global_basis * Vector3(0, 0, -1)
				player.set_physics_process(false)
			elif street == "smokers":
				# A restaurant or cafe on a main road, seen from across the street.
				# The venue with the most open space in front of it.
				var venue: BuildingData = null
				var best := 1 << 30
				for v: BuildingData in world.venues:
					var spot: Vector3 = v.lot * Vector3(0, 0, v.front_z() - 6.0)
					var crowd := 0
					for o: BuildingData in world.buildings:
						if o != v and o.lot.origin.distance_to(spot) < 12.0:
							crowd += 1
					if crowd < best:
						best = crowd
						venue = v
				var front: Vector3 = venue.lot.basis * Vector3(0, 0, -1)
				player.global_position = venue.lot.origin + front * (venue.depth * 0.5 + 1.5) + Vector3.UP * 0.2
				player.get_node("Visual").visible = false
				world.spawn_smokers(venue, 2)
				rig.target_zoom = 8.0
				rig.snap_to(atan2(-front.x, -front.z) + PI + 0.45, deg_to_rad(-50.0))

		else:
			var found: BuildingData = null
			var list: Array = world.buildings.filter(func(b): return b.style == style and (street == "" or b.get_meta("street", "") == street))
			if list.is_empty():
				print("no ", pick)
				continue
			found = list[list.size() / 2]
			var front: Vector3 = found.lot.basis * Vector3(0, 0, -1)
			player.global_position = found.lot.origin + front * (found.depth * 0.5 + 2.0) + Vector3.UP * 0.2
			var byaw := atan2(-front.x, -front.z)
			rig.target_zoom = 26.0
			rig.snap_to(byaw + PI + 0.55, deg_to_rad(-30.0))
		for i in 40:
			await process_frame
		var img := root.get_texture().get_image()
		var path := out_dir.path_join(pick.replace(":", "_").replace(" ", "_") + ".png")
		img.save_png(path)
		print("saved ", path)
	quit()
