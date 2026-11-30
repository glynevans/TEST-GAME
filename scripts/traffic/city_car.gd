extends AnimatableBody3D
## A car on the RoadGenerator AI lanes. Keeps its distance, brakes for red
## lights and people, and can be hacked:
##   Stall engine   stops dead with hazards flashing (blocks the lane)
##   Runaway        floors it, ignores everything, and rams whatever is ahead
##   Kill & unlock  stops it and opens the doors: steal it quietly
## Or just walk up and press C to carjack it (loud).
## The player drives it in PLAYER mode (arcade handling); when they get out
## it's left PARKED.

enum Kind { CAR, CAB, BUS }
enum Mode { DRIVE, STALLED, RUNAWAY, PLAYER, PARKED, WRECK }

const PedScript := preload("res://scripts/npc/pedestrian.gd")
const TOP_SPEED := 24.0
const REVERSE_SPEED := 8.0

const HAZARD := Vector3(0.35, 0.22, 0.1)

@export var kind := Kind.CAR
@export var cruise_speed := 11.0
@export var accel := 5.0
@export var brake := 16.0

var speed := 0.0
var agent: LaneFollower
var length := 4.2
var mode := Mode.DRIVE
var tint := Color.WHITE
var _mode_left := 0.0
var _hazards: Array[MeshInstance3D] = []
var _blink := 0.0
var _smoke: CPUParticles3D
var unlocked := false      # hacked open: stealing it is quiet
var has_driver := true
var _bumped := 0.0         # cooldown so one crash counts once
var damage: Damageable
var _smoke_plume: CPUParticles3D
var _fire_plume: CPUParticles3D


func _ready() -> void:
	add_to_group("cars")
	add_to_group("blockers")
	sync_to_physics = false
	_build_body()
	agent = LaneFollower.new()
	agent.name = "LaneFollower"
	agent.rng.seed = hash(name) + get_instance_id()
	add_child(agent)

	damage = Damageable.new()
	# Balance (3D.5): pistol ~9 shots, shotgun 3-4 close up, SMG ~3 s.
	damage.max_hp = 650.0 if kind == Kind.BUS else 300.0
	damage.radius = 2.2 if kind != Kind.BUS else 3.0
	damage.position = Vector3(0, 1.0, 0)
	damage.handler = self
	add_child(damage)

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
			tint = StyleKit.FACADES[randi() % StyleKit.FACADES.size()]
	length = size.z

	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position.y = size.y * 0.5 + 0.35
	add_child(col)

	# Whole car body is one merged mesh: one draw call.
	var b := StyleKit.Builder.new()
	var y0 := size.y * 0.5 + 0.35
	b.box(Transform3D(Basis(), Vector3(0, y0, 0)), size, tint)
	if kind != Kind.BUS:
		var top_pos := Vector3(0, size.y + 0.35 + cabin.y * 0.5, 0.2)
		b.box(Transform3D(Basis(), top_pos), cabin, tint.lightened(0.15))
		b.box(Transform3D(Basis(), top_pos), cabin * Vector3(1.02, 0.6, 0.9), Color("9fd8ff"))
		if kind == Kind.CAB:
			b.box(Transform3D(Basis(), top_pos + Vector3(0, cabin.y * 0.5 + 0.12, 0)),
				Vector3(0.8, 0.25, 0.35), Color("ffd23f"), 0.6)
	else:
		for row in [1.6, 3.4]:
			b.box(Transform3D(Basis(), Vector3(0, row, 0)), Vector3(2.64, 0.75, 9.6), Color("9fd8ff"))
		b.box(Transform3D(Basis(), Vector3(0, 2.45, 0)), Vector3(2.66, 0.18, 10.52), Color("f4efe6"))
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			b.box(Transform3D(Basis(), Vector3(x * size.x * 0.5, 0.38, z * size.z * 0.33)),
				Vector3(0.4, 0.75, 0.75), StyleKit.color("ink"))
	# Headlamps (front = -Z) and tail lights.
	for x in [-1.0, 1.0]:
		b.box(Transform3D(Basis(), Vector3(x * (size.x * 0.5 - 0.35), 0.75, -size.z * 0.5 - 0.02)),
			Vector3(0.4, 0.22, 0.06), Color("fff4d6"), 1.0)
		b.box(Transform3D(Basis(), Vector3(x * (size.x * 0.5 - 0.35), 0.8, size.z * 0.5 + 0.02)),
			Vector3(0.35, 0.18, 0.06), Color("ff2a3a"), 0.8)
	b.flush_to(self, "Body")
	_add_beam(size)
	_add_tail(size)

	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			var lamp := StyleKit.box(HAZARD, Color("ffb020").darkened(0.6))
			lamp.position = Vector3(x * (size.x * 0.5 - 0.3), size.y * 0.6 + 0.35, z * (size.z * 0.5 + 0.02))
			add_child(lamp)
			_hazards.append(lamp)


