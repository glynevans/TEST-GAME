class_name Damageable
extends Node3D
## "This can be shot, hit or blown up." Add as a child of anything; give it
## a handler with any of:
##   func on_damaged(amount: float, kind: String, from: Vector3)
##   func on_destroyed(kind: String, from: Vector3)
## `kind` is the damage type: "bullet", "melee", "taser", "explosion", "emp".
## Hit tests are cheap spheres (no physics bodies needed on small props).

signal destroyed

@export var max_hp := 50.0
@export var radius := 0.6          # hit sphere, centred on this node
## Optional box hit area (half size, in this node's space) instead of the
## sphere, for wide flat things like shopfront glass and doors.
var box_half := Vector3.ZERO
## Damage kinds this ignores (e.g. a lamp doesn't care about a taser).
var immune: Array[String] = []
## Touch auto-aim may pick this (off for walls and street clutter).
var auto_aim := true
## Building facade hit areas (cars ramming them go through damage_facade).
var is_facade := false
## Where it was last hit (bullet end point, or blast centre).
var last_hit := Vector3.ZERO

var hp := 50.0
var handler: Object
var dead := false


func _ready() -> void:
	hp = max_hp
	add_to_group("damageable")


func take(amount: float, kind: String, from: Vector3) -> void:
	if dead or kind in immune:
		return
	if kind not in ["taser", "emp"]:
		hp -= amount
	if handler and handler.has_method("on_damaged"):
		handler.on_damaged(amount, kind, from)
	if hp <= 0.0 and not dead:
		dead = true
		if handler and handler.has_method("on_destroyed"):
			handler.on_destroyed(kind, from)
		destroyed.emit()


func fraction() -> float:
	return clampf(hp / max_hp, 0.0, 1.0)


## Ray vs sphere: distance along the ray to this target, or INF.
func ray_hit(origin: Vector3, dir: Vector3, max_dist: float) -> float:
	if dead:
		return INF
	if box_half != Vector3.ZERO:
		return _box_hit(origin, dir, max_dist)
	var oc := origin - global_position
	var b := oc.dot(dir)
	var c := oc.length_squared() - radius * radius
	var disc := b * b - c
	if disc < 0.0:
		return INF
	var t := -b - sqrt(disc)
	if t < 0.0 or t > max_dist:
		return INF
	return t


func _box_hit(origin: Vector3, dir: Vector3, max_dist: float) -> float:
	var inv := global_transform.affine_inverse()
	var o := inv * origin
	var d := inv.basis * dir
	var t0 := 0.0
	var t1 := max_dist
	for axis in 3:
		if absf(d[axis]) < 0.00001:
			if o[axis] < -box_half[axis] or o[axis] > box_half[axis]:
				return INF
			continue
		var a := (-box_half[axis] - o[axis]) / d[axis]
		var b := (box_half[axis] - o[axis]) / d[axis]
		t0 = maxf(t0, minf(a, b))
		t1 = minf(t1, maxf(a, b))
		if t0 > t1:
			return INF
	return t0


## Damage everything within `r` of `centre`, falling off with distance.
static func blast(tree: SceneTree, centre: Vector3, r: float, damage: float, kind := "explosion") -> void:
	for n in tree.get_nodes_in_group("damageable"):
		var d: Damageable = n
		var dist := d.global_position.distance_to(centre)
		if dist < r + d.radius:
			d.last_hit = centre
			d.take(damage * clampf(1.0 - dist / (r + d.radius), 0.25, 1.0), kind, centre)
