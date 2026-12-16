extends Node
# Opens each baked level scene the way the editor sees it (level script does nothing: bake_mode) and shoots it
# from above, so we can confirm the scenes hold geometry, props, lights and Logic markers on their own.
# Output: res://tests/_out/level_scenes/ (png + log.txt).
const OUT := "res://tests/_out/level_scenes/"
var _lines := PackedStringArray()


func _p(s: String) -> void:
	print("LVLSCENE ", s)
	_lines.append(s)
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines))


func _count(n: Node, cls: String) -> int:
	var c := 1 if n.is_class(cls) else 0
	for ch in n.get_children():
		c += _count(ch, cls)
	return c


func _bounds(n: Node, ab: Array) -> void:
	if n is VisualInstance3D and n.is_visible_in_tree():
		var b: AABB = n.global_transform * n.get_aabb()
		if b.size.length() < 200.0:
			ab[0] = b if ab[0] == null else ab[0].merge(b)
	for ch in n.get_children():
		_bounds(ch, ab)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var fails := 0
	for i in range(1, 8):
		var path := "res://scenes/levels/usa_L%02d.tscn" % i
		var ps: PackedScene = load(path)
		if ps == null:
			_p("L%02d FAIL cannot load %s" % [i, path]); fails += 1; continue
		var lvl = ps.instantiate()
		lvl.bake_mode = true
		add_child(lvl)
		var logic: Node = lvl.get_node_or_null("Logic")
		var markers := 0
		var groups := []
		if logic:
			for g in logic.get_children():
				groups.append("%s:%d" % [g.name, g.get_child_count()])
				markers += g.get_child_count()
		var geo: Node = lvl.get_node_or_null("Geometry")
		var sc: Node = lvl.get_node_or_null("Scenes")
		var li: Node = lvl.get_node_or_null("Lights")
		var meshes := _count(lvl, "MeshInstance3D")
		var lights := _count(lvl, "Light3D")
		var cols := _count(lvl, "CollisionShape3D")
		_p("L%02d geometry=%d scenes=%d lights_node=%d meshes=%d lights=%d colliders=%d markers=%d %s" % [i,
			geo.get_child_count() if geo else -1, sc.get_child_count() if sc else -1, li.get_child_count() if li else -1,
			meshes, lights, cols, markers, " ".join(groups)])
		if meshes < 100 or markers < 10 or cols < 50:
			_p("L%02d FAIL scene looks empty" % i); fails += 1
		var lo := Vector3(INF, 0, INF)
		var hi := Vector3(-INF, 0, -INF)
		if logic:
			for g in logic.get_children():
				for m in g.get_children():
					var q: Vector3 = m.global_position
					lo = Vector3(minf(lo.x, q.x), 0, minf(lo.z, q.z))
					hi = Vector3(maxf(hi.x, q.x), 0, maxf(hi.z, q.z))
		var envn = lvl.get_node_or_null("Environment")
		if envn and envn.environment:
			var e: Environment = envn.environment.duplicate()
			e.fog_enabled = false
			e.volumetric_fog_enabled = false
			e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
			e.ambient_light_color = Color(0.75, 0.72, 0.8)
			e.ambient_light_energy = 1.2
			envn.environment = e
		var cam := Camera3D.new()
		add_child(cam)
		var c := (lo + hi) * 0.5
		var ext := hi - lo
		var long_z := ext.z >= ext.x
		var r := maxf(ext.x, ext.z) + 6.0
		cam.fov = 50.0
		cam.far = r * 4.0
		var side := Vector3(1, 0, 0) if long_z else Vector3(0, 0, 1)
		cam.position = c + side * r * 0.55 + Vector3.UP * r * 0.6
		cam.look_at(c, Vector3.UP)
		cam.current = true
		for k in 8:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(OUT + "usa_L%02d.png" % i)
		cam.queue_free()
		lvl.queue_free()
		await get_tree().process_frame
	_p("LVLSCENE_DONE fails=%d" % fails)
	get_tree().quit()