static var _beam_mat: ShaderMaterial
static var _tail_mat: ShaderMaterial


## Headlight beam: warm pool on the road, with a thin cool edge.
func _add_beam(size: Vector3) -> void:
	if _beam_mat == null:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
void fragment() {
	float along = 1.0 - UV.y;
	float width = mix(0.1, 0.4, along);
	float across = abs(UV.x - 0.5);
	float body = (1.0 - smoothstep(width * 0.45, width * 0.9, across)) * (1.0 - along * 0.82) * smoothstep(0.0, 0.08, along);
	float edge = smoothstep(width * 0.72, width * 0.88, across) * (1.0 - smoothstep(width * 0.88, width, across));
	edge *= (1.0 - along) * smoothstep(0.0, 0.15, along);
	vec3 warm = vec3(1.0, 0.93, 0.78) * body * 0.34;
	vec3 line = vec3(0.55, 0.92, 1.0) * edge * 0.42;
	ALBEDO = warm + line;
}
"""
		_beam_mat = ShaderMaterial.new()
		_beam_mat.shader = sh
	var quad := PlaneMesh.new()
	quad.size = Vector2(size.x * 2.4, 11.0)
	var beam := MeshInstance3D.new()
	beam.name = "Beam"
	beam.mesh = quad
	beam.material_override = _beam_mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position = Vector3(0, 0.08, -size.z * 0.5 - 5.4)
	add_child(beam)


## Tail lights: a short red wash and a faint cool hairline. Easy to miss in daylight.
func _add_tail(size: Vector3) -> void:
	if _tail_mat == null:
		var sh := Shader.new()
		sh.code = """
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled;
void fragment() {
	float along = UV.y;
	float width = mix(0.16, 0.34, along);
	float across = abs(UV.x - 0.5);
	float body = (1.0 - smoothstep(width * 0.4, width, across)) * (1.0 - along) * smoothstep(0.0, 0.1, along);
	float edge = smoothstep(width * 0.78, width * 0.92, across) * (1.0 - smoothstep(width * 0.92, width, across));
	edge *= (1.0 - along) * 0.7;
	vec3 red = vec3(1.0, 0.16, 0.22) * body * 0.26;
	vec3 line = vec3(1.0, 0.55, 0.7) * edge * 0.22;
	ALBEDO = red + line;
}
"""
		_tail_mat = ShaderMaterial.new()
		_tail_mat.shader = sh
	var quad := PlaneMesh.new()
	quad.size = Vector2(size.x * 1.35, 4.2)
	var tail := MeshInstance3D.new()
	tail.name = "TailGlow"
	tail.mesh = quad
	tail.material_override = _tail_mat
	tail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	tail.position = Vector3(0, 0.07, size.z * 0.5 + 2.0)
	add_child(tail)


## Put the car on the nearest lane to `pos`. Returns false if no lane found.
func place_on_road(pos: Vector3) -> bool:
	global_position = pos
	if agent.assign_nearest_lane() != OK:
		return false
	global_position = agent.move_along_lane(0.0)
	_face_along_lane()
	reset_physics_interpolation()
	return true


func hack_actions() -> Array:
	if mode == Mode.PLAYER or mode == Mode.PARKED or mode == Mode.WRECK:
		return []
	if mode != Mode.DRIVE:
		if not unlocked and kind != Kind.BUS:
			return [Hackable.action("restart", "Restart engine"), Hackable.action("unlock", "Unlock doors", 0.1, 0)]
		return [Hackable.action("restart", "Restart engine")]
	var out := [Hackable.action("stall", "Stall engine", 0.3, 5)]
	if kind != Kind.BUS:
		out.append(Hackable.action("unlock", "Kill engine + unlock", 0.2, 3))
	out.append(Hackable.action("runaway", "Runaway!", 1.2, 15))
	return out.slice(0, 2) if kind == Kind.BUS else [out[1], out[2]]


func on_hack(id: String) -> String:
	var name_text: String = ["Car", "Cab", "Bus"][kind]
	match id:
		"stall":
			set_mode(Mode.STALLED, 6.0)
			return "%s engine killed" % name_text
		"runaway":
			set_mode(Mode.RUNAWAY, 6.0)
			return "%s throttle HIJACKED" % name_text
		"unlock":
			unlocked = true
			set_mode(Mode.STALLED, 20.0)
			return "%s doors unlocked: press C to take it" % name_text
		_:
			set_mode(Mode.DRIVE, 0.0)
			return "%s restarted" % name_text


func set_mode(new_mode: Mode, seconds: float) -> void:
	mode = new_mode
	_mode_left = seconds
	if mode == Mode.DRIVE:
		_set_hazards(false)


func is_stalled() -> bool:
	return mode == Mode.STALLED


## Can the player take this car right now? Buses are too big to nick.
func can_steal() -> bool:
	return kind != Kind.BUS and mode != Mode.PLAYER and mode != Mode.WRECK and (speed < 4.0 or mode == Mode.PARKED)


func on_damaged(_amount: float, kind_of: String, _from: Vector3) -> void:
	if kind_of == "emp" and mode == Mode.DRIVE:
		speed = 0.0
		set_mode(Mode.STALLED, 8.0)
	var f := damage.fraction()
	if f < 0.55 and _smoke_plume == null:
		_smoke_plume = Fx.plume(self, Vector3(0, 1.4, -length * 0.4), false)
	if f < 0.25 and _fire_plume == null:
		_fire_plume = Fx.plume(self, Vector3(0, 1.2, -length * 0.4), true)


func on_destroyed(_kind: String, _from: Vector3) -> void:
	var world := get_tree().get_first_node_in_group("level")
	var at := global_position + Vector3.UP * 1.0
	Fx.explosion(get_parent(), at, tint)
	if world:
		var player = world.player
		if player.vehicle == self:
			player.exit_vehicle()
			world.camera_rig.target_zoom = 34.0
		world.camera_rig.shake(0.8)
		world.scorch(global_position)
		world.damage_facade(at, 6.0)
	mode = Mode.WRECK
	speed = 0.0
	var beam := get_node_or_null("Beam")
	if beam:
		beam.visible = false
	var tail := get_node_or_null("TailGlow")
	if tail:
		tail.visible = false
	_set_hazards(false)
	agent.unassign_lane()
	var body := get_node_or_null("Body") as MeshInstance3D
	if body:
		body.mesh = StyleKit.scorched(body.mesh)
		StyleKit.use_player_material(self, false)
	if _smoke_plume == null:
		_smoke_plume = Fx.plume(self, Vector3(0, 1.4, 0), false)
	var session := Session.of(self)
	if session:
		session.add_heat(1.0)
		session.add_chaos(30)
		session.say("BOOM. %s destroyed" % ["Car", "Cab", "Bus"][kind])
	# Chain reactions: nearby things take the blast.
	Damageable.blast(get_tree(), at, 6.0, 160.0)


## The player takes the car. Returns the log line.
func take(player: Node3D) -> String:
	var session := Session.of(self)
	var loud := has_driver and not unlocked
	if has_driver:
		_eject_driver()
	if session:
		session.add_heat(1.2 if loud else 0.3)
		session.add_chaos(10 if loud else 2)
	speed = 0.0
	vel = Vector3.ZERO
	mode = Mode.PLAYER
	_set_hazards(false)
	agent.unassign_lane()
	StyleKit.use_player_material(self, true)
	return "CARJACKED!" if loud else "Car stolen quietly"


## The player gets out: the car stays where it is.
func park() -> void:
	mode = Mode.PARKED
	speed = 0.0
	StyleKit.use_player_material(self, false)


func _eject_driver() -> void:
	has_driver = false
	var world := get_tree().get_first_node_in_group("level")
	if world == null:
		return
	var ped: Node3D = PedScript.new()
	ped.world = world
	var hit: Array = world.map.nearest_road(global_position)
	var road: StreetMap.StreetPath = hit[0]
	ped.path = road
	ped.s = hit[1]
	ped.side = (road.width * 0.5 + StreetMap.PAVEMENT_WALK) * (1.0 if hit[2] >= 0.0 else -1.0)
	world.add_child(ped)
	ped.panic_from(global_position, 99.0)


func forward() -> Vector3:
	return -global_basis.z


func _physics_process(delta: float) -> void:
	if mode == Mode.PLAYER:
		_drive_player(delta)
		return
	if mode == Mode.PARKED or mode == Mode.WRECK:
		return
	if not is_instance_valid(agent.current_lane):
		if agent.assign_nearest_lane() != OK:
			return

	var desired := cruise_speed
	match mode:
		Mode.STALLED:
			desired = 0.0
			_blink += delta
			_set_hazards(fmod(_blink, 0.6) < 0.3)
		Mode.RUNAWAY:
			desired = cruise_speed * 2.4
			var hit := _car_touching_ahead()
			if hit:
				_crash(hit)
		_:
			desired = cruise_speed * clampf((_gap_ahead() - 2.0) / 12.0, 0.0, 1.0)

	if mode != Mode.DRIVE:
		_mode_left -= delta
		if _mode_left <= 0.0:
			set_mode(Mode.DRIVE, 0.0)

	if desired < speed:
		speed = maxf(desired, speed - brake * delta)
	else:
		speed = minf(desired, speed + accel * (2.5 if mode == Mode.RUNAWAY else 1.0) * delta)

	if speed > 0.01:
		global_position = agent.move_along_lane(speed * delta)
		_face_along_lane()


## Player handling (Stage 3E): W/S throttle, brake and reverse; A/D steer;
## Space handbrake (skids, handbrake turns); Shift boost. Velocity is a real
## vector: sideways sliding is bled off by grip, so cars drift a little in
## fast corners and a lot on the handbrake. Walls make you slide along them.
func _drive_player(delta: float) -> void:
	var st := stats()
	var throttle := Input.get_action_strength("move_forward") - Input.get_action_strength("move_back")
	var steer := Input.get_action_strength("move_left") - Input.get_action_strength("move_right")
	var handbrake := Input.is_action_pressed("handbrake")
	_update_boost(delta, Input.is_action_pressed("boost") and throttle > 0.0)
	var fwd := forward()
	var right := global_basis.x
	var v_f := vel.dot(fwd)
	var v_s := vel.dot(right)
	var top: float = st.top_speed * (st.boost if boosting() else 1.0)
	if damage and damage.fraction() < 0.4:
		top *= 0.7
	if _offroad:
		top *= 0.6
	var accel: float = st.accel * (1.5 if boosting() else 1.0)
	if throttle > 0.0:
		v_f = v_f + st.brake * throttle * delta if v_f < -0.5 else minf(top, v_f + accel * throttle * delta)
		if v_f > top:
			v_f = move_toward(v_f, top, st.brake * delta)
	elif throttle < 0.0:
		v_f = v_f + st.brake * throttle * delta if v_f > 0.5 else maxf(-st.reverse_speed, v_f + accel * 0.6 * throttle * delta)
	else:
		v_f = move_toward(v_f, 0.0, 4.0 * delta)      # engine braking / rolling resistance
	if handbrake:
		v_f *= 1.0 - 0.3 * delta * 2.0
	# Grip: bleed off sideways sliding (much less on the handbrake).
	_grip_now = lerpf(_grip_now, st.drift_grip if handbrake else st.grip, 1.0 - exp(-(20.0 if handbrake else 3.3) * delta))
	v_s = lerpf(v_s, 0.0, 1.0 - exp(-_grip_now * delta))
	vel = fwd * v_f + right * v_s
	# Steering: tighter at low speed, gentler at top speed, reversed in reverse.
	var amount := clampf(absf(v_f) / 6.0, 0.0, 1.0) * lerpf(1.0, 0.55, clampf(absf(v_f) / st.top_speed, 0.0, 1.0))
	var yaw_rate: float = steer * st.steer_rate * amount * signf(v_f) * (1.7 if handbrake else 1.0)
	if damage and damage.fraction() < 0.4:
		yaw_rate += 0.15 * signf(v_f)     # a wrecked car pulls to one side
	rotate_y(yaw_rate * delta)
	speed = v_f

	_bumped = maxf(0.0, _bumped - delta)
	var motion := vel * delta
	var hit := move_and_collide(motion)
	if hit:
		var n := hit.get_normal()
		n.y = 0.0
		n = n.normalized() if n.length() > 0.1 else -fwd
		var impact := -vel.dot(n)
		var other := hit.get_collider()
		if impact > 6.0 and _bumped <= 0.0:
			_bumped = 0.6
			var session := Session.of(self)
			if session:
				session.add_chaos(int(impact))
			if other and other.has_method("set_mode") and other != self:
				other.speed = 0.0
				other.set_mode(Mode.STALLED, 6.0)
			_puff_smoke()
			var world := get_tree().get_first_node_in_group("level")
			if world:
				world.camera_rig.shake(clampf(impact / 30.0, 0.1, 0.7))
		# Hard hits hurt: your car, the car you hit, or the wall you hit.
		if impact > 6.0:
			damage.take((impact - 6.0) * 8.0, "vehicle", global_position)
			if other and other.has_method("set_mode") and other != self and other.damage:
				other.damage.take((impact - 6.0) * 8.0, "vehicle", global_position)
		if impact > 14.0 and other is StaticBody3D:
			var world2 := get_tree().get_first_node_in_group("level")
			if world2:
				world2.damage_facade(hit.get_position(), 3.0, impact / 18.0)
		if impact > 12.0:
			vel *= 0.2                       # head-on: stop hard
		else:
			vel = (vel - n * vel.dot(n)) * 0.92   # glance: slide along the wall
			move_and_collide(hit.get_remainder().slide(n))
		speed = vel.dot(forward())
	global_position.y = 0.05
	_update_offroad()
	_body_roll(yaw_rate, (v_f - _last_vf) / maxf(delta, 0.001), delta)
	_last_vf = v_f
	_skids(v_s, handbrake, delta)
	_driving_camera(st)

	# Anything breakable you plough into at speed takes the hit.
	if absf(speed) > 7.0:
		var nose2 := global_position + forward() * signf(speed) * length * 0.5
		var now := Time.get_ticks_msec()
		for n in get_tree().get_nodes_in_group("damageable"):
			var d: Damageable = n
			if d.dead or d.is_facade or d.get_parent() == self or d.get_parent().is_in_group("pedestrians"):
				continue
			var flat := Vector2(d.global_position.x - nose2.x, d.global_position.z - nose2.z).length()
			if flat < 1.8 + d.radius * 0.5 and now - int(d.get_meta("rammed", 0)) > 500:
				d.set_meta("rammed", now)
				d.last_hit = nose2
				d.take(absf(speed) * 6.0, "vehicle", global_position)
	# Street furniture goes flying.
	if absf(speed) > 4.0:
		var front := global_position + forward() * signf(speed) * length * 0.5
		for prop in get_tree().get_nodes_in_group("street_props"):
			if not prop.broken and prop.global_position.distance_to(front) < 1.6:
				prop.dmg.take(999.0, "vehicle", global_position)
				vel *= 0.85
	# People dive out of the way, or don't make it.
	if absf(speed) > 5.0:
		var nose := global_position + forward() * signf(speed) * length * 0.5
		for ped in get_tree().get_nodes_in_group("pedestrians"):
			var d: float = ped.global_position.distance_to(nose)
			if d < 1.4 and not ped.is_down():
				ped._dmg.take(absf(speed) * 3.0, "vehicle", global_position)
				var session := Session.of(self)
				if session:
					session.add_heat(0.6)
					session.add_chaos(8)
			elif d < 6.0:
				ped.panic_from(global_position, 8.0)


## Handling numbers for this vehicle.
func stats() -> Dictionary:
	return VehicleStats.of(["car", "cab", "bus"][kind])


# --- boost --------------------------------------------------------------------------

const BOOST_TIME := 2.0
const BOOST_RECHARGE := 6.0
var _boost_left := 0.0
var _boost_cooldown := 0.0
var _boost_flame: CPUParticles3D


func boosting() -> bool:
	return _boost_left > 0.0


## 0..1: how ready the boost is (for the HUD bar).
func boost_charge() -> float:
	if _boost_left > 0.0:
		return _boost_left / BOOST_TIME
	return 1.0 - _boost_cooldown / BOOST_RECHARGE


func _update_boost(delta: float, wants: bool) -> void:
	if _boost_left > 0.0:
		_boost_left -= delta
		if _boost_left <= 0.0:
			_boost_cooldown = BOOST_RECHARGE
	elif _boost_cooldown > 0.0:
		_boost_cooldown -= delta
	elif wants:
		_boost_left = BOOST_TIME
	if _boost_flame == null and boosting():
		_boost_flame = Fx.plume(self, Vector3(0, 0.6, length * 0.5 + 0.3), true)
	if _boost_flame:
		_boost_flame.emitting = boosting()


# --- feel: body roll, skids, kerbs, camera --------------------------------------------

var vel := Vector3.ZERO
var _grip_now := 7.0
var _last_vf := 0.0
var _offroad := false
var _drift_time := 0.0
var _skid_cooldown := 0.0


## Visual only: lean the body into corners and pitch it under braking.
func _body_roll(yaw_rate: float, accel: float, delta: float) -> void:
	var body := get_node_or_null("Body") as Node3D
	if body == null:
		return
	var roll := clampf(-yaw_rate * absf(speed) * 0.012, -0.1, 0.1)
	var pitch := clampf(accel * 0.004, -0.07, 0.07)
	var t := 1.0 - exp(-8.0 * delta)
	body.rotation.z = lerpf(body.rotation.z, roll, t)
	body.rotation.x = lerpf(body.rotation.x, pitch, t)


## Kerbs and pavements: off the road surface you're slower, with a bump.
var offroad_check := true    # tests switch this off to measure raw handling


func _update_offroad() -> void:
	if not offroad_check:
		_offroad = false
		return
	var world := get_tree().get_first_node_in_group("level")
	if world == null:
		return
	var was := _offroad
	_offroad = not world.map.on_road(global_position, 0.3)
	if _offroad != was and absf(speed) > 4.0:
		vel *= 0.85
		var body := get_node_or_null("Body") as Node3D
		if body:
			var tw := create_tween()
			tw.tween_property(body, "position:y", 0.15, 0.06)
			tw.tween_property(body, "position:y", 0.0, 0.12)
		world.camera_rig.shake(0.15)




## Skid marks while sliding, and chaos points for a long drift.
func _skids(v_s: float, handbrake: bool, delta: float) -> void:
	var sliding := absf(v_s) > 2.5 or (handbrake and absf(speed) > 5.0)
	if sliding:
		_drift_time += delta
		_skid_cooldown -= delta
		if _skid_cooldown <= 0.0:
			_skid_cooldown = 0.05
			var marks := SkidMarks.of(get_tree())
			if marks:
				for x in [-0.8, 0.8]:
					marks.drop(global_transform * Vector3(x, 0, length * 0.33), rotation.y)
	elif _drift_time > 0.0:
		if _drift_time > 1.5:
			var session := Session.of(self)
			if session:
				var pts := int(_drift_time * 5.0)
				session.add_chaos(pts)
				session.say("DRIFT +%d" % pts)
		_drift_time = 0.0


## Driving camera: look ahead along your velocity, zoom out with speed.
func _driving_camera(st: Dictionary) -> void:
	var world := get_tree().get_first_node_in_group("level")
	if world == null:
		return
	var rig: IsoCameraRig = world.camera_rig
	var sp := vel.length()
	rig.look_offset = vel.normalized() * clampf(sp * 0.6, 0.0, 14.0) if sp > 0.5 else Vector3.ZERO
	rig.target_zoom = st.cam_zoom * (1.0 + 0.35 * clampf(sp / st.top_speed, 0.0, 1.0))


func _face_along_lane() -> void:
	var ahead := agent.test_move_along_lane(1.5)
	if not ahead.is_equal_approx(global_position):
		look_at(Vector3(ahead.x, global_position.y, ahead.z), Vector3.UP)


func _crash(other: Node3D) -> void:
	speed = 0.0
	set_mode(Mode.STALLED, 8.0)
	if other.has_method("set_mode"):
		other.speed = 0.0
		other.set_mode(Mode.STALLED, 8.0)
	_puff_smoke()
	var session := Session.of(self)
	if session:
		session.add_chaos(25)
		session.add_heat(0.8)
		session.say("CRASH! traffic piling up")
	for ped in get_tree().get_nodes_in_group("spookable"):
		ped.panic_from(global_position, 18.0)


func _puff_smoke() -> void:
	if _smoke == null:
		_smoke = CPUParticles3D.new()
		_smoke.emitting = false
		_smoke.one_shot = true
		_smoke.amount = 14
		_smoke.lifetime = 1.6
		_smoke.explosiveness = 0.8
		_smoke.mesh = StyleKit.box_mesh(Vector3(0.5, 0.5, 0.5), Color("9a94a8"))
		_smoke.direction = Vector3.UP
		_smoke.spread = 40.0
		_smoke.initial_velocity_min = 2.0
		_smoke.initial_velocity_max = 4.0
		_smoke.gravity = Vector3(0, 1.0, 0)
		_smoke.scale_amount_min = 0.6
		_smoke.scale_amount_max = 1.4
		_smoke.position = Vector3(0, 1.5, -length * 0.5)
		add_child(_smoke)
	_smoke.restart()


## First car whose tail is within reach of our nose, or null.
func _car_touching_ahead() -> Node3D:
	var fwd := forward()
	for node in get_tree().get_nodes_in_group("cars"):
		if node == self:
			continue
		var other := node as Node3D
		var v := other.global_position - global_position
		var along := v.dot(fwd)
		if along > 0.0 and (v - fwd * along).length() < 2.0 \
				and along - length * 0.5 - other.get("length") * 0.5 < 0.6:
			return other
	return null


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
		if (v - fwd * along).length() > 2.0:
			continue
		var other_half := 0.5
		if other.has_method("forward"):
			other_half = other.get("length") * 0.5
		best = minf(best, along - nose - other_half)
	for node in get_tree().get_nodes_in_group("stop_lines"):
		best = minf(best, node.blocking_distance(pos, fwd) - nose)
	return best


func _set_hazards(on: bool) -> void:
	for lamp in _hazards:
		if on:
			StyleKit.recolor(lamp, HAZARD, Color("ffb020"), 1.0)
		else:
			StyleKit.recolor(lamp, HAZARD, Color("ffb020").darkened(0.6))
