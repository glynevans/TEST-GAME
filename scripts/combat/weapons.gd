class_name WeaponController
extends Node3D
## The player's weapons. Desktop: aim with the mouse, left-click to fire,
## 1-7 or Z to switch. Touch: FIRE auto-aims at the nearest target in front,
## WPN switches. Shots are instant line checks with a tracer, not physics
## bullets, so they cost almost nothing in a browser.

signal changed(text: String)

const EmpScript := preload("res://scripts/combat/emp_grenade.gd")

## name -> stats. dmg per pellet; heat per shot (guns are loud).
const WEAPONS := {
	"baton":   {"label": "Stun baton", "kind": "melee", "dmg": 0.0, "rate": 0.5, "range": 2.4, "ammo": -1, "heat": 0.15},
	"taser":   {"label": "Taser", "kind": "taser", "dmg": 0.0, "rate": 1.2, "range": 11.0, "ammo": -1, "heat": 0.2},
	"paint":   {"label": "Paint gun", "kind": "paint", "dmg": 0.0, "rate": 0.6, "range": 30.0, "ammo": 20, "heat": 0.0},
	"emp":     {"label": "EMP grenade", "kind": "emp", "dmg": 0.0, "rate": 1.0, "range": 18.0, "ammo": 4, "heat": 0.5},
	"pistol":  {"label": "Pistol", "kind": "bullet", "dmg": 34.0, "rate": 0.3, "range": 40.0, "ammo": 60, "heat": 0.5, "spread": 1.5},
	"smg":     {"label": "SMG", "kind": "bullet", "dmg": 8.0, "rate": 0.08, "range": 30.0, "ammo": 240, "heat": 0.18, "spread": 5.0},
	"shotgun": {"label": "Shotgun", "kind": "bullet", "dmg": 11.0, "rate": 0.85, "range": 16.0, "ammo": 32, "heat": 0.8, "spread": 9.0, "pellets": 8},
}
const ORDER := ["baton", "taser", "paint", "emp", "pistol", "smg", "shotgun"]

var owned: Array[String] = []
var ammo := {}
var current := "pistol"
var aim_point := Vector3.ZERO
var _cooldown := 0.0
var _trigger := false
var _tracer: MeshInstance3D
var _tracer_mesh: ImmediateMesh
var _tracer_lines: Array = []    # [from, to, time_left]
var _player: Node3D


func _ready() -> void:
	_player = get_parent()
	owned.assign(ORDER)
	for w: String in WEAPONS:
		ammo[w] = WEAPONS[w].ammo
	_tracer_mesh = ImmediateMesh.new()
	_tracer = MeshInstance3D.new()
	_tracer.mesh = _tracer_mesh
	_tracer.top_level = true
	_tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color(1.0, 0.9, 0.5)
	_tracer.material_override = mat
	add_child(_tracer)
	_emit_changed()


func label() -> String:
	var w: Dictionary = WEAPONS[current]
	var a: int = ammo[current]
	return w.label if a < 0 else "%s  %d" % [w.label, a]


func _emit_changed() -> void:
	changed.emit(label())


func select(name: String) -> void:
	if name in owned:
		current = name
		_emit_changed()


func next_weapon() -> void:
	var i := owned.find(current)
	select(owned[(i + 1) % owned.size()])


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("weapon_next"):
		next_weapon()
	elif event is InputEventKey and event.pressed and not event.echo:
		var k: int = (event as InputEventKey).physical_keycode - KEY_1
		if k >= 0 and k < ORDER.size():
			select(ORDER[k])
	# Mouse fire on desktop only: on phones, taps are touch-emulated clicks.
	if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT \
			and not Controls.is_touch_device():
		_trigger = (event as InputEventMouseButton).pressed


## Touch FIRE button (and tests): hold to keep firing automatic weapons.
func set_trigger(down: bool) -> void:
	_trigger = down


func _process(delta: float) -> void:
	_cooldown -= delta
	if _player.get("vehicle"):
		_trigger = false
	if _trigger and _cooldown <= 0.0:
		fire()
	_draw_tracers(delta)


## Where the shot goes: mouse on desktop, auto-aim on touch.
func _aim() -> Vector3:
	var from := _muzzle()
	if Controls.is_touch_device() or get_viewport() == null:
		return _auto_aim(from)
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return _auto_aim(from)
	var mp := get_viewport().get_mouse_position()
	var o := cam.project_ray_origin(mp)
	var d := cam.project_ray_normal(mp)
	if absf(d.y) < 0.001:
		return _auto_aim(from)
	var t := (from.y - o.y) / d.y
	return o + d * t


func _auto_aim(from: Vector3) -> Vector3:
	var facing := _facing()
	var best: Damageable = null
	var best_score := INF
	var reach: float = WEAPONS[current].range
	for n in get_tree().get_nodes_in_group("damageable"):
		var d: Damageable = n
		if d.dead or not d.auto_aim or d.is_ancestor_of(self) or (_player.get("vehicle") and d.get_parent() == _player.vehicle):
			continue
		var v := d.global_position - from
		var dist := v.length()
		if dist > reach or dist < 0.1:
			continue
		var dot := facing.dot(Vector3(v.x, 0, v.z).normalized())
		if dot < 0.5:
			continue
		var score := dist * (2.0 - dot)
		if score < best_score:
			best = d
			best_score = score
	if best:
		return best.global_position
	return from + facing * reach


