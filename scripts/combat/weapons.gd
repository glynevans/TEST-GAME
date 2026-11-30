class_name WeaponController
extends Node3D
## The player's weapons, top-down shooter style.
## Desktop: the mouse always aims; LEFT click fires; hold RIGHT to aim
## steadily (laser sight, tighter spread, camera leans toward the aim).
## R reloads (automatic when a magazine runs dry). Mouse wheel or Z cycles;
## hold Z for the weapon wheel (time slows); 1-7 pick directly.
## Touch: drag the FIRE stick to aim and shoot, tap it to auto-aim; WPN taps
## to cycle, hold WPN for the wheel.
## Spread "blooms" while you keep firing and recovers when you stop; it is
## tighter when crouched or aiming and wider on the move.
##
## Two aiming modes (L switches; phones start in lock-on):
##   cursor   aim with the mouse (above)
##   lock-on  the nearest visible target is locked automatically; Tab (or
##            TGT on touch) cycles to the next one; shots go to the lock.

signal changed(text: String)
signal hit_confirmed
signal wheel_changed(open: bool)

const EmpScript := preload("res://scripts/combat/emp_grenade.gd")

## mag: rounds per magazine (-1 = no ammo needed); reserve: spare rounds.
## spread: base cone (degrees); kick: bloom per shot and recoil strength.
const WEAPONS := {
	"baton":   {"label": "Stun baton", "kind": "melee", "dmg": 0.0, "rate": 0.5, "range": 2.4, "mag": -1, "reserve": 0, "reload": 0.0, "heat": 0.15, "spread": 0.0, "kick": 0.0},
	"taser":   {"label": "Taser", "kind": "taser", "dmg": 0.0, "rate": 1.2, "range": 11.0, "mag": -1, "reserve": 0, "reload": 0.0, "heat": 0.2, "spread": 1.0, "kick": 0.2},
	"paint":   {"label": "Paint gun", "kind": "paint", "dmg": 0.0, "rate": 0.6, "range": 30.0, "mag": 10, "reserve": 20, "reload": 1.4, "heat": 0.0, "spread": 1.0, "kick": 0.2},
	"emp":     {"label": "EMP grenade", "kind": "emp", "dmg": 0.0, "rate": 1.0, "range": 18.0, "mag": 1, "reserve": 3, "reload": 0.8, "heat": 0.5, "spread": 0.0, "kick": 0.0},
	"pistol":  {"label": "Pistol", "kind": "bullet", "dmg": 34.0, "rate": 0.3, "range": 40.0, "mag": 12, "reserve": 48, "reload": 1.1, "heat": 0.5, "spread": 1.5, "kick": 0.6},
	"smg":     {"label": "SMG", "kind": "bullet", "dmg": 8.0, "rate": 0.08, "range": 30.0, "mag": 32, "reserve": 192, "reload": 1.6, "heat": 0.18, "spread": 4.0, "kick": 0.35},
	"shotgun": {"label": "Shotgun", "kind": "bullet", "dmg": 11.0, "rate": 0.85, "range": 16.0, "mag": 6, "reserve": 24, "reload": 2.2, "heat": 0.8, "spread": 9.0, "kick": 1.2, "pellets": 8},
	"grenade": {"label": "Grenade", "kind": "frag", "dmg": 140.0, "rate": 1.0, "range": 20.0, "mag": 1, "reserve": 5, "reload": 0.8, "heat": 1.2, "spread": 0.0, "kick": 0.0},
	"rifle":   {"label": "Assault rifle", "kind": "bullet", "dmg": 18.0, "rate": 0.11, "range": 40.0, "mag": 30, "reserve": 240, "reload": 1.8, "heat": 0.3, "spread": 2.5, "kick": 0.35},
	"sniper":  {"label": "Sniper rifle", "kind": "bullet", "dmg": 120.0, "rate": 1.2, "range": 70.0, "mag": 5, "reserve": 25, "reload": 2.4, "heat": 0.9, "spread": 0.2, "kick": 1.5},
	"rpg":     {"label": "RPG", "kind": "rocket", "dmg": 220.0, "rate": 1.0, "range": 60.0, "mag": 1, "reserve": 4, "reload": 2.5, "heat": 2.0, "spread": 0.5, "kick": 1.8},
}
## The weapon wheel: 8 combat slots, keys 1-8.
const ORDER := ["baton", "pistol", "smg", "rifle", "shotgun", "sniper", "rpg", "grenade"]
## Hacker gadgets: key 9 cycles through them.
const GADGETS := ["taser", "paint", "emp"]
const RocketScript := preload("res://scripts/combat/rocket.gd")
const FragScript := preload("res://scripts/combat/frag_grenade.gd")
const LOCK_RANGE_BONUS := 4.0
const WHEEL_HOLD := 0.25      # seconds holding Z before the wheel opens
const ARMED_TIME := 1.2       # gun stays up this long after a shot

