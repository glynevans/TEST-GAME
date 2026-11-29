extends Node3D
## A pedestrian strolling round the block's pavements. Deliberately simple
## (no navmesh, no physics) so dozens stay cheap in a browser.
## Hacks: skim their phone for cash, or blast a ringtone to make them bolt.

const WALK_SPEED := 1.4
const RUN_SPEED := 5.5

var world: Node          # level script: provides loop_offset / loop_sample
var s := 0.0             # distance round the loop
var side := 8.0          # offset from the road centreline (+ outer, - inner)
var direction := 1.0
var skimmed := false
var _panic_left := 0.0
var _visual: Node3D
var _alert: Label3D
var _t := 0.0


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


## Run away if `source` is within `radius` metres.
func panic_from(source: Vector3, radius: float) -> void:
	if source.distance_to(global_position) > radius:
		return
	_panic_left = randf_range(4.0, 6.0)
	var tangent: Vector3 = world.loop_sample(s)[1]
	direction = 1.0 if (global_position - source).dot(tangent) >= 0.0 else -1.0
	_alert.visible = true


func is_panicking() -> bool:
	return _panic_left > 0.0


func _forward() -> Vector3:
	return (world.loop_sample(s)[1] as Vector3) * direction


func _process(delta: float) -> void:
	if world == null:
		return
	var speed := WALK_SPEED
	if _panic_left > 0.0:
		_panic_left -= delta
		speed = RUN_SPEED
		if _panic_left <= 0.0:
			_alert.visible = false
	s += speed * direction * delta
	global_position = world.loop_offset(s, side)
	var fwd := _forward()
	_visual.rotation.y = atan2(-fwd.x, -fwd.z)
	_t += delta * speed * 4.0
	_visual.position.y = absf(sin(_t)) * (0.12 if _panic_left > 0.0 else 0.05)