func _facing() -> Vector3:
	var vis = _player.get("_visual")
	if vis:
		var f := -(vis as Node3D).global_basis.z
		return Vector3(f.x, 0, f.z).normalized()
	return Vector3.FORWARD


func _muzzle() -> Vector3:
	return _player.global_position + Vector3.UP * 1.2


## Fire the current weapon. `at` aims at a world point; by default it aims
## with the mouse (desktop) or auto-aims (touch).
func fire(at := Vector3.INF) -> bool:
	var w: Dictionary = WEAPONS[current]
	if _cooldown > 0.0:
		return false
	if ammo[current] == 0:
		_player.get_tree().get_first_node_in_group("session").say("Out of ammo: %s" % w.label)
		_trigger = false
		return false
	_cooldown = w.rate
	if ammo[current] > 0:
		ammo[current] -= 1
	aim_point = _aim() if at == Vector3.INF else at
	var from := _muzzle()
	# Shots go straight at the aim point (up to lamp heads, down to the
	# road); the player turns to face it on the ground plane.
	var dir := aim_point - from
	var flat := Vector3(dir.x, 0, dir.z)
	if flat.length() < 0.01:
		flat = _facing()
		dir = flat
	flat = flat.normalized()
	dir = dir.normalized()
	var vis = _player.get("_visual")
	if vis:
		vis.rotation.y = atan2(-flat.x, -flat.z)

	match w.kind:
		"emp":
			var g: Node3D = EmpScript.new()
			_player.get_parent().add_child(g)
			g.launch(from, from + flat * minf(w.range, Vector2(aim_point.x - from.x, aim_point.z - from.z).length()))
		"melee":
			_hit_scan(from, dir, w, 0.0)
		_:
			var pellets: int = w.get("pellets", 1)
			for i in pellets:
				var spread := deg_to_rad(randf_range(-1.0, 1.0) * w.get("spread", 0.0))
				_hit_scan(from, dir.rotated(Vector3.UP, spread), w, w.dmg)
	var session := Session.of(self)
	if session:
		session.add_heat(w.heat)
		if w.kind == "bullet":
			session.add_chaos(1)
	if w.kind == "bullet":
		# Gunfire: the whole street notices.
		for ped in get_tree().get_nodes_in_group("pedestrians"):
			ped.panic_from(from, 28.0)
	_emit_changed()
	return true


## One shot along `dir`: stops at the first wall/car body or damageable.
func _hit_scan(from: Vector3, dir: Vector3, w: Dictionary, dmg: float) -> void:
	var reach: float = w.range
	var space := get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(from, from + dir * reach)
	var excl: Array[RID] = []
	if _player is CollisionObject3D:
		excl.append((_player as CollisionObject3D).get_rid())
	if _player.get("vehicle"):
		excl.append((_player.vehicle as CollisionObject3D).get_rid())
	q.exclude = excl
	var hit := space.intersect_ray(q)
	var wall_dist := reach
	var hit_target: Damageable = null
	if hit:
		wall_dist = from.distance_to(hit.position)
		for c in (hit.collider as Node).get_children():
			if c is Damageable:
				hit_target = c
	# Small props and people have no physics body: sphere tests.
	var best := wall_dist
	for n in get_tree().get_nodes_in_group("damageable"):
		var d: Damageable = n
		if d.get_parent() == _player or d.get_parent() == _player.get("vehicle"):
			continue
		var t := d.ray_hit(from, dir, best)
		if t < best:
			best = t
			hit_target = d
	var end := from + dir * best
	if hit_target:
		hit_target.last_hit = end
		match w.kind:
			"paint":
				var h := hit_target.get_parent().find_children("*", "Hackable", false, false)
				for hk in h:
					hk.add_to_group("tagged")
				Fx.sparks(hit_target.get_parent(), Vector3.UP, Color("ff5d8f"))
				var s := Session.of(self)
				if s:
					s.say("Tagged: hack it from anywhere")
			"melee", "taser":
				hit_target.take(0.0, w.kind, from)
			_:
				hit_target.take(dmg, "bullet", from)
	if w.kind != "melee":
		_tracer_lines.append([from, end, 0.08])


func _draw_tracers(delta: float) -> void:
	if _tracer_lines.is_empty() and _tracer_mesh.get_surface_count() == 0:
		return
	_tracer_mesh.clear_surfaces()
	for t in _tracer_lines:
		t[2] -= delta
	_tracer_lines = _tracer_lines.filter(func(t): return t[2] > 0.0)
	if _tracer_lines.is_empty():
		return
	_tracer_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for t in _tracer_lines:
		_tracer_mesh.surface_add_vertex(t[0])
		_tracer_mesh.surface_add_vertex(t[1])
	_tracer_mesh.surface_end()