var owned: Array[String] = []
var mag := {}
var reserve := {}
## Total rounds left (mag + reserve) per weapon, -1 = unlimited.
var ammo := {}
var current := "rifle"
var aim_point := Vector3.ZERO
var aiming := false
var bloom := 0.0
var reloading := 0.0          # seconds left; 0 = not reloading
var wheel_open := false
var wheel_choice := ""
var _cooldown := 0.0
var _trigger := false
var _since_shot := 99.0
var _stick := Vector2.ZERO    # touch aim stick (screen space)
var _z_held := -1.0
var _tracer: MeshInstance3D
var _tracer_mesh: ImmediateMesh
var _tracer_lines: Array = []    # [from, to, time_left, colour]
var _flash: MeshInstance3D
var _flash_left := 0.0
var _player: Node3D
## "cursor" or "lock".
var aim_mode := "cursor"
var lock_target: Damageable
var _lock_scan := 0.0


func _ready() -> void:
	_player = get_parent()
	owned.assign(ORDER + GADGETS)
	for w: String in WEAPONS:
		mag[w] = WEAPONS[w].mag
		reserve[w] = WEAPONS[w].reserve
	_sync_ammo()
	_tracer_mesh = ImmediateMesh.new()
	_tracer = MeshInstance3D.new()
	_tracer.mesh = _tracer_mesh
	_tracer.top_level = true
	_tracer.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	mat.vertex_color_use_as_albedo = true
	_tracer.material_override = mat
	add_child(_tracer)
	_flash = StyleKit.box(Vector3(0.1, 0.1, 0.7), Color("fff6d0"), 1.0, false)
	_flash.top_level = true
	_flash.visible = false
	add_child(_flash)
	if Controls.is_touch_device():
		aim_mode = "lock"
	_emit_changed()


func _sync_ammo() -> void:
	for w: String in WEAPONS:
		ammo[w] = -1 if mag[w] < 0 else mag[w] + reserve[w]


func label() -> String:
	var w: Dictionary = WEAPONS[current]
	if mag[current] < 0:
		return w.label
	return "%s  %d / %d" % [w.label, mag[current], reserve[current]]


func _emit_changed() -> void:
	_sync_ammo()
	changed.emit(label())


func select(name: String) -> void:
	if name in owned and name != current:
		current = name
		reloading = 0.0
		bloom = 0.0
		_emit_changed()


## Wheel / Z / mouse wheel cycle the 8 combat weapons.
func next_weapon(step := 1) -> void:
	var i := ORDER.find(current)
	if i < 0:
		i = 0 if step > 0 else 1
	select(ORDER[(i + step + ORDER.size()) % ORDER.size()])


## Key 9 / GDG: cycle the hacker gadgets.
func next_gadget() -> void:
	var i := GADGETS.find(current)
	select(GADGETS[(i + 1) % GADGETS.size()])


func is_gadget(name: String) -> bool:
	return name in GADGETS


## Gun is up: aiming, fired recently, or locked on. The player faces the
## aim point.
func is_armed() -> bool:
	return _player.get("vehicle") == null and WEAPONS[current].kind != "melee" \
		and (aiming or _since_shot < ARMED_TIME or _stick.length() > 0.3 or (has_lock() and (_trigger or _since_shot < ARMED_TIME * 2.0)))


