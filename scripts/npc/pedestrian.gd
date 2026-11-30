extends Node3D
## A pedestrian strolling along a street's pavement, turning round at the end. Deliberately simple
## (no navmesh, no physics) so dozens stay cheap in a browser.
## Hacks: skim their phone for cash, or blast a ringtone to make them bolt.

const WALK_SPEED := 1.4
const RUN_SPEED := 5.5

var world: Node          # the level
var path: StreetMap.StreetPath   # the street whose pavement they walk
var s := 0.0             # distance along the street
var side := 8.0          # offset from the road centre line (+ left of travel)
var direction := 1.0
var skimmed := false
var _panic_left := 0.0
var _visual: Node3D
var _alert: Label3D
var _t := 0.0
var _down_left := 0.0      # knocked down: seconds until they get up (INF = stays down)
var _dmg: Damageable


func _ready() -> void:
	add_to_group("pedestrians")
	_t = randf() * 10.0
	_visual = Node3D.new()
	add_child(_visual)
	var top: Color = StyleKit.FACADES[randi() % StyleKit.FACADES.size()]
	var skin: Color = [Color("e0a77f"), Color("8d5524"), Color("c68642"), Color("f1c27d")][randi() % 4]
	var hair: Color = [Color("1a1024"), Color("ff5d8f"), Color("ffd23f"), Color("4cc9f0"), Color("6d4c41")][randi() % 5]
	var b := StyleKit.Builder.new()
	b.box(Transform3D(Basis(), Vector3(0, 0.4, 0)), Vector3(0.5, 0.8, 0.3), Color("2b2d42"))
	b.box(Transform3D(Basis(), Vector3(0, 1.12, 0)), Vector3(0.62, 0.68, 0.38), top)
	b.box(Transform3D(Basis(), Vector3(0, 1.7, 0)), Vector3(0.44, 0.44, 0.44), skin)
	b.box(Transform3D(Basis(), Vector3(0, 1.96, 0.04)), Vector3(0.48, 0.14, 0.48), hair)
	# A phone in hand, glowing: the thing you can hack.
	b.box(Transform3D(Basis(), Vector3(0.28, 1.2, -0.3)), Vector3(0.12, 0.2, 0.04), Color("7ff3ff"), 0.5)
	_visual.add_child(StyleKit.instance(b.commit()))
	_alert = Fx.alert_label("!", StyleKit.color("heat"))
	_alert.position = Vector3(0, 2.5, 0)
	_alert.visible = false
	add_child(_alert)

	_dmg = Damageable.new()
	_dmg.max_hp = 30.0
	_dmg.radius = 0.55
	_dmg.position = Vector3(0, 1.0, 0)
	_dmg.handler = self
	add_child(_dmg)

	var hackable := Hackable.new()
	hackable.display_name = "Pedestrian's phone"
	hackable.cooldown = 1.0
	hackable.handler = self
	hackable.position = Vector3(0, 1.3, 0)
	add_child(hackable)


func hack_actions() -> Array:
	var list := []
	if not skimmed:
		list.append(Hackable.action("skim", "Skim bank app", 0.1, 0))
	list.append(Hackable.action("ringtone", "Blast ringtone", 0.2, 5))
	return list


func on_hack(id: String) -> String:
	if id == "skim":
		skimmed = true
		var amount := randi_range(5, 30)
		var session := Session.of(self)
		if session:
			session.add_money(amount, "phone skim")
		return "Phone skimmed"
	panic_from(global_position - _forward() * 2.0, 99.0)
	return "Ringtone BLAST: they bolt"


func on_damaged(_amount: float, kind: String, from: Vector3) -> void:
	if kind in ["taser", "melee"]:
		knock_down(5.0)
	elif kind in ["explosion", "vehicle"]:
		knock_down(6.0)
	else:
		panic_from(from, 99.0)


## Shot (or blown up) and out of health: down for good. Stylised, no gore.
func on_destroyed(_kind: String, _from: Vector3) -> void:
	knock_down(INF)
	var session := Session.of(self)
	if session:
		session.add_heat(1.5)
	for ped in get_tree().get_nodes_in_group("pedestrians"):
		if ped != self:
			ped.panic_from(global_position, 25.0)


func is_down() -> bool:
	return _down_left > 0.0


## Voxel tumble onto the pavement.
func knock_down(seconds: float) -> void:
	_down_left = seconds
	_alert.visible = false
	var tw := create_tween().set_parallel()
	tw.tween_property(_visual, "rotation:x", -PI * 0.5, 0.25)
	tw.tween_property(_visual, "position:y", 0.25, 0.25)
	if seconds == INF:
		remove_from_group("pedestrians")
		for c in get_children():
			if c is Hackable:
				c.queue_free()
		# Fade out of the world after a while.
		get_tree().create_timer(30.0).timeout.connect(queue_free)


## Run away if `source` is within `radius` metres.
func panic_from(source: Vector3, radius: float) -> void:
	if _down_left > 0.0:
		return
	if source.distance_to(global_position) > radius:
		return
	_panic_left = randf_range(4.0, 6.0)
	var tangent: Vector3 = path.sample(s)[1]
	direction = 1.0 if (global_position - source).dot(tangent) >= 0.0 else -1.0
	_alert.visible = true


func is_panicking() -> bool:
	return _panic_left > 0.0


func _forward() -> Vector3:
	return (path.sample(s)[1] as Vector3) * direction


func _process(delta: float) -> void:
	if world == null or path == null:
		return
	if _down_left > 0.0:
		_down_left -= delta
		if _down_left <= 0.0:
			# Back on their feet, and off they run.
			var tw := create_tween().set_parallel()
			tw.tween_property(_visual, "rotation:x", 0.0, 0.3)
			_dmg.hp = _dmg.max_hp
			panic_from(global_position - _forward(), 99.0)
		return
	var speed := WALK_SPEED
	if _panic_left > 0.0:
		_panic_left -= delta
		speed = RUN_SPEED
		if _panic_left <= 0.0:
			_alert.visible = false
	s += speed * direction * delta
	if s < 0.0 or s > path.length:
		s = clampf(s, 0.0, path.length)
		direction = -direction          # end of the street: turn round
	global_position = path.offset(s, side)
	var fwd := _forward()
	_visual.rotation.y = atan2(-fwd.x, -fwd.z)
	_t += delta * speed * 4.0
	_visual.position.y = absf(sin(_t)) * (0.12 if _panic_left > 0.0 else 0.05)
