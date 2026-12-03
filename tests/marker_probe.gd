extends Node
# Prints the global basis of every hideout marker so the facing convention can be checked against
# NN_env_hideout.json (yaw_deg_blender). Waits 3 s so the MCP can read the output, then quits.

func _ready() -> void:
	var root: Node3D = load("res://art/env/NN_env_hideout.glb").instantiate()
	add_child(root)
	for n in root.find_children("*", "Node3D", true, false):
		var nm := String(n.name)
		if nm.begins_with("SPAWN_") or nm.begins_with("WALK_") or nm.begins_with("MIRROR_") or nm.begins_with("CAM_") or nm.begins_with("INTERACT_"):
			var b: Basis = (n as Node3D).global_basis
			print("MARKER %s class=%s x=%s y=%s z=%s euler_deg=%s" % [nm, n.get_class(), b.x.snappedf(0.01), b.y.snappedf(0.01), b.z.snappedf(0.01), (b.get_euler() * 180.0 / PI).snappedf(0.1)])
	await get_tree().create_timer(3.0).timeout
	get_tree().quit()