# --- input ----------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("aim_mode"):
		toggle_aim_mode()
	elif event.is_action_pressed("target_next"):
		cycle_target()
	elif event.is_action_pressed("reload"):
		reload()
	elif event.is_action_pressed("gadget_next"):
		next_gadget()
	elif event.is_action_pressed("weapon_next"):
		_z_held = 0.0
	elif event.is_action_released("weapon_next"):
		if wheel_open:
			close_wheel(true)
		elif _z_held >= 0.0:
			next_weapon()
		_z_held = -1.0
	elif event is InputEventKey and event.pressed and not event.echo:
		var k: int = (event as InputEventKey).physical_keycode - KEY_1
		if k >= 0 and k < ORDER.size():
			select(ORDER[k])
	if Controls.is_touch_device():
		return   # taps arrive as emulated clicks: ignore them for shooting
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		match mb.button_index:
			MOUSE_BUTTON_LEFT:
				if wheel_open and not mb.pressed:
					close_wheel(true)
				else:
					_trigger = mb.pressed
			MOUSE_BUTTON_RIGHT:
				aiming = mb.pressed
			MOUSE_BUTTON_WHEEL_UP:
				if mb.pressed and not mb.shift_pressed:
					next_weapon(-1)
			MOUSE_BUTTON_WHEEL_DOWN:
				if mb.pressed and not mb.shift_pressed:
					next_weapon(1)


## Touch FIRE (and tests): hold to keep firing automatic weapons.
func set_trigger(down: bool) -> void:
	_trigger = down


## Touch aim stick: screen-space direction (zero = released).
func set_aim_stick(v: Vector2) -> void:
	_stick = v
	aiming = v.length() > 0.3


# --- lock-on ----------------------------------------------------------------------

func toggle_aim_mode() -> void:
	aim_mode = "lock" if aim_mode == "cursor" else "cursor"
	lock_target = null
	var s := Session.of(self)
	if s:
		s.say("Aim: " + ("LOCK-ON (Tab cycles targets)" if aim_mode == "lock" else "CURSOR"))


## Targets you could lock: alive, aimable, in range and in sight. Nearest
## and most in front first.
func lock_candidates() -> Array[Damageable]:
	var out: Array[Damageable] = []
	var from := _muzzle()
	var reach: float = WEAPONS[current].range + LOCK_RANGE_BONUS
	var facing := _facing()
	var scored := []
	for n in get_tree().get_nodes_in_group("damageable"):
		var d: Damageable = n
		if d.dead or not d.auto_aim or d.get_parent() == _player or d.get_parent() == _player.get("vehicle"):
			continue
		var v := d.global_position - from
		var dist := v.length()
		if dist > reach or dist < 0.5:
			continue
		if not _in_sight(from, d):
			continue
		var dot := facing.dot(Vector3(v.x, 0, v.z).normalized())
		scored.append([dist * (1.6 - 0.6 * dot), d])
	scored.sort_custom(func(a, b): return a[0] < b[0])
	for e in scored:
		out.append(e[1])
	return out


func _in_sight(from: Vector3, d: Damageable) -> bool:
	var q := PhysicsRayQueryParameters3D.create(from, d.global_position)
	var excl: Array[RID] = []
	if _player is CollisionObject3D:
		excl.append((_player as CollisionObject3D).get_rid())
	if d.get_parent() is CollisionObject3D:
		excl.append((d.get_parent() as CollisionObject3D).get_rid())
	q.exclude = excl
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Tab / TGT: lock the next target in the list.
func cycle_target() -> void:
	if aim_mode != "lock":
		return
	var list := lock_candidates()
	if list.is_empty():
		lock_target = null
		return
	var i := list.find(lock_target)
	lock_target = list[(i + 1) % list.size()]


