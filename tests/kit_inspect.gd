extends Node
# Prints the node tree, AABB and materials of a few kit modules to res://tests/_out/kit_inspect.txt.
func _ready() -> void:
	var out := []
	var kit: Node = (load("res://art/env/kit/NN_env_kit_usa.glb") as PackedScene).instantiate()
	for m in ["usa_crate", "usa_crate_stack", "usa_barrel", "usa_streetlight", "usa_wall_lamp", "usa_string_lights_8m"]:
		var n: Node3D = kit.find_child("NN_env_kit_" + m, true, false)
		if n == null:
			out.append("%s: MISSING" % m)
			continue
		out.append("== %s (%s) xf=%s" % [m, n.get_class(), n.transform])
		for c in n.find_children("*", "", true, false):
			@warning_ignore("incompatible_ternary")
			var line := "  %s %s pos=%s" % [n.get_path_to(c), c.get_class(), (c as Node3D).position if c is Node3D else ""]
			if c is MeshInstance3D:
				var mi := c as MeshInstance3D
				line += " aabb=%s mats=" % mi.get_aabb()
				for i in mi.mesh.get_surface_count():
					var mat := mi.get_active_material(i)
					line += "%s;" % (mat.resource_name if mat else "null")
			if c is CollisionShape3D:
				line += " shape=%s" % (c as CollisionShape3D).shape
				if (c as CollisionShape3D).shape is BoxShape3D:
					line += " size=%s" % ((c as CollisionShape3D).shape as BoxShape3D).size
			if c is CollisionObject3D:
				line += " layer=%d" % (c as CollisionObject3D).collision_layer
			out.append(line)
	var f := FileAccess.open("res://tests/_out/kit_inspect.txt", FileAccess.WRITE)
	f.store_string("\n".join(out))
	f.close()
	get_tree().quit()
