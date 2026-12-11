extends Node
# Import test: loads every .glb under res://art, prints one "NNCHECK {json}" line per file, then quits.
# Run with the Godot MCP: run_project(scene = "res://tests/nn_import_check.tscn"), then get_debug_output.

func _ready() -> void:
	var files: Array[String] = []
	_find(files, "res://art")
	for path in files:
		print("NNCHECK " + JSON.stringify(_check(path)))
	print("NNCHECK_DONE %d" % files.size())
	get_tree().quit()


func _find(out: Array[String], dir_path: String) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for f in d.get_files():
		if f.get_extension() == "glb":
			out.append(dir_path.path_join(f))
	for sub in d.get_directories():
		_find(out, dir_path.path_join(sub))


func _check(path: String) -> Dictionary:
	var r := {"file": path}
	var ps: PackedScene = load(path)
	if ps == null:
		r["error"] = "failed to load"
		return r
	var root: Node3D = ps.instantiate()
	add_child(root)
	var classes := {}
	var mats := {}
	var tris := 0
	var aabb := AABB()
	var first := true
	var col_shapes := {}
	var lights := []
	var meta := {}
	var named := {}
	for n in _all(root):
		classes[n.get_class()] = classes.get(n.get_class(), 0) + 1
		var nm := String(n.name)
		if nm.begins_with("SOCKET_") or nm.begins_with("SPAWN_") or nm.begins_with("WALK_") or nm.begins_with("MIRROR_") \
				or nm.begins_with("CAM_") or nm.begins_with("INTERACT_") or nm == "NN_chr_player_head":
			named[nm] = _v(n.global_position)
		var keys: Array = n.get_meta_list()
		if keys.size() > 0 and meta.size() < 6:
			var md := {}
			for k in keys:
				md[k] = str(n.get_meta(k)).left(80)
			meta[nm] = md
		if n is MeshInstance3D and n.mesh:
			var m: Mesh = n.mesh
			var b: AABB = n.global_transform * m.get_aabb()
			aabb = b if first else aabb.merge(b)
			first = false
			for i in m.get_surface_count():
				var arr := m.surface_get_arrays(i)
				var idx = arr[Mesh.ARRAY_INDEX]
				tris += (idx.size() if idx != null else arr[Mesh.ARRAY_VERTEX].size()) / 3
				var mat := m.surface_get_material(i)
				if mat is BaseMaterial3D and not mats.has(mat.resource_name):
					mats[mat.resource_name] = _mat(mat)
				elif mat is ShaderMaterial and not mats.has(mat.resource_name):
					var sm := mat as ShaderMaterial
					var tex: Texture2D = sm.get_shader_parameter("albedo_tex")
					mats[mat.resource_name] = {"shader": sm.shader.resource_path.get_file() if sm.shader else "none",
							"albedo": "%dx%d" % [tex.get_width(), tex.get_height()] if tex else "none",
							"emission": sm.get_shader_parameter("emission_color") != null and sm.get_shader_parameter("emission_color") != Color.BLACK}
		if n is CollisionShape3D and n.shape:
			col_shapes[n.shape.get_class()] = col_shapes.get(n.shape.get_class(), 0) + 1
			if n.shape is BoxShape3D and not col_shapes.has("sample"):
				col_shapes["sample"] = "%s size=%s at=%s" % [nm, _v(n.shape.size), _v(n.global_position)]
		if n is Light3D:
			lights.append({"name": nm, "class": n.get_class(), "energy": snapped(n.light_energy, 0.01),
					"range": snapped(n.omni_range, 0.01) if n is OmniLight3D else -1.0, "color": n.light_color.to_html(false)})
	r["classes"] = classes
	r["tris"] = tris
	r["aabb_pos"] = _v(aabb.position)
	r["aabb_size"] = _v(aabb.size)
	r["materials"] = mats
	r["collision_shapes"] = col_shapes
	r["lights"] = lights
	r["meta_sample"] = meta
	r["named"] = named
	root.queue_free()
	return r


func _mat(m: BaseMaterial3D) -> Dictionary:
	var d := {"filter": m.texture_filter, "cull": m.cull_mode, "emission": m.emission_enabled}
	var t := m.albedo_texture
	if t:
		var img := t.get_image()
		@warning_ignore("incompatible_ternary")
		d["albedo"] = "%s %dx%d mip=%s fmt=%d" % [t.get_class(), t.get_width(), t.get_height(), img.has_mipmaps() if img else "?", img.get_format() if img else -1]
	if m.emission_texture:
		d["emission_tex"] = m.emission_texture.get_class()
	return d


func _all(n: Node) -> Array:
	var out := [n]
	for c in n.get_children():
		out.append_array(_all(c))
	return out


func _v(v: Vector3) -> Array:
	return [snapped(v.x, 0.001), snapped(v.y, 0.001), snapped(v.z, 0.001)]
