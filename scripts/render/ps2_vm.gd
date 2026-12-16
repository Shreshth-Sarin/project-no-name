extends RefCounted
## Dec 14: viewmodel-capable materials for the player's body and held items.
## The PS2 surface shaders' per-instance "ps2_viewmodel" switch now lives only in the *_vm shader variants (see
## ps2_surface.gdshaderinc): an instance uniform reserves a slot in Godot's shader-instance buffer for every mesh
## that uses the shader, and the levels have thousands of meshes, so the buffer overflowed. Call adopt() on anything
## that may be drawn first person before setting the ps2_viewmodel instance parameter on it.

const VM := {
	"res://shaders/ps2/ps2_surface.gdshader": "res://shaders/ps2/ps2_surface_vm.gdshader",
	"res://shaders/ps2/ps2_surface_double.gdshader": "res://shaders/ps2/ps2_surface_double_vm.gdshader",
	"res://shaders/ps2/ps2_surface_smooth.gdshader": "res://shaders/ps2/ps2_surface_smooth_vm.gdshader",
}

static var _copies := {}   # source ShaderMaterial -> its viewmodel copy (shared by every mesh using that material)


## The viewmodel variant of a PS2 surface shader; the shader itself if it already is one; null for anything else.
static func vm_shader(s: Shader) -> Shader:
	if s == null:
		return null
	if VM.values().has(s.resource_path):
		return s
	var p: String = VM.get(s.resource_path, "")
	return load(p) as Shader if p != "" else null


## Switch a material the caller owns (e.g. PlayerBody's own copies) to its viewmodel shader, in place.
static func convert(m: Material) -> void:
	var sm := m as ShaderMaterial
	if sm == null:
		return
	var v := vm_shader(sm.shader)
	if v and v != sm.shader:
		sm.shader = v


## Give every mesh under n (and n itself) viewmodel-capable materials: shared, cached copies of the PS2 materials it
## uses, with the shader swapped. Materials that are not PS2 surfaces are left alone.
static func adopt(n: Node) -> void:
	var list: Array = n.find_children("*", "MeshInstance3D", true, false)
	if n is MeshInstance3D:
		list.append(n)
	for mi: MeshInstance3D in list:
		if mi.material_override is ShaderMaterial:
			mi.material_override = _copy(mi.material_override)
			continue
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src := mi.get_active_material(i) as ShaderMaterial
			if src == null:
				continue
			var c := _copy(src)
			if c != src:
				mi.set_surface_override_material(i, c)


static func _copy(src: ShaderMaterial) -> ShaderMaterial:
	var v := vm_shader(src.shader)
	if v == null or v == src.shader:
		return src
	if not _copies.has(src):
		var c := src.duplicate() as ShaderMaterial
		c.shader = v
		_copies[src] = c
	return _copies[src]
