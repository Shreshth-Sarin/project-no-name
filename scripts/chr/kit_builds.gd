class_name KitBuilds
extends RefCounted
## Body builds (lean / standard / heavy) for character kits, shared by goons and the player. Port of
## nn_kit_lib.apply_build():
##   - each mesh with an nn_role is scaled by part_scale_xy[role] — Blender (x, y) are Godot (x, z) in the mesh's own
##     axes (kit meshes are exported world-aligned, so this is width and depth, never height);
##   - blend shapes "heavy" / "lean" set from blend_shapes (others 0);
##   - bones in apply_order are rotated about skeleton X around their rest head (bone_rot_x_deg) or offset
##     (bone_offset_godot), parents first, children follow.
## The .glb is exported with its default look applied, so its meshes already carry that build's scale (the goon kit
## ships "lean"): pass that build as export_profile and it is divided out first.
## The bone changes are written into the skeleton's REST pose (per instance), so any posing or IK on top of it works
## relative to the built body — like changing the bind pose of one character in Unreal, not playing an animation.


static func apply(skeleton: Skeleton3D, root: Node, profile: Dictionary, export_profile: Dictionary = {}) -> void:
	_apply_meshes(root, profile, export_profile)
	_apply_bones(skeleton, profile)


static func _apply_meshes(root: Node, profile: Dictionary, export_profile: Dictionary) -> void:
	var scales: Dictionary = profile.get("part_scale_xy", {})
	var exported: Dictionary = export_profile.get("part_scale_xy", {})
	var shapes: Dictionary = profile.get("blend_shapes", {})
	for mi: MeshInstance3D in root.find_children("*", "MeshInstance3D", true, false):
		var role: String = mi.get_meta("extras", {}).get("nn_role", "")
		if role == "":
			continue
		if not mi.has_meta(&"nn_build_rest"):            # neutral (standard) transform, export build divided out
			var e: Array = exported.get(role, [1.0, 1.0])
			mi.set_meta(&"nn_build_rest", Transform3D(mi.basis * Basis.from_scale(Vector3(1.0 / e[0], 1.0, 1.0 / e[1])), mi.position))
		var rest: Transform3D = mi.get_meta(&"nn_build_rest")
		var s: Array = scales.get(role, [1.0, 1.0])
		mi.transform = Transform3D(rest.basis * Basis.from_scale(Vector3(s[0], 1.0, s[1])), rest.origin)
		if mi.mesh:
			for i in mi.mesh.get_blend_shape_count():
				mi.set_blend_shape_value(i, float(shapes.get(String(mi.mesh.get_blend_shape_name(i)), 0.0)))


static func _apply_bones(sk: Skeleton3D, profile: Dictionary) -> void:
	var n := sk.get_bone_count()
	# the kit's own rest pose, kept so builds can be swapped
	if not sk.has_meta(&"nn_rest"):
		var r := []
		for b in n:
			r.append(sk.get_bone_rest(b))
		sk.set_meta(&"nn_rest", r)
	var rest_local: Array = sk.get_meta(&"nn_rest")
	var old_g := []
	for b in n:
		var p := sk.get_bone_parent(b)
		old_g.append(rest_local[b] if p < 0 else old_g[p] * rest_local[b])
	var rot: Dictionary = profile.get("bone_rot_x_deg", {})
	var off: Dictionary = profile.get("bone_offset_godot", {})
	var new_g := []
	for b in n:                                    # bone indices are parent-first
		var p := sk.get_bone_parent(b)
		var dp: Transform3D = Transform3D.IDENTITY if p < 0 else new_g[p] * (old_g[p] as Transform3D).affine_inverse()
		var bn := sk.get_bone_name(b)
		var lm := Transform3D.IDENTITY
		if rot.has(bn):
			var h: Vector3 = (old_g[b] as Transform3D).origin
			lm = Transform3D(Basis.IDENTITY, h) * Transform3D(Basis(Vector3.RIGHT, deg_to_rad(rot[bn])), Vector3.ZERO) \
					* Transform3D(Basis.IDENTITY, -h)
		elif off.has(bn):
			var o: Array = off[bn]
			lm = Transform3D(Basis.IDENTITY, Vector3(o[0], o[1], o[2]))
		new_g.append(dp * lm * old_g[b])
	for b in n:
		var p := sk.get_bone_parent(b)
		var local: Transform3D = new_g[b] if p < 0 else (new_g[p] as Transform3D).affine_inverse() * new_g[b]
		sk.set_bone_rest(b, local)
	sk.reset_bone_poses()
