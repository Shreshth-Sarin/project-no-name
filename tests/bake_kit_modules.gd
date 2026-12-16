extends Node
## Kit module bake (Dec 14): saves every module of the env kits (art/env/kit/NN_env_kit_<kit>.glb) as its own scene,
## scenes/kit/<kit>/<module>.tscn, so levels place instances of them (drag one from the FileSystem dock to build).
## Resources inside an imported .glb count as built-in, so a scene that copies a module would embed the kit's atlas,
## materials and meshes (0.5-1.5 MB per module). They are written to shared files first, which the module scenes
## reference: art/env/kit/<kit>/textures/*.res, materials/*.tres (resource names kept: level tinting and lamp
## flicker look them up), meshes/<module>.res.
## Re-run after re-exporting a kit from Blender: the files are rewritten and every level instance updates.
## Run: godot --path . res://tests/bake_kit_modules.tscn     Log: res://tests/_out/bake_kit_modules.txt

const KITS := ["usa", "usa2"]
const PREFIX := "NN_env_kit_"

var _lines := PackedStringArray()


func _p(t: String) -> void:
	print(t)
	_lines.append(t)


func _ready() -> void:
	var total := 0
	for kit in KITS:
		var path := "res://art/env/kit/%s%s.glb" % [PREFIX, kit]
		if not ResourceLoader.exists(path):
			_p("KIT missing %s" % path)
			continue
		var inst: Node = (load(path) as PackedScene).instantiate()
		var dir := "res://scenes/kit/%s" % kit
		DirAccess.make_dir_recursive_absolute(dir)
		_res_dir = "res://art/env/kit/%s" % kit
		for sub in ["textures", "materials", "meshes"]:
			DirAccess.make_dir_recursive_absolute("%s/%s" % [_res_dir, sub])
		_mats.clear()
		_texs.clear()
		var n := 0
		var sample := ""
		for m in _modules(inst):
			var name := String(m.name).trim_prefix(PREFIX)
			var dup := m.duplicate() as Node3D
			dup.name = name
			dup.transform = Transform3D.IDENTITY
			_externalize(dup, name)
			_own(dup, dup)
			var ps := PackedScene.new()
			var err := ps.pack(dup)
			if err == OK:
				err = ResourceSaver.save(ps, "%s/%s.tscn" % [dir, name])
			if err != OK:
				_p("KIT %s/%s: error %s" % [kit, name, error_string(err)])
			else:
				n += 1
				if sample == "":
					sample = _tree(dup, 0)
			dup.free()
		inst.free()
		_p("KIT %s: %d modules -> %s (%d materials, %d textures in %s)" % [kit, n, dir, _mats.size(), _texs.size(), _res_dir])
		_p("KIT sample:\n" + sample)
		total += n
	_p("KIT_DONE %d" % total)
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	var f := FileAccess.open("res://tests/_out/bake_kit_modules.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()
	get_tree().quit()


var _res_dir := ""
var _mats := {}      # source material -> saved copy
var _texs := {}      # source texture -> saved copy
var _used := {}      # file paths written this run (two resources with one name get _2, _3 ...)


func _unique(path: String) -> String:
	var p := path
	var i := 2
	while _used.has(p):
		p = "%s_%d.%s" % [path.get_basename(), i, path.get_extension()]
		i += 1
	_used[p] = true
	return p


## Every mesh under the module goes to meshes/<module>[_<node>].res with its materials swapped for shared files.
func _externalize(root: Node, module: String) -> void:
	var list: Array = root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		list.push_front(root)
	for mi: MeshInstance3D in list:
		if mi.mesh == null:
			continue
		var mesh := mi.mesh.duplicate() as Mesh
		if mesh is ArrayMesh:
			for i in mesh.get_surface_count():
				mesh.surface_set_material(i, _mat(mesh.surface_get_material(i)))
		for i in mi.get_surface_override_material_count():
			if mi.get_surface_override_material(i):
				mi.set_surface_override_material(i, _mat(mi.get_surface_override_material(i)))
		var mp := "%s/meshes/%s%s.res" % [_res_dir, module, "" if mi == root else "_" + String(mi.name)]
		mi.mesh = _saved(mesh, _unique(mp))


func _mat(m: Material) -> Material:
	if m == null:
		return null
	if _mats.has(m):
		return _mats[m]
	var c := m.duplicate() as Material
	if c is ShaderMaterial:
		for pn in ["albedo_tex", "emission_tex"]:
			var t = (c as ShaderMaterial).get_shader_parameter(pn)
			if t is Texture2D:
				(c as ShaderMaterial).set_shader_parameter(pn, _tex(t))
	elif c is BaseMaterial3D:
		for slot in [BaseMaterial3D.TEXTURE_ALBEDO, BaseMaterial3D.TEXTURE_EMISSION]:
			var t2: Texture2D = (c as BaseMaterial3D).get_texture(slot)
			if t2:
				(c as BaseMaterial3D).set_texture(slot, _tex(t2))
	var nm := m.resource_name if m.resource_name != "" else "mat_%d" % _mats.size()
	c.resource_name = nm
	var saved := _saved(c, _unique("%s/materials/%s.tres" % [_res_dir, nm.validate_filename()]))
	_mats[m] = saved
	return saved


func _tex(t: Texture2D) -> Texture2D:
	if t.resource_path != "" and not t.resource_path.contains("::"):
		return t                                         # already a file (e.g. an imported PNG)
	if _texs.has(t):
		return _texs[t]
	var nm := t.resource_name if t.resource_name != "" else "tex_%d" % _texs.size()
	var saved := _saved(t.duplicate(), _unique("%s/textures/%s.res" % [_res_dir, nm.validate_filename()]))
	_texs[t] = saved
	return saved


## Save, then load the file back, so whatever uses it next refers to the file instead of embedding a copy.
func _saved(r: Resource, path: String) -> Resource:
	var err := ResourceSaver.save(r, path, ResourceSaver.FLAG_COMPRESS)
	if err != OK:
		_p("KIT could not save %s: %s" % [path, error_string(err)])
		return r
	return ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_REPLACE)


## Module roots: nodes named NN_env_kit_* that are not inside another module.
func _modules(root: Node) -> Array:
	var out := []
	for c in root.get_children():
		if String(c.name).begins_with(PREFIX) and c is Node3D:
			out.append(c)
		else:
			out.append_array(_modules(c))
	return out


func _own(n: Node, owner_node: Node) -> void:
	for c in n.get_children():
		c.owner = owner_node
		_own(c, owner_node)


func _tree(n: Node, d: int) -> String:
	var s := "  ".repeat(d) + "%s (%s)" % [n.name, n.get_class()]
	if n is MeshInstance3D and (n as MeshInstance3D).mesh:
		s += " mesh=" + (n as MeshInstance3D).mesh.resource_path
	if n is CollisionShape3D and (n as CollisionShape3D).shape:
		s += " shape=" + (n as CollisionShape3D).shape.get_class()
	s += "\n"
	for c in n.get_children():
		s += _tree(c, d + 1)
	return s
