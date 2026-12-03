extends Node
# Main scene check: loads main.tscn, counts PS2 surface materials in the hideout, checks the tuner panel,
# saves a screenshot to res://tests/_out/main.png, then quits. Run: run_project(scene = "res://tests/main_check.tscn").

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	for i in 20:
		await get_tree().process_frame
	var view := main.get_node("PS2View")
	var sv: SubViewport = view.get_node("SubViewport")
	var ps2 := 0
	var other := {}
	for n in main.find_children("*", "MeshInstance3D", true, false):
		var mi := n as MeshInstance3D
		for s in mi.mesh.get_surface_count():
			var m := mi.get_active_material(s)
			if m is ShaderMaterial and m.shader and m.shader.resource_path.contains("ps2_surface"):
				ps2 += 1
			else:
				var k := m.get_class() if m else "none"
				other[k] = other.get(k, 0) + 1
	print("MAINCHECK subviewport=%s ps2_surfaces=%d other=%s snap_global=%s" % [sv.size, ps2, other, ProjectSettings.get_setting("shader_globals/ps2_snap_grid", "missing")])
	var tuner := main.get_node("HUD/ShaderTuner")
	print("MAINCHECK tuner rows=%d" % tuner.get_child(0).get_child(0).get_child_count())
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	get_viewport().get_texture().get_image().save_png("res://tests/_out/main.png")
	await get_tree().create_timer(2.0).timeout
	print("MAINCHECK_DONE")
	get_tree().quit()
