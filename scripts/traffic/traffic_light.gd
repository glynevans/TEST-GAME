extends Node3D
## Pedestrian-crossing traffic light. Normally green; hacking it forces red
## for a while, and cars approaching the stop line brake for it.

enum LightState { GREEN, AMBER, RED }

@export var red_duration := 8.0
@export var amber_duration := 1.2

## World-space point on the road centre where cars must stop, and the
## direction traffic travels through it. Set by the level builder.
var stop_point := Vector3.ZERO
var stop_dir := Vector3.FORWARD
var road_half_width := 5.0

var state := LightState.GREEN
var _timer := 0.0
var _lamps := {}
var hackable: Hackable


func _ready() -> void:
	add_to_group("stop_lines")
	var ink := StyleKit.color("ink")
	StyleKit.solid_block(self, Vector3(0.3, 4.2, 0.3), Vector3(0, 2.1, 0), Color("2d2a3e"))
	var head := StyleKit.box(Vector3(0.7, 1.9, 0.6), ink)
	head.position = Vector3(0, 4.6, 0)
	add_child(head)
	var names := ["red", "amber", "green"]
	for i in names.size():
		# Square "voxel" lamps on both faces, so it reads from any camera angle.
		for side in [-1.0, 1.0]:
			var lamp := StyleKit.box(Vector3(0.5, 0.5, 0.12), Color("222222"))
			lamp.position = Vector3(0, 5.2 - i * 0.6, 0.32 * side)
			add_child(lamp)
			if not _lamps.has(names[i]):
				_lamps[names[i]] = []
			_lamps[names[i]].append(lamp)

	# Status cube on top: readable from any isometric angle.
	var beacon := StyleKit.box(Vector3(0.55, 0.55, 0.55), Color("222222"))
	beacon.position = Vector3(0, 5.85, 0)
	add_child(beacon)
	_lamps["beacon"] = [beacon]

	hackable = Hackable.new()
	hackable.display_name = "Traffic light"
	hackable.cooldown = 0.5
	hackable.handler = self
	hackable.position = Vector3(0, 4.6, 0)
	add_child(hackable)
	_refresh()


func hack_label() -> String:
	return "Force red light" if state == LightState.GREEN else "Release light"


func on_hacked() -> String:
	if state == LightState.GREEN:
		set_state(LightState.RED)
		_timer = red_duration
		return "Traffic light forced RED for %ds" % int(red_duration)
	set_state(LightState.GREEN)
	return "Traffic light released"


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
	var on := {
		"red": state == LightState.RED,
		"amber": state == LightState.AMBER,
		"green": state == LightState.GREEN,
	}
	var state_key := "green"
	if state == LightState.RED:
		state_key = "red"
	elif state == LightState.AMBER:
		state_key = "amber"
	for key: String in _lamps:
		var lit: bool = key == "beacon" or on[key]
		var tint: Color = StyleKit.color("%s_light" % (state_key if key == "beacon" else key))
		for lamp: MeshInstance3D in _lamps[key]:
			StyleKit.set_tint(lamp, tint if lit else tint.darkened(0.8))
			StyleKit.set_glow(lamp, tint, 4.0 if lit else 0.0)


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
	# Amber: only stop if there is room to do it comfortably.
	if state == LightState.AMBER and along < 6.0:
		return INF
	return along
