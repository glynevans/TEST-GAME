class_name LaneFollower
extends Node
## Drives its parent (a car) along the StreetMap lane network. At the end
## of a lane it picks one of the lanes leading on from that junction and
## curves through the junction to it.
## Same calls the cars used with the old road plugin's agent:
## assign_nearest_lane / move_along_lane / test_move_along_lane / unassign_lane.

var current_lane: StreetMap.Lane      # null when not on the network
var _path: StreetMap.StreetPath       # the lane, or a turn through a junction
var _then: StreetMap.Lane             # lane to join after a turn
var _d := 0.0
var rng := RandomNumberGenerator.new()


func _map() -> StreetMap:
	var world := get_tree().get_first_node_in_group("level") if is_inside_tree() else null
	return world.map if world else null


func assign_nearest_lane() -> int:
	var map := _map()
	var owner_node := get_parent() as Node3D
	if map == null or owner_node == null or map.lanes.is_empty():
		return FAILED
	var hit := map.nearest_lane(owner_node.global_position)
	if hit[0] == null:
		return FAILED
	_join(hit[0], (hit[1] as Vector3).x)
	return OK


func assign_lane(lane: StreetMap.Lane, at := 0.0) -> void:
	_join(lane, at)


func _join(lane: StreetMap.Lane, at: float) -> void:
	current_lane = lane
	_path = lane.path
	_then = null
	_d = clampf(at, 0.0, lane.path.length)


func unassign_lane() -> void:
	current_lane = null
	_path = null
	_then = null


## Advance `dist` metres; returns the new position.
func move_along_lane(dist: float) -> Vector3:
	if _path == null:
		return (get_parent() as Node3D).global_position
	_d += dist
	var guard := 0
	while _d > _path.length and guard < 8:
		guard += 1
		_d -= _path.length
		_advance()
	return _path.sample(_d)[0]


## Where `dist` metres further on would be, without moving.
func test_move_along_lane(dist: float) -> Vector3:
	if _path == null:
		return (get_parent() as Node3D).global_position
	var d := _d + dist
	if d <= _path.length:
		return _path.sample(d)[0]
	# Peek into the next stretch: straight on along the end direction.
	var end := _path.sample(_path.length)
	return end[0] + end[1] * (d - _path.length)


func _advance() -> void:
	if _then != null:
		# Finished the turn: onto the chosen lane.
		current_lane = _then
		_path = _then.path
		_then = null
		return
	var lane := current_lane
	if lane == null or lane.next.is_empty():
		_d = minf(_d, 0.0)
		return
	var pick: StreetMap.Lane = lane.next[rng.randi() % lane.next.size()]
	var a := lane.path.sample(lane.path.length)
	var b := pick.path.sample(0.0)
	var gap := a[0].distance_to(b[0])
	if gap < 0.5:
		current_lane = pick
		_path = pick.path
		return
	# A curve through the junction: quadratic Bezier, control point where
	# the two lane directions meet (or midway for a U-turn).
	var ctrl: Vector3 = (a[0] + b[0]) * 0.5
	var denom: float = a[1].x * b[1].z - a[1].z * b[1].x
	if absf(denom) > 0.2:
		var diff: Vector3 = b[0] - a[0]
		var t: float = (diff.x * b[1].z - diff.z * b[1].x) / denom
		if t > 0.0 and t < gap * 2.0:
			ctrl = a[0] + a[1] * t
	elif a[1].dot(b[1]) < -0.5:
		ctrl = (a[0] + b[0]) * 0.5 + a[1] * gap * 0.8
	var pts := PackedVector3Array()
	for i in 9:
		var t := i / 8.0
		pts.append(a[0].lerp(ctrl, t).lerp(ctrl.lerp(b[0], t), t))
	_path = StreetMap.StreetPath.new(pts)
	_then = pick