func _keep_lock(delta: float) -> void:
	if aim_mode != "lock":
		return
	_lock_scan -= delta
	var lost: bool = lock_target == null or not is_instance_valid(lock_target) or lock_target.dead \
		or lock_target.global_position.distance_to(_muzzle()) > WEAPONS[current].range + LOCK_RANGE_BONUS * 2.0
	if lost or _lock_scan <= 0.0:
		_lock_scan = 0.3
		if lost or not _in_sight(_muzzle(), lock_target):
			var list := lock_candidates()
			lock_target = list[0] if not list.is_empty() else null


func has_lock() -> bool:
	return aim_mode == "lock" and lock_target != null and is_instance_valid(lock_target) and not lock_target.dead


# --- weapon wheel -----------------------------------------------------------------

func open_wheel() -> void:
	wheel_open = true
	wheel_choice = current
	Engine.time_scale = 0.3
	wheel_changed.emit(true)


## Called by the HUD with the slice under the pointer / stick.
func hover_wheel(name: String) -> void:
	if name in owned:
		wheel_choice = name


func close_wheel(apply: bool) -> void:
	if not wheel_open:
		return
	wheel_open = false
	Engine.time_scale = 0.45 if _player.get("focus_on") else 1.0
	if apply:
		select(wheel_choice)
	wheel_changed.emit(false)


# --- reloading ----------------------------------------------------------------------

func reload() -> bool:
	if mag[current] < 0 or reloading > 0.0:
		return false
	var w: Dictionary = WEAPONS[current]
	if mag[current] >= w.mag or reserve[current] <= 0:
		return false
	reloading = w.reload
	return true


func reload_progress() -> float:
	if reloading <= 0.0:
		return 0.0
	return 1.0 - reloading / WEAPONS[current].reload


func _finish_reload() -> void:
	var w: Dictionary = WEAPONS[current]
	var take: int = mini(w.mag - mag[current], reserve[current])
	mag[current] += take
	reserve[current] -= take
	_emit_changed()


# --- per frame ------------------------------------------------------------------------

func _process(delta: float) -> void:
	var real_dt := delta / maxf(Engine.time_scale, 0.01)
	if _z_held >= 0.0:
		_z_held += real_dt
		if _z_held > WHEEL_HOLD and not wheel_open:
			open_wheel()
	_cooldown -= delta
	_since_shot += delta
	bloom = maxf(0.0, bloom - delta * 2.5)
	if reloading > 0.0:
		reloading -= delta
		if reloading <= 0.0:
			reloading = 0.0
			_finish_reload()
	if _player.get("vehicle"):
		_trigger = false
		aiming = false
	_keep_lock(delta)
	if not wheel_open:
		aim_point = _aim()
		if (_trigger or _stick.length() > 0.55) and _cooldown <= 0.0:
			fire(aim_point if _stick.length() > 0.55 else Vector3.INF)
	_update_player_aim()
	_flash_left -= delta
	_flash.visible = _flash_left > 0.0
	_draw_lines(delta)


func _update_player_aim() -> void:
	var rig = _player.get("_rig")
	if not is_armed():
		_player.set("aim_dir", Vector3.ZERO)
		if rig and _player.get("vehicle") == null:
			rig.look_offset = Vector3.ZERO
		return
	var d := aim_point - _player.global_position
	d.y = 0.0
	if d.length() > 0.2:
		_player.set("aim_dir", d.normalized())
	# Camera leans toward the aim, more when aiming steadily.
	if rig:
		var lean := minf(d.length(), 18.0) * (0.45 if aiming else 0.2)
		rig.look_offset = d.normalized() * lean if d.length() > 0.2 else Vector3.ZERO


## Current half-cone of spread, in degrees.
func spread_now() -> float:
	var w: Dictionary = WEAPONS[current]
	var s: float = w.spread * (1.0 + bloom)
	var v = _player.get("velocity")
	if v is Vector3 and Vector2(v.x, v.z).length() > 1.0:
		s *= 1.6
	if _player.get("crouched"):
		s *= 0.6
	if aiming:
		s *= 0.5
	return s


