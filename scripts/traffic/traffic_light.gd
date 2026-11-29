extends Node3D
## Pedestrian-crossing traffic light. Hacks: force this one red, or jam
## every crossing light in the area at once.

enum LightState { GREEN, AMBER, RED }

const LAMP := Vector3(0.5, 0.5, 0.12)
const BEACON := Vector3(0.55, 0.55, 0.55)

@export var red_duration := 8.0
@export var amber_duration := 1.2

## Set by the level builder: where cars stop, and which way they travel.
var stop_point := Vector3.ZERO
var stop_dir := Vector3.FORWARD
var road_half_width := 5.0

var state := LightState.GREEN
var _timer := 0.0
var _lamps := {}       # "red"/"amber"/"green" -> [MeshInstance3D]
var _beacon: MeshInstance3D
var hackable: Hackable


func _ready() -> void:
	add_to_group("stop_lines")
	var body := StyleKit.Builder.new()
	body.box(Transform3D(Basis(), Vector3(0, 2.1, 0)), Vector3(0.3, 4.2, 0.3), StyleKit.color("pole"))
	body.box(Transform3D(Basis(), Vector3(0, 4.6, 0)), Vector3(0.7, 1.9, 0.6), StyleKit.color("ink"))
	body.flush_to(self, "Body")
	for i in 3:
		var key: String = ["red", "amber", "green"][i]
		_lamps[key] = []
		# Lamps on both faces so the light reads from any camera angle.
		for side in [-1.0, 1.0]:
			var lamp := StyleKit.box(LAMP, Color("222222"))
			lamp.position = Vector3(0, 5.2 - i * 0.6, 0.32 * side)
			add_child(lamp)
			_lamps[key].append(lamp)
	# Status cube on top: the colour you see from above.
	_beacon = StyleKit.box(BEACON, Color("222222"))
	_beacon.position = Vector3(0, 5.85, 0)
	add_child(_beacon)

	var dmg := Damageable.new()
	dmg.max_hp = 50.0
	dmg.radius = 0.6
	dmg.position = Vector3(0, 3.0, 0)
	dmg.auto_aim = false
	dmg.immune.assign(["taser", "melee", "emp"])
	dmg.handler = self
	add_child(dmg)

	hackable = Hackable.new()
	hackable.display_name = "Crossing light"
	hackable.cooldown = 0.5
	hackable.handler = self
	hackable.position = Vector3(0, 4.6, 0)
	add_child(hackable)
	_refresh()


func hack_actions() -> Array:
	if state != LightState.GREEN:
		return [Hackable.action("release", "Release light")]
	return [
		Hackable.action("red", "Force red", 0.2, 5),
		Hackable.action("jam", "Jam every light", 0.8, 20),
	]


func on_hack(id: String) -> String:
	match id:
		"red":
			force_red(red_duration)
			return "Crossing light forced RED"
		"jam":
			for light in get_tree().get_nodes_in_group("stop_lines"):
				if light.has_method("force_red"):
					light.force_red(red_duration * 1.5)
			return "Every crossing light JAMMED red"
		_:
			set_state(LightState.GREEN)
			return "Crossing light released"


var dead := false


## Knocked down: the light falls over and stops working for good.
func on_destroyed(_kind: String, _from: Vector3) -> void:
	dead = true
	set_state(LightState.GREEN)
	remove_from_group("stop_lines")
	if hackable:
		hackable.queue_free()
		hackable = null
	Fx.sparks(self, Vector3(0, 4.6, 0))
	var tw := create_tween()
	tw.tween_property(self, "rotation:x", 1.35, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)


func force_red(seconds: float) -> void:
	if dead:
		return
	set_state(LightState.RED)
	_timer = seconds


func set_state(new_state: LightState) -> void:
	state = new_state
	_refresh()


func _process(delta: float) -> void:
	if state == LightState.GREEN:
		return
	_timer -= delta
	if state == LightState.RED and _timer <= 0.0:
		set_state(LightState.AMBER)
		_timer = amber_duration
	elif state == LightState.AMBER and _timer <= 0.0:
		set_state(LightState.GREEN)


func _refresh() -> void:
	var lit_key: String = ["green", "amber", "red"][state]
	for key: String in _lamps:
		var tint := StyleKit.color("%s_light" % key)
		for lamp: MeshInstance3D in _lamps[key]:
			if key == lit_key:
				StyleKit.recolor(lamp, LAMP, tint, 1.0)
			else:
				StyleKit.recolor(lamp, LAMP, tint.darkened(0.8))
	StyleKit.recolor(_beacon, BEACON, StyleKit.color("%s_light" % lit_key), 1.0)


## Distance a car at `pos` heading `fwd` may drive before this light stops
## it. INF when the light is green or does not apply to that car.
func blocking_distance(pos: Vector3, fwd: Vector3) -> float:
	if state == LightState.GREEN:
		return INF
	if fwd.dot(stop_dir) < 0.6:
		return INF
	var v := stop_point - pos
	var along := v.dot(fwd)
	if along < -0.5:
		return INF
	var lateral := (v - fwd * along).length()
	if lateral > road_half_width + 1.0:
		return INF
	if state == LightState.AMBER and along < 6.0:
		return INF
	return along
