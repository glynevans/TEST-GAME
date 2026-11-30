class_name StreetMap
extends RefCounted
## The real streets round N7 0HR (Camden Road / York Way / Hilldrop
## Crescent), from OpenStreetMap via tools/osm_to_map.py.
## Map data (c) OpenStreetMap contributors, ODbL.
##
## Gives the level:
##   roads      every street as a StreetPath (centre line, width, name)
##   lanes      a directed lane network for traffic (drive on the left),
##              joined at junctions; LaneFollower drives along it
##   pavements  the paths pedestrians walk (road centre line + side offset)
##   buildings  oriented footprints whose local -Z faces the street

const DEFAULT_PATH := "res://data/n7_map.json"
## Pedestrians walk this far beyond the road edge.
const PAVEMENT_WALK := 1.6
const DISTRICT := "CAMDEN, LONDON N7"

## A polyline you can sample by distance.
class StreetPath:
	extends RefCounted
	var pts := PackedVector3Array()
	var cum := PackedFloat32Array()
	var length := 0.0
	var name := ""
	var kind := ""
	var width := 7.0

	func _init(points := PackedVector3Array()) -> void:
		set_points(points)

	func set_points(points: PackedVector3Array) -> void:
		pts = points
		cum.resize(pts.size())
		var t := 0.0
		for i in pts.size():
			if i > 0:
				t += pts[i].distance_to(pts[i - 1])
			cum[i] = t
		length = t

	func _seg(s: float) -> int:
		var lo := 0
		var hi := pts.size() - 2
		while lo < hi:
			var mid := (lo + hi + 1) >> 1
			if cum[mid] <= s:
				lo = mid
			else:
				hi = mid - 1
		return maxi(lo, 0)

	## Position and travel direction at distance `s`.
	func sample(s: float) -> Array[Vector3]:
		if pts.size() < 2:
			return [pts[0] if pts.size() > 0 else Vector3.ZERO, Vector3.FORWARD]
		s = clampf(s, 0.0, length)
		var i := _seg(s)
		var a := pts[i]
		var b := pts[i + 1]
		var seg_len := cum[i + 1] - cum[i]
		var t := 0.0 if seg_len <= 0.0001 else (s - cum[i]) / seg_len
		var tan := (b - a).normalized() if seg_len > 0.0001 else Vector3.FORWARD
		return [a.lerp(b, t), tan]

	## Sideways from the centre line: +side is the left of travel.
	func offset(s: float, side: float) -> Vector3:
		var smp := sample(s)
		return smp[0] + Vector3.UP.cross(smp[1]).normalized() * side

	## [s, signed side, distance] of the closest point to `p`.
	func nearest(p: Vector3) -> Vector3:
		var best := Vector3(0, 0, INF)
		for i in pts.size() - 1:
			var a := pts[i]
			var b := pts[i + 1]
			var ab := b - a
			ab.y = 0.0
			var L := ab.length_squared()
			var ap := p - a
			ap.y = 0.0
			var t := 0.0 if L < 0.0001 else clampf(ap.dot(ab) / L, 0.0, 1.0)
			var q := a + ab * t
			var d := Vector2(p.x - q.x, p.z - q.z).length()
			if d < best.z:
				var tan := ab.normalized() if L > 0.0001 else Vector3.FORWARD
				var side := (p - q).dot(Vector3.UP.cross(tan))
				best = Vector3(cum[i] + sqrt(L) * t, side, d)
		return best

	## The stretch between s0 and s1 as a new path.
	func sub(s0: float, s1: float) -> PackedVector3Array:
		var out := PackedVector3Array()
		out.append(sample(s0)[0])
		for i in pts.size():
			if cum[i] > s0 + 0.01 and cum[i] < s1 - 0.01:
				out.append(pts[i])
		out.append(sample(s1)[0])
		return out


## One direction of travel along a stretch of road between junctions.
class Lane:
	extends RefCounted
	var path: StreetPath
	var from_node := ""
	var to_node := ""
	var twin: Lane                    # the opposite direction, if any
	var next: Array = []              # lanes you can turn into at to_node
	var road: StreetPath
	var width := 7.0


var roads: Array[StreetPath] = []
var lanes: Array[Lane] = []
var buildings: Array = []             # raw dictionaries from the map file
var areas: Array = []
var junctions := {}                   # node key -> {pos, degree, width}
var half := 150.0
var attribution := ""


static func load_default() -> StreetMap:
	var m := StreetMap.new()
	m.load_file(DEFAULT_PATH)
	return m


func load_file(path: String) -> void:
	var text := FileAccess.get_file_as_string(path)
	var data: Dictionary = JSON.parse_string(text)
	half = data.get("half", 150.0)
	attribution = data.get("attribution", "")
	buildings = data.buildings
	areas = data.areas
	var raw_roads: Array = data.roads
	for r: Dictionary in raw_roads:
		var pts := PackedVector3Array()
		for p: Array in r.pts:
			pts.append(Vector3(p[0], 0.0, p[1]))
		var sp := StreetPath.new(pts)
		sp.name = r.name
		sp.kind = r.kind
		sp.width = r.width
		sp.set_meta("oneway", r.oneway)
		sp.set_meta("ids", r.ids)
		roads.append(sp)
	_build_lanes()


# --- the lane network -----------------------------------------------------------

