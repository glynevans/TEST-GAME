class_name RowMesh
extends StyleKit.Builder
## A Builder that remembers every box it was given, so a row of buildings
## can be rebuilt later: wall craters, broken windows. Each box is tagged
## with the building it belongs to and what it is.

var records: Array = []     # [transform, size, colour, glow, xray, tile, owner, kind] or null if removed
var instance: MeshInstance3D
var craters := 0            # across the whole row (capped)
## Set before boxes for a building are added.
var owner := -1
var kind := "decor"


func box(t: Transform3D, size: Vector3, tint: Color, glow := 0.0, xray := true, tile := 0) -> void:
	records.append([t, size, tint, glow, xray, tile, owner, kind])
	super.box(t, size, tint, glow, xray, tile)


func last_index() -> int:
	return records.size() - 1


func remove(i: int) -> void:
	records[i] = null


## Add a box after the row was built (shows on the next rebuild()).
func add(t: Transform3D, size: Vector3, tint: Color, glow: float, xray: bool, tile: int, who: int, what: String) -> int:
	records.append([t, size, tint, glow, xray, tile, who, what])
	return records.size() - 1


func flush_to(parent: Node, name := "Batch", building := false) -> MeshInstance3D:
	instance = super.flush_to(parent, name, building)
	return instance


## Regenerate the merged mesh from the records still present.
func rebuild() -> void:
	if instance == null:
		return
	var b := StyleKit.Builder.new()
	for r in records:
		if r != null:
			b.box(r[0], r[1], r[2], r[3], r[4], r[5])
	instance.mesh = b.commit() if not b.is_empty() else null


func vertex_count() -> int:
	if instance == null or instance.mesh == null:
		return 0
	return instance.mesh.surface_get_array_len(0)
