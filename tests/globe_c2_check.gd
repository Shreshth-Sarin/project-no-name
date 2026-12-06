extends Node
# Globe C2 check: loads NN_ui_globe_c2.glb at runtime (GLTFDocument, so it works before the editor has imported it), builds sun / moon /
# environment, attaches scripts/ui/globe/globe_c2.gd, then saves:
#   tests/_out/globe_c2/still_americas.png, still_usa_spot.png, still_night.png, spin_NN.png (a flick + reverse flick for the GIF)
# and prints GLOBECHECK lines (vertex colour encoding, node counts, timing). Run: run_project(scene = "res://tests/globe_c2_check.tscn").

const SUN_DIR := Vector3(-0.62, 0.62, 0.48)
const OUT := "res://tests/_out/globe_c2/"

var ctl
var cam: Camera3D


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(960, 600)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.01, 0.013, 0.03)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.28, 0.34, 0.5)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	e.glow_hdr_threshold = 0.9
	e.glow_intensity = 0.6
	env.environment = e
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.88, 0.7)
	sun.light_energy = 1.7
	sun.shadow_enabled = true
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -SUN_DIR, Vector3.UP)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.5, 0.6, 1.0)
	moon.light_energy = 0.18
	add_child(moon)
	moon.look_at_from_position(Vector3.ZERO, Vector3(-0.7, 0.4, 0.45), Vector3.UP)
	cam = Camera3D.new()
	cam.fov = 26.0
	cam.position = Vector3(0, 0, 4.8)
	add_child(cam)
	cam.make_current()

	var t0 := Time.get_ticks_msec()
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	var err := doc.append_from_file("res://art/ui/NN_ui_globe_c2.glb", st)
	if err != OK:
		print("GLOBECHECK error loading glb %d" % err)
		get_tree().quit()
		return
	var globe: Node3D = doc.generate_scene(st)
	print("GLOBECHECK glb_load_ms=%d" % (Time.get_ticks_msec() - t0))
	ctl = load("res://scripts/ui/globe/globe_c2.gd").new()
	add_child(ctl)
	ctl.add_child(globe)
	ctl.attach(globe)
	ctl.set_sun(sun)
	_check_colors(globe)
	print("GLOBECHECK clouds=%d countries=%s water=%s spin=%s pivot=%s" % [ctl.clouds.size(), ctl.country_mats.keys(), ctl.water_mat != null, ctl.spin != null, ctl.cloud_pivot != null])

	ctl.set_progress("usa", 3.0)
	ctl.face(-92.0, 24.0)
	await _frames(40)
	_shot("still_americas")
	ctl.face(-97.0, 38.0)
	ctl.select_country("usa")
	await get_tree().create_timer(0.8).timeout
	_shot("still_usa_spot")
	ctl.select_country("usa", false)
	ctl.face(150.0, 15.0)
	await get_tree().create_timer(0.6).timeout
	_shot("still_night")
	# spin physics: a hard flick to the right, then a flick back before it settles
	ctl.face(-60.0, 20.0)
	await _frames(10)
	ctl.flick(Vector2(700, 60))
	var n := 0
	for i in 60:
		if i == 26:
			ctl.flick(Vector2(-650, -40))
		await _frames(2)
		_shot("spin_%02d" % n)
		n += 1
	print("GLOBECHECK spin_frames=%d fps=%d" % [n, Engine.get_frames_per_second()])
	print("GLOBECHECK_DONE")
	get_tree().quit()


func _check_colors(globe: Node3D) -> void:
	var land: MeshInstance3D = globe.find_child("NN_ui_globe_c2_land", true, false)
	if land == null:
		print("GLOBECHECK no land mesh")
		return
	var arr := land.mesh.surface_get_arrays(0)
	var cols: PackedColorArray = arr[Mesh.ARRAY_COLOR]
	var uvs: PackedVector2Array = arr[Mesh.ARRAY_TEX_UV]
	var lin_ok := 0
	var srgb_ok := 0
	var m: int = mini(cols.size(), 4000)
	for i in m:
		var b := cols[i].b * 255.0
		if abs(b - round(b)) < 0.08: lin_ok += 1
		var bl := Color(cols[i].b, cols[i].b, cols[i].b).srgb_to_linear().b * 255.0
		if abs(bl - round(bl)) < 0.08: srgb_ok += 1
	print("GLOBECHECK verts=%d colors=%d uv=%d linear_ids_ok=%d srgb_ids_ok=%d of %d sample=%s uv0=%s" % [
		land.mesh.surface_get_array_len(0), cols.size(), uvs.size(), lin_ok, srgb_ok, m, str(cols[0]) if cols.size() > 0 else "-", str(uvs[0]) if uvs.size() > 0 else "-"])
	if srgb_ok > lin_ok:
		ctl.set_vertex_color_srgb(true)
		print("GLOBECHECK vertex colours arrive as sRGB -> shader flag on")


func _frames(k: int) -> void:
	for i in k:
		await get_tree().process_frame


func _shot(file: String) -> void:
	get_viewport().get_texture().get_image().save_png(OUT + file + ".png")