func _build_lanes() -> void:
	# A junction is any OSM node shared by two or more roads (or used twice).
	var uses := {}
	for r in roads:
		for id in r.get_meta("ids"):
			if int(id) != 0:
				uses[int(id)] = uses.get(int(id), 0) + 1
	var edges := []     # [road, i0, i1, key0, key1]
	var edge_count := 0
	for r in roads:
		var ids: Array = r.get_meta("ids")
		var start := 0
		for i in range(1, ids.size()):
			var id := int(ids[i])
			if i == ids.size() - 1 or (id != 0 and uses.get(id, 0) >= 2):
				edges.append([r, start, i, _key(ids[start], r, start, edge_count), _key(ids[i], r, i, edge_count)])
				edge_count += 1
				start = i
	for e: Array in edges:
		var r: StreetPath = e[0]
		for k in [e[3], e[4]]:
			if not junctions.has(k):
				var idx: int = e[1] if k == e[3] else e[2]
				junctions[k] = {"pos": r.pts[idx], "degree": 0, "width": 0.0}
			junctions[k].degree += 1
			junctions[k].width = maxf(junctions[k].width, r.width)
	for e: Array in edges:
		var r: StreetPath = e[0]
		var pts := PackedVector3Array()
		for i in range(e[1], e[2] + 1):
			pts.append(r.pts[i])
		if r.get_meta("oneway"):
			lanes.append(_make_lane(r, pts, e[3], e[4], 0.0))
		else:
			var fwd := _make_lane(r, pts, e[3], e[4], r.width * 0.25)
			var rev_pts := pts.duplicate()
			rev_pts.reverse()
			var back := _make_lane(r, rev_pts, e[4], e[3], r.width * 0.25)
			fwd.twin = back
			back.twin = fwd
			lanes.append(fwd)
			lanes.append(back)
	var starting := {}
	for lane in lanes:
		if not starting.has(lane.from_node):
			starting[lane.from_node] = []
		starting[lane.from_node].append(lane)
	for lane in lanes:
		var options: Array = starting.get(lane.to_node, [])
		for other: Lane in options:
			if other != lane.twin:
				lane.next.append(other)
		if lane.next.is_empty() and lane.twin:
			lane.next.append(lane.twin)       # dead end / map edge: turn round
	# One-way streets that run off the map: loop round to the nearest lane
	# heading back in.
	for lane in lanes:
		if not lane.next.is_empty():
			continue
		var end := lane.path.sample(lane.path.length)[0]
		var best: Lane = null
		var best_d := INF
		for other in lanes:
			if other == lane:
				continue
			var d := other.path.sample(0.0)[0].distance_to(end)
			if d < best_d:
				best_d = d
				best = other
		if best:
			lane.next.append(best)
	lanes = lanes.filter(func(l: Lane) -> bool: return l.path.length > 0.5)


## Junction key: the OSM node id, or a unique one for map-edge cut points.
func _key(id, r: StreetPath, idx: int, edge: int) -> String:
	if int(id) != 0:
		return str(int(id))
	return "edge_%d_%d_%d" % [roads.find(r), idx, edge]


func _make_lane(r: StreetPath, pts: PackedVector3Array, a: String, b: String, left: float) -> Lane:
	var shifted := PackedVector3Array()
	for i in pts.size():
		var t := Vector3.ZERO
		if i > 0:
			t += (pts[i] - pts[i - 1]).normalized()
		if i < pts.size() - 1:
			t += (pts[i + 1] - pts[i]).normalized()
		t = t.normalized() if t.length() > 0.001 else Vector3.FORWARD
		shifted.append(pts[i] + Vector3.UP.cross(t).normalized() * left)
	var full := StreetPath.new(shifted)
	# Stop short of the junction box so turns can curve through it.
	var trim0 := _trim(a)
	var trim1 := _trim(b)
	if trim0 + trim1 > full.length - 1.0:
		trim0 = 0.0
		trim1 = 0.0
	var lane := Lane.new()
	lane.path = StreetPath.new(full.sub(trim0, full.length - trim1))
	lane.path.name = r.name
	lane.path.width = r.width
	lane.from_node = a
	lane.to_node = b
	lane.road = r
	lane.width = r.width
	return lane


func _trim(node: String) -> float:
	var j: Dictionary = junctions.get(node, {})
	if j.is_empty() or j.degree < 3:
		return 0.0
	return j.width * 0.5 + 1.0


## Break the lane links (they point at each other) so the map can be freed.
func release() -> void:
	for lane in lanes:
		lane.next.clear()
		lane.twin = null
	lanes.clear()


func nearest_lane(p: Vector3) -> Array:
	var best: Lane = null
	var best_v := Vector3(0, 0, INF)
	for lane in lanes:
		var v := lane.path.nearest(p)
		if v.z < best_v.z:
			best_v = v
			best = lane
	return [best, best_v]


# --- queries ---------------------------------------------------------------------

## [road, s, signed side, distance] for the road centre line nearest `p`.
func nearest_road(p: Vector3, named_only := false) -> Array:
	var best: StreetPath = null
	var best_v := Vector3(0, 0, INF)
	for r in roads:
		if named_only and r.name == "":
			continue
		var v := r.nearest(p)
		if v.z < best_v.z:
			best_v = v
			best = r
	return [best, best_v.x, best_v.y, best_v.z]


## True if `p` is on a carriageway (within `margin` of any road's edge).
func on_road(p: Vector3, margin := 0.0) -> bool:
	for r in roads:
		if r.nearest(p).z < r.width * 0.5 + margin:
			return true
	return false


## [street, district] for the HUD.
func place_name(p: Vector3) -> Array:
	var hit := nearest_road(p, true)
	if hit[0] == null or hit[3] > 40.0:
		return ["", DISTRICT]
	return [(hit[0] as StreetPath).name.to_upper(), DISTRICT]


## Roads people walk beside (not slip roads).
func walk_roads() -> Array[StreetPath]:
	var out: Array[StreetPath] = []
	for r in roads:
		if r.kind != "primary_link" and r.length > 20.0:
			out.append(r)
	return out
