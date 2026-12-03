extends Node
# PS2 render check: builds PS2View + SubViewport + hideout in code, renders a few frames, saves two screenshots
# (post on / post off) to res://tests/_out/, prints the render sizes, then quits.
# Run: run_project(scene = "res://tests/ps2_check.tscn"). Scripts are loaded by path so it works before the
# editor has registered the new class_names.

func _ready() -> void:
	var view: Control = load("res://scripts/render/ps2_view.gd").new()
	view.name = "PS2View"
	var sv := SubViewport.new()
	sv.name = "SubViewport"
	view.add_child(sv)
	sv.add_child(load("res://scenes/hideout/hideout.tscn").instantiate())
	add_child(view)
	view.set_grade(Color("#1a0f08"), Color("#fff0d8"), 0.35)   # prototype hideout grade
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	for i in 20:
		await get_tree().process_frame
	print("PS2CHECK window=%s subviewport=%s view_size=%s cam=%s" % [get_window().size, sv.size, view.size, sv.get_camera_3d()])
	var disp: TextureRect = view.get_child(0, true)
	print("PS2CHECK display=%s size=%s tex=%s mat=%s visible=%s" % [disp, disp.size, disp.texture, disp.material, disp.is_visible_in_tree()])
	var simg := sv.get_texture().get_image()
	simg.save_png("res://tests/_out/sub.png")
	print("PS2CHECK sub image %s" % simg.get_size())
	get_viewport().get_texture().get_image().save_png("res://tests/_out/ps2_on.png")
	view.ps2_enabled = false
	for i in 10:
		await get_tree().process_frame
	get_viewport().get_texture().get_image().save_png("res://tests/_out/ps2_off.png")
	print("PS2CHECK off subviewport=%s" % sv.size)
	await get_tree().create_timer(2.0).timeout
	print("PS2CHECK_DONE")
	get_tree().quit()