## Where the shot goes: mouse on desktop (with a little magnetism to nearby
## targets), the aim stick or auto-aim on touch.
func _aim() -> Vector3:
	var from := _muzzle()
	if has_lock():
		return lock_target.global_position
	var rig = _player.get("_rig")
	if _stick.length() > 0.3 and rig:
		var gb: Array[Vector3] = rig.ground_basis()
		var dir: Vector3 = (gb[1] * _stick.x - gb[0] * _stick.y).normalized()
		return _assist(from + dir * WEAPONS[current].range * 0.6, 2.5)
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
	return _assist(o + d * t, 1.2)


## Snap to a damageable target close to `point` (aim assist).
func _assist(point: Vector3, radius: float) -> Vector3:
	var best: Damageable = null
	var best_d := radius
	for n in get_tree().get_nodes_in_group("damageable"):
		var d: Damageable = n
		if d.dead or not d.auto_aim or d.get_parent() == _player:
			continue
		var gp := d.global_position
		var dist := Vector2(gp.x - point.x, gp.z - point.z).length()
		if dist < best_d:
			best = d
			best_d = dist
	return best.global_position if best else point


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
	var low: bool = _player.get("crouched") == true and _player.get("popped") != true
	return _player.global_position + Vector3.UP * (0.75 if low else 1.2)


# --- firing ------------------------------------------------------------------------------

## Fire the current weapon. `at` aims at a world point; by default it aims
## with the mouse (desktop) or auto-aims (touch).
func fire(at := Vector3.INF) -> bool:
	var w: Dictionary = WEAPONS[current]
	if _cooldown > 0.0 or reloading > 0.0 or wheel_open:
		return false
	if mag[current] == 0:
		if not reload():
			var s := Session.of(self)
			if s:
				s.say("Out of ammo: %s" % w.label)
			_trigger = false
		return false
	aim_point = _aim() if at == Vector3.INF else at
	var from := _muzzle()
	var dir := aim_point - from
	var flat := Vector3(dir.x, 0, dir.z)
	if flat.length() < 0.01:
		flat = _facing()
		dir = flat
	flat = flat.normalized()
	dir = dir.normalized()
	# Tall cover in the way: you can only shoot round its edge.
	if _player.get("in_cover") and not _player.get("cover_low") and _player.get("cover_edge") == 0 \
			and flat.dot(_player.cover_normal) < -0.2:
		var s2 := Session.of(self)
		if s2:
			s2.say("Move to the edge of the wall to shoot")
		return false
	_cooldown = w.rate
	_since_shot = 0.0
	if mag[current] > 0:
		mag[current] -= 1
	var vis = _player.get("_visual")
	if vis:
		vis.rotation.y = atan2(-flat.x, -flat.z)

	match w.kind:
		"rocket":
			var rk: Node3D = RocketScript.new()
			_player.get_parent().add_child(rk)
			rk.launch(from + flat * 0.8, dir, w.range, w.dmg, _player)
		"frag":
			var fg: Node3D = FragScript.new()
			_player.get_parent().add_child(fg)
			fg.launch(from, from + flat * minf(w.range, Vector2(aim_point.x - from.x, aim_point.z - from.z).length()))
		"emp":
			var g: Node3D = EmpScript.new()
			_player.get_parent().add_child(g)
			g.launch(from, from + flat * minf(w.range, Vector2(aim_point.x - from.x, aim_point.z - from.z).length()))
		"melee":
			_hit_scan(from, dir, w, 0.0)
		_:
			var pellets: int = w.get("pellets", 1)
			var cone := spread_now()
			for i in pellets:
				var a := deg_to_rad(randf_range(-1.0, 1.0) * cone)
				_hit_scan(from, dir.rotated(Vector3.UP, a), w, w.dmg)
	bloom = minf(bloom + w.kick, 3.0)
	if w.kind == "bullet":
		_flash.global_position = from + flat * 0.55
		if flat.length() > 0.01:
			_flash.look_at(from + flat * 4.0, Vector3.UP)
		_flash_left = 0.04
		var world := _player.get_parent() as Node3D
		if world:
			Fx.muzzle(world, from + flat * 0.45, flat, int(w.get("pellets", 1)) > 1)
		Fx.debris(get_parent(), _player.global_position + Vector3.UP * 1.1 + flat.cross(Vector3.UP) * 0.3,
			Color("d4a017"), 1, 0.06, 2.5)   # shell casing
		var rig = _player.get("_rig")
		if rig:
			rig.shake(w.kick * 0.12)
	var session := Session.of(self)
	if session:
		session.add_heat(w.heat)
		if w.kind == "bullet":
			session.add_chaos(1)
	if w.kind == "bullet":
		for ped in get_tree().get_nodes_in_group("spookable"):
			ped.panic_from(from, 28.0)
	if mag[current] == 0 and reserve[current] > 0:
		reload()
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
		if hit_target.auto_aim:
			hit_confirmed.emit()
		match w.kind:
			"paint":
				var h := hit_target.get_parent().find_children("*", "Hackable", false, false)
				for hk in h:
					hk.add_to_group("tagged")
				Fx.sparks(hit_target.get_parent(), Vector3.UP, Color("ff5d8f"), 14)
				var s := Session.of(self)
				if s:
					s.say("Tagged: hack it from anywhere")
			"melee", "taser":
				hit_target.take(0.0, w.kind, from)
			_:
				hit_target.take(dmg, "bullet", from)
	if w.kind == "bullet":
		var world := _player.get_parent() as Node3D
		if world:
			Fx.impact(world, end, int(w.get("pellets", 1)) <= 1)
	elif w.kind == "taser":
		var world2 := _player.get_parent() as Node3D
		if world2:
			Fx.sparks(world2, end, Color("7fe7ff"), 12)
	if w.kind != "melee":
		var col := Color(1.0, 0.94, 0.7)
		var life := 0.07
		if current == "shotgun":
			col = Color(1.0, 0.62, 0.28)
			life = 0.05
		elif current == "smg":
			col = Color(1.0, 0.97, 0.82)
			life = 0.045
		elif current == "taser":
			col = Color(0.45, 0.9, 1.0)
			life = 0.12
		_tracer_lines.append([from, end, life, col, life])


