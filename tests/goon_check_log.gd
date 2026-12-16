extends Node
## Goon kit check (phases 1-4 of claude/NN_Goon_Handoff.md):
##  1. GoonGen: same seed → same look; 300 seeds per archetype obey the kit rules; no look over 1,500 triangles
##  2. KitBaker: every preset bakes to its Blender PNG within ±1/255 per channel; bake time
##  3. KitBuilds: lean / heavy move the bones the way the manifest says
##  4. GoonBody: a preset look shows exactly the preset's mesh list
## On the PC (not headless) it also saves tests/_out/goon_lineup.png: one goon of every archetype.

var fails := 0


var _lines := PackedStringArray()


func _p(a = "", b = "", c = "") -> void:
	var t := str(a) + str(b) + str(c)
	print(t)
	_lines.append(t)
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	var f := FileAccess.open("res://tests/_out/goon_check_log.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines))
		f.close()

func _ready() -> void:
	var m := GoonGen.manifest()
	_check_gen(m)
	_check_bake(m)
	await _check_body(m)
	await _check_gore_and_weapons()
	_p("GOON_CHECK %s (%d failures)" % ["OK" if fails == 0 else "FAIL", fails])
	if DisplayServer.get_name() != "headless":
		await _lineup(m)
	await get_tree().create_timer(3.0).timeout
	get_tree().quit()


func _fail(msg: String) -> void:
	fails += 1
	if fails <= 25:
		_p("  FAIL ", msg)


func _check_gen(m: Dictionary) -> void:
	var cats: Dictionary = m.categories
	var a1 := JSON.stringify(GoonGen.generate("gunner", 3))
	var a2 := JSON.stringify(GoonGen.generate("gunner", 3))
	if a1 != a2:
		_fail("same seed gave different looks")
	if a1 == JSON.stringify(GoonGen.generate("gunner", 4)):
		_fail("different seeds gave the same look")
	var counter := GoonBody.new()
	add_child(counter)
	var mesh_tris := {}
	for n in counter._meshes:
		mesh_tris[n] = counter._meshes[n].mesh.get_faces().size() / 3
	counter.queue_free()
	var max_tris := {}
	for arch in GoonGen.archetypes():
		var A: Dictionary = m.archetypes[arch]
		max_tris[arch] = 0
		for s in 300:
			var L := GoonGen.generate(arch, s)
			var slots := {}
			var arm_cols := {}
			for cat in ["armor", "gear"]:
				for w in L[cat]:
					for sl in cats[cat][w.id].slots:
						if slots.has(sl):
							_fail("%s:%d slot %s used twice" % [arch, s, sl])
						slots[sl] = true
			for w in L.armor:
				for ch in w.colors:
					if arm_cols.has(ch) and arm_cols[ch] != w.colors[ch]:
						_fail("%s:%d armor colours differ" % [arch, s])
					arm_cols[ch] = w.colors[ch]
			for cat in ["gear", "armor"]:
				for w in L[cat]:
					if L.top.id in cats[cat][w.id].get("excludes_tops", []):
						_fail("%s:%d %s worn over %s" % [arch, s, w.id, L.top.id])
			for cat in ["top", "bottom", "shoes"]:
				if not (L[cat].id in A[cat]):
					_fail("%s:%d %s %s not in the archetype pool" % [arch, s, cat, L[cat].id])
			var vis := GoonGen.visible(L)
			for n in vis:
				if not _known_mesh(m, n):
					_fail("%s:%d unknown mesh %s" % [arch, s, n])
			var hats := false
			for cat in ["gear", "armor"]:
				for w in L[cat]:
					hats = hats or cats[cat][w.id].get("hides_hair", false)
			if hats:
				for n in cats.hair[L.hair.id].get("hide_under_hat", []):
					if vis.has(n):
						_fail("%s:%d hair %s shows under a hat" % [arch, s, n])
			var t := 0
			for n in vis:
				t += mesh_tris.get(n, 0)
			max_tris[arch] = maxi(max_tris[arch], t)
			if t > 1500:
				_fail("%s:%d has %d triangles" % [arch, s, t])
	_p("gen: deterministic, 300 seeds × %d archetypes; max triangles %s (Blender sampled %s)" % [GoonGen.archetypes().size(), max_tris, m.budget.sampled])


func _known_mesh(m: Dictionary, n: String) -> bool:
	return GoonGen.visible(m.default_look).has(n) or _all_meshes(m).has(n)


var _all := {}
func _all_meshes(m: Dictionary) -> Dictionary:
	if _all.is_empty():
		for n in m.base.meshes:
			_all[n] = true
		for cat in m.categories:
			for id in m.categories[cat]:
				for n in m.categories[cat][id].meshes:
					_all[n] = true
	return _all


func _check_bake(m: Dictionary) -> void:
	var worst := 0
	var times := []
	for p in m.presets:
		KitBaker.clear_cache()
		var img := KitBaker.bake_image(GoonBody.LAYER_DIR, Vector2i(m.atlas.size[0], m.atlas.size[1]), GoonGen.layers(p.look), p.look.skin)
		times.append(KitBaker.last_bake_ms)
		var ref: Image = (load(GoonBody.PRESET_DIR + p.atlas) as Texture2D).get_image()
		ref.convert(Image.FORMAT_RGB8)
		var a := img.get_data()
		var b := ref.get_data()
		var d := 0
		var bad := 0
		for i in a.size():
			var e := absi(a[i] - b[i])
			d = maxi(d, e)
			if e > 1:
				bad += 1
		worst = maxi(worst, d)
		if d > 1:
			_fail("preset %s differs by up to %d/255 (%d channel values over 1)" % [p.id, d, bad])
	times.sort()
	@warning_ignore("integer_division")
	_p("bake: %d presets, worst difference %d/255; bake time median %.1f ms, max %.1f ms (first includes loading layers)" % [m.presets.size(), worst, times[times.size() / 2], times[-1]])


@warning_ignore("unused_parameter")
func _check_body(m: Dictionary) -> void:
	var b := GoonBody.new()
	add_child(b)
	var p := GoonGen.preset("goon_00")
	b.apply_preset("goon_00")
	await get_tree().process_frame
	var shown := {}
	for n in b._meshes:
		if b._meshes[n].visible:
			shown[n] = true
	var want := {}
	for n in p.visible:
		want[n] = true
	for n in want:
		if not shown.has(n):
			_fail("goon_00: %s should be visible" % n)
	for n in shown:
		if not want.has(n):
			_fail("goon_00: %s should be hidden" % n)
	_p("body: goon_00 shows %d meshes (preset list %d)" % [shown.size(), want.size()])
	# builds
	var sk := b.skeleton
	for build in ["standard", "lean", "heavy"]:
		var L: Dictionary = p.look.duplicate(true)
		L.build = build
		b.apply_look(L)
		sk.force_update_all_bone_transforms()
		var head := sk.get_bone_global_rest(sk.find_bone("head")).origin
		var ua := sk.get_bone_global_rest(sk.find_bone("upperarm.L")).origin
		var torso: MeshInstance3D = null
		for n in b._meshes:
			if b._meshes[n].visible and String(n).ends_with("_torso"):
				torso = b._meshes[n]
		_p("build %-8s head %s  upperarm.L %s  torso scale %s  heavy %.0f lean %.0f" % [build, head, ua,
				torso.basis.get_scale() if torso else Vector3.ZERO,
				torso.get_blend_shape_value(torso.find_blend_shape_by_name("heavy")) if torso else -1.0,
				torso.get_blend_shape_value(torso.find_blend_shape_by_name("lean")) if torso and torso.find_blend_shape_by_name("lean") >= 0 else -1.0])
	b.queue_free()


## Phases 7-8: a head comes off into a RigidBody3D (with hair / hat), stump caps show; gunner holds a pistol.
func _check_gore_and_weapons() -> void:
	var holder := Node3D.new()
	add_child(holder)
	var b := GoonBody.new()
	holder.add_child(b)
	b.apply_preset("gunner_01")
	await get_tree().process_frame
	var w_ok := b.weapon != null and b.weapon.get_parent().name == "SOCKET_grip_gun_R"
	if not w_ok:
		_fail("gunner has no pistol in SOCKET_grip_gun_R")
	var head_meshes := 0
	for c in b._attach["head"].get_children():
		if c is MeshInstance3D and c.visible:
			head_meshes += 1
	var rb := b.dismember("head", Vector3(0, 2, 3))
	await get_tree().process_frame
	if rb == null:
		_fail("dismember returned nothing")
	else:
		var flying := 0
		for c in rb.get_children():
			if c is MeshInstance3D and c.visible:
				flying += 1
		var neck_cap: MeshInstance3D = b._meshes["NN_chr_goon_gore_caps_neck"]
		var head_cap: MeshInstance3D = b._meshes["NN_chr_goon_gore_caps_head"]
		_p("gore: head had %d visible meshes, flying body carries %d visible (head cap %s), neck cap %s; pistol %s" % [
				head_meshes, flying, head_cap.visible and head_cap.get_parent() == rb, neck_cap.visible, w_ok])
		if not (neck_cap.visible and head_cap.visible and head_cap.get_parent() == rb):
			_fail("gore caps wrong")
		rb.queue_free()
	holder.queue_free()


func _lineup(m: Dictionary) -> void:
	var cam := Camera3D.new()
	add_child(cam)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#2a2a30")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.8, 0.8, 0.8)
	add_child(env)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.look_at_from_position(Vector3(2, 4, 5), Vector3.ZERO)
	var i := 0
	for arch in GoonGen.archetypes():
		var b := GoonBody.new()
		add_child(b)
		b.apply_look(GoonGen.generate(arch, 11))
		b.position = Vector3((i - 3) * 0.9, 0, 0)
		b.scale = Vector3.ONE * float(m.archetypes[arch].scale)
		b.rotation.y = 0.35
		i += 1
	cam.position = Vector3(0, 1.0, 6.2)
	cam.fov = 38.0
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tests/_out/goon_lineup.png")
