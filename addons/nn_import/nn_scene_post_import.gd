@tool
extends EditorScenePostImportPlugin
# Runs on every scene import (all .glb files in art/), so it survives every re-export from Blender.
#  - texture filter: nearest pixels on every material (the PS2 look); FILTER is the one switch for it.
#  - mipmaps: the atlases are tiny (64-256 px). Without mipmaps, distant surfaces shimmer on a phone screen;
#    nearest-with-mipmaps keeps hard pixels up close. Set USE_MIPMAPS = false to compare.
#  - textures stay lossless (project.godot sets glTF images to "embed as uncompressed"): VRAM compression
#    smears 32 px tiles.
#  - lights: Blender's glTF export writes physical intensity (70 W bulb = 3800 cd) and no range, which Godot reads as
#    energy 3800 and range 4096 m. Rescaled to Godot units (W_PER_ENERGY watts per unit) with a range from the
#    wattage. First pass only: tune per light in the scene that uses the hideout, not here.
#  - colliders: "-colonly" meshes import as triangle-mesh shapes. Ones that are boxes become BoxShape3D
#    (cheaper, and Jolt's character collision is more reliable on boxes).
# Backface culling comes from the .glb (Blender's nn_export.py sets every material one-sided except the cloth pile).
#  - PS2 surface (2026-12-03): every opaque material is then replaced by a ShaderMaterial using
#    res://shaders/ps2/ps2_surface.gdshader (or _double for double-sided), which adds vertex snapping and Lambert
#    lighting. Texture, colour and emission are copied over. Transparent materials stay StandardMaterial3D for now.
#    USE_PS2_SURFACE = false turns this off. Changing this file needs a reimport (select the .glb files → Reimport).

const USE_MIPMAPS := true
const FILTER := BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS if USE_MIPMAPS else BaseMaterial3D.TEXTURE_FILTER_NEAREST
const W_PER_ENERGY := 40.0          # Blender watts per Godot light_energy unit
const RANGE_PER_SQRT_W := 0.8       # omni_range = clamp(sqrt(watts) * this, RANGE_MIN, RANGE_MAX)
const RANGE_MIN := 3.0
const RANGE_MAX := 10.0
const USE_PS2_SURFACE := true
const PS2_SURFACE := "res://shaders/ps2/ps2_surface.gdshader"
const PS2_SURFACE_DOUBLE := "res://shaders/ps2/ps2_surface_double.gdshader"
const TEXTURE_SLOTS := [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_EMISSION, BaseMaterial3D.TEXTURE_ROUGHNESS,
		BaseMaterial3D.TEXTURE_METALLIC, BaseMaterial3D.TEXTURE_NORMAL]

var _materials := {}
var _textures := {}
var _ps2 := {}


func _post_process(scene: Node) -> void:
	_materials.clear()
	_textures.clear()
	_ps2.clear()
	_walk(scene)


func _walk(node: Node) -> void:
	if node is MeshInstance3D and node.mesh:
		for i in node.mesh.get_surface_count():
			var m: Material = node.mesh.surface_get_material(i)
			_fix_material(m)
			node.mesh.surface_set_material(i, _to_ps2(m))
		for i in node.get_surface_override_material_count():
			var m: Material = node.get_surface_override_material(i)
			_fix_material(m)
			node.set_surface_override_material(i, _to_ps2(m))
	elif node is ImporterMeshInstance3D and node.mesh:
		for i in node.mesh.get_surface_count():
			var m: Material = node.mesh.get_surface_material(i)
			_fix_material(m)
			node.mesh.set_surface_material(i, _to_ps2(m))
	elif node is OmniLight3D:
		_fix_light(node)
	elif node is CollisionShape3D and node.shape is ConcavePolygonShape3D:
		_boxify(node)
	for child in node.get_children():
		_walk(child)


func _fix_material(mat: Material) -> void:
	if not (mat is BaseMaterial3D) or _materials.has(mat):
		return
	_materials[mat] = true
	mat.texture_filter = FILTER
	if USE_MIPMAPS:
		for slot in TEXTURE_SLOTS:
			var tex: Texture2D = mat.get_texture(slot)
			if tex:
				mat.set_texture(slot, _with_mipmaps(tex))


## StandardMaterial3D → ShaderMaterial on the PS2 surface shader. Returns the input unchanged when not converting.
func _to_ps2(mat: Material) -> Material:
	if not USE_PS2_SURFACE or not (mat is BaseMaterial3D):
		return mat
	if _ps2.has(mat):
		return _ps2[mat]
	var b := mat as BaseMaterial3D
	var double := b.cull_mode == BaseMaterial3D.CULL_DISABLED
	var shader: Shader = load(PS2_SURFACE_DOUBLE if double else PS2_SURFACE) if ResourceLoader.exists(PS2_SURFACE) else null
	if shader == null or b.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
		_ps2[mat] = mat           # no shader yet, or a transparent surface: keep the standard material
		return mat
	var sm := ShaderMaterial.new()
	sm.resource_name = b.resource_name
	sm.shader = shader
	sm.set_shader_parameter("albedo_color", b.albedo_color)
	sm.set_shader_parameter("albedo_tex", b.albedo_texture)
	sm.set_shader_parameter("use_vertex_color", b.vertex_color_use_as_albedo)
	if b.emission_enabled:
		sm.set_shader_parameter("emission_color", b.emission)
		sm.set_shader_parameter("emission_energy", b.emission_energy_multiplier)
		sm.set_shader_parameter("emission_tex", b.emission_texture)
	_ps2[mat] = sm
	return sm


func _with_mipmaps(tex: Texture2D) -> Texture2D:
	if _textures.has(tex):
		return _textures[tex]
	var out := tex
	var img := tex.get_image()
	if img and not img.has_mipmaps() and not img.is_compressed():
		img = img.duplicate()
		img.generate_mipmaps()
		out = ImageTexture.create_from_image(img)
		out.resource_name = tex.resource_name
	_textures[tex] = out
	return out


func _fix_light(light: OmniLight3D) -> void:
	if light.omni_range < 4000.0:      # already has a real range: not a raw glTF light
		return
	var watts := light.light_energy * 4.0 * PI / 683.0
	light.set_meta("blender_watts", snappedf(watts, 0.1))
	light.light_energy = watts / W_PER_ENERGY
	light.omni_range = clampf(sqrt(watts) * RANGE_PER_SQRT_W, RANGE_MIN, RANGE_MAX)


func _boxify(cs: CollisionShape3D) -> void:
	var faces: PackedVector3Array = (cs.shape as ConcavePolygonShape3D).get_faces()
	if faces.size() != 36:             # 12 triangles = a box
		return
	var box := AABB(faces[0], Vector3.ZERO)
	for v in faces:
		box = box.expand(v)
	var lo := box.position
	var hi := box.end
	for v in faces:                    # every vertex on a corner of its bounds = axis-aligned box
		for a in 3:
			if absf(v[a] - lo[a]) > 0.0005 and absf(v[a] - hi[a]) > 0.0005:
				return
	var shape := BoxShape3D.new()
	shape.size = box.size
	cs.position = cs.transform * box.get_center()
	cs.shape = shape