func _draw_lines(delta: float) -> void:
	_tracer_mesh.clear_surfaces()
	for t in _tracer_lines:
		t[2] -= delta
	_tracer_lines = _tracer_lines.filter(func(t): return t[2] > 0.0)
	var laser: bool = aiming and is_armed() and WEAPONS[current].kind in ["bullet", "taser", "paint"]
	if _tracer_lines.is_empty() and not laser:
		return
	_tracer_mesh.surface_begin(Mesh.PRIMITIVE_LINES)
	for t in _tracer_lines:
		var life: float = t[2]
		var maxl: float = t[4] if t.size() > 4 else 0.06
		var fade := clampf(life / maxf(maxl, 0.001), 0.0, 1.0)
		var col: Color = t[3]
		col.a = fade
		var a: Vector3 = t[0]
		var b: Vector3 = t[1]
		var side := (b - a).cross(Vector3.UP)
		if side.length() > 0.001:
			side = side.normalized() * 0.025
		else:
			side = Vector3.ZERO
		_tracer_mesh.surface_set_color(col)
		_tracer_mesh.surface_add_vertex(a)
		_tracer_mesh.surface_set_color(Color(col.r, col.g, col.b, fade * 0.25))
		_tracer_mesh.surface_add_vertex(b)
		var hot := Color(1.0, 1.0, 0.95, fade)
		_tracer_mesh.surface_set_color(hot)
		_tracer_mesh.surface_add_vertex(a + side)
		_tracer_mesh.surface_set_color(Color(hot.r, hot.g, hot.b, fade * 0.2))
		_tracer_mesh.surface_add_vertex(b + side)
	if laser:
		# Laser sight while aiming steadily.
		var from := _muzzle()
		var col := Color(1.0, 0.15, 0.2)
		_tracer_mesh.surface_set_color(col)
		_tracer_mesh.surface_add_vertex(from)
		_tracer_mesh.surface_set_color(col)
		_tracer_mesh.surface_add_vertex(aim_point)
	_tracer_mesh.surface_end()
