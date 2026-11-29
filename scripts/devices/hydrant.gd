extends Node3D
## Fire hydrant by the kerb. Hack: burst the main. Water sprays across the
## road, traffic stops before it and people scatter.

const BURST_TIME := 10.0

## Set by the level builder: direction from the kerb into the road.
var road_dir := Vector3.FORWARD
var _jet: CPUParticles3D
var _left := 0.0


func _ready() -> void:
	add_to_group("stop_lines")
	var b := StyleKit.Builder.new()
	b.box(Transform3D(Basis(), Vector3(0, 0.45, 0)), Vector3(0.45, 0.9, 0.45), Color("e63946"))
	b.box(Transform3D(Basis(), Vector3(0, 0.95, 0)), Vector3(0.3, 0.2, 0.3), Color("b71c1c"))
	b.box(Transform3D(Basis(), Vector3(0, 0.55, 0)), Vector3(0.75, 0.15, 0.15), Color("b71c1c"))
	b.flush_to(self, "Body")
	var dmg := Damageable.new()
	dmg.max_hp = 25.0
	dmg.radius = 0.5
	dmg.position = Vector3(0, 0.6, 0)
	dmg.immune.assign(["taser", "emp"])
	dmg.handler = self
	add_child(dmg)

	var hackable := Hackable.new()
	hackable.display_name = "Fire hydrant"
	hackable.cooldown = 2.0
	hackable.handler = self
	hackable.position = Vector3(0, 1.0, 0)
	add_child(hackable)


func can_hack() -> bool:
	return _left <= 0.0


func hack_actions() -> Array:
	return [Hackable.action("burst", "Burst the main", 0.4, 15)]


func on_hack(_id: String) -> String:
	_left = BURST_TIME
	if _jet == null:
		_jet = Fx.water_jet(self, Vector3(0, 0.9, 0), road_dir)
	_jet.emitting = true
	for ped in get_tree().get_nodes_in_group("pedestrians"):
		ped.panic_from(global_position, 10.0)
	return "Hydrant BURST: street flooded"


func on_destroyed(_kind: String, _from: Vector3) -> void:
	on_hack("burst")
	_left = 30.0


func _process(delta: float) -> void:
	if _left > 0.0:
		_left -= delta
		if _left <= 0.0 and _jet:
			_jet.emitting = false


## Cars treat a bursting hydrant like a red light: stop before the spray.
func blocking_distance(pos: Vector3, fwd: Vector3) -> float:
	if _left <= 0.0:
		return INF
	var spray := global_position + road_dir * 4.0
	var v := spray - pos
	var along := v.dot(fwd)
	if along < 0.0:
		return INF
	if (v - fwd * along).length() > 6.0:
		return INF
	return maxf(0.0, along - 3.0)
