extends Node
## Checks the Spar arena for overlapping geometry: any two surfaces lying in the same plane, or within 5 cm of
## each other and parallel, that share area. Those z-fight (flickering dark patches) once PS2 vertex snapping is on.
## Prints every problem and a final count. All arena surfaces are axis-aligned, so each triangle is compared by its
## plane and its 2D bounds.

const NEAR := 0.05


func _ready() -> void:
	var arena: Node = load("res://scenes/levels/spar.tscn").instantiate()
	arena.spawn_partner = false
	add_child(arena)
	await get_tree().process_frame
	var buckets := {}           # "axis" → Array of [plane, sign, Rect2, mesh name]
	var tris := 0
	for mi: MeshInstance3D in arena.find_children("*", "MeshInstance3D", true, false):
		if arena.get_node("Player").is_ancestor_of(mi):
			continue
		var xf := mi.global_transform
		for s in mi.mesh.get_surface_count():
			var a := mi.mesh.surface_get_arrays(s)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
			var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
			var count := idx.size() if idx.size() > 0 else v.size()
			for t in range(0, count, 3):
				var p := []
				for k in 3:
					p.append(xf * v[idx[t + k] if idx.size() > 0 else t + k])
				tris += 1
				var n: Vector3 = (p[1] - p[0]).cross(p[2] - p[0])
				var axis := n.abs().max_axis_index()
				var ua: Array = [[1, 2], [0, 2], [0, 1]][axis]
				var lo := Vector2(minf(minf(p[0][ua[0]], p[1][ua[0]]), p[2][ua[0]]), minf(minf(p[0][ua[1]], p[1][ua[1]]), p[2][ua[1]]))
				var hi := Vector2(maxf(maxf(p[0][ua[0]], p[1][ua[0]]), p[2][ua[0]]), maxf(maxf(p[0][ua[1]], p[1][ua[1]]), p[2][ua[1]]))
				var key := str(axis)
				if not buckets.has(key):
					buckets[key] = {}
				var item := [snappedf(p[0][axis], 0.0001), signf(n[axis]), Rect2(lo, hi - lo), mi.name]
				buckets[key][str(item)] = item       # the two triangles of one cell share bounds → one entry
	var issues := 0
	for key in buckets:
		var items: Array = buckets[key].values()
		items.sort_custom(func(x, y): return x[0] < y[0])
		for i in items.size():
			for j in range(i + 1, items.size()):
				if items[j][0] - items[i][0] > NEAR:
					break
				var r: Rect2 = items[i][2].intersection(items[j][2])
				if r.size.x > 0.001 and r.size.y > 0.001:
					issues += 1
					if issues <= 30:
						print("OVERLAP axis %s: %s %s at %.3f and %s %s at %.3f, shared %s" % [key, items[i][3], items[i][2], items[i][0], items[j][3], items[j][2], items[j][0], r.size])
	print("arena triangles: %d, overlapping surface pairs: %d  %s" % [tris, issues, "OK" if issues == 0 else "FAIL"])
	await get_tree().create_timer(3.0).timeout
	get_tree().quit()
