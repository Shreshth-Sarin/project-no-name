extends Node3D
## One boss's model (no class_name: Enemy preloads this file by path). The .glb holds a BASE BODY plus separate
## ITEMS (outfit pieces and accessories), all rigid meshes on the shared 17-bone rig; the .json next to it lists them:
##   base.meshes  { mesh: { bone, role } }                          the body (tank top / boxers painted on)
##   items        { "face/visor": { name, meshes, detachable, hides_body_roles, player_slot, ... } }
##   default_look [ item ids worn at the start ]
## Rules: the body is always there; a worn item hides the body meshes whose role is in its hides_body_roles (the
## jacket hides torso + arms) and shows its own meshes. knock_off() sends an item flying as a RigidBody3D and the body
## under it shows again. Like GoonBody.break_armor, but any item can go.
## Unity / Unreal: this is a character prefab / Blueprint whose child meshes are toggled; a RigidBody3D = Rigidbody /
## a simulating StaticMeshComponent.
##
## Look: these atlases have their lighting baked in and are sampled smoothly (ps2_surface_smooth.gdshader) with no
## vertex snapping (SNAP). Set SNAP to 1.0 for the same wobble as the rest of the game. SELF_LIT keeps the boss
## readable in a dark court: part of the baked colour shows without any light.
## Usage: var b = preload("res://scripts/chr/boss_body.gd").new(); add_child(b); b.setup("res://art/chr/NN_chr_boss_usa_L01_ronnie")
## Dec 11 (USA L02-L07 manifests):
##   glow_meshes  meshes that light up (Sparks' torch flame, the Conductor's lantern glass, Vic's cane tip): fully
##                self-lit + a small OmniLight3D. Vic's tip starts dark (GLOW_OFF_AT_START); set_glow() switches.
##   layering     { item: { hides_items_while_worn: [...] } }: Vic's open coat is painted with the shirt, so the
##                shirt meshes hide while the coat is on and show when it flies off.

const SMOOTH := preload("res://shaders/ps2/ps2_surface_smooth.gdshader")
const BASE_SCALE := 0.93                         ## same as the player and the goons: eyes at the 1.62 m camera
const SNAP := 0.0
const SELF_LIT := 0.35                          ## share of the baked colour shown even with no light on him (0 = lit by the level only)
const LOOSE_SECONDS := 20.0                      ## how long a knocked-off piece stays in the world
## Glow light per glow mesh (by a word in the mesh name): colour, energy, range. Sheet: blue-white torch, amber-white
## lantern (never red in a boss court), cyan cane tip.
const GLOW_LIGHTS := { flame = [Color(0.75, 0.85, 1.0), 1.6, 3.0], glass = [Color(1.0, 0.85, 0.6), 1.2, 3.5],
		tip = [Color(0.5, 0.95, 1.0), 1.0, 2.5] }
const GLOW_OFF_AT_START := ["tip"]

var manifest: Dictionary
var model: Node3D
var skeleton: Skeleton3D
var materials: Array[ShaderMaterial] = []        ## this boss's own copies (hit flash is written to them)
var worn: Array[String] = []
var loose: Array[RigidBody3D] = []               ## knocked-off pieces still in the world (meta "boss_item" = item id)
var _meshes := {}                                ## mesh name (Blender name, with ".") -> MeshInstance3D
var _glow := {}                                  ## glow mesh name -> { mat: ShaderMaterial, light: OmniLight3D, on }


func setup(path: String) -> void:
	manifest = (load(path + ".json") as JSON).data
	model = (load(path + ".glb") as PackedScene).instantiate()
	add_child(model)
	model.scale = Vector3.ONE * BASE_SCALE
	skeleton = model.find_child("Skeleton3D", true, false)
	var made := {}
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		_meshes[_blender_name(mi.name)] = mi
		var src: Material = mi.get_active_material(0)
		if not made.has(src):
			var sm := ShaderMaterial.new()
			sm.shader = SMOOTH
			sm.set_shader_parameter("albedo_tex", _albedo_of(src))
			sm.set_shader_parameter("snap_amount", SNAP)
			sm.set_shader_parameter("self_lit", SELF_LIT)
			made[src] = sm
			materials.append(sm)
		mi.material_override = made[src]
	for gname: String in manifest.get("glow_meshes", []):
		var gm: MeshInstance3D = _meshes.get(gname)
		if gm == null:
			continue
		var g := (gm.material_override as ShaderMaterial).duplicate() as ShaderMaterial
		gm.material_override = g
		materials.append(g)
		var spec: Array = [Color(1, 0.9, 0.7), 1.0, 3.0]
		var word := ""
		for w in GLOW_LIGHTS:
			if gname.ends_with("_" + w):
				spec = GLOW_LIGHTS[w]
				word = w
		var o := OmniLight3D.new()
		o.name = "Glow_" + gname
		o.light_color = spec[0]
		o.omni_range = spec[2]
		gm.add_child(o)
		o.position = gm.get_aabb().get_center()
		_glow[gname] = { mat = g, light = o, energy = spec[1], on = false }
		set_glow(gname, not (word in GLOW_OFF_AT_START))
	worn.assign(manifest.default_look)
	refresh()


## Switch a glow mesh (manifest glow_meshes) on or off: self-lit + its light, or plain baked colour and dark.
func set_glow(mesh_name: String, on: bool) -> void:
	if not _glow.has(mesh_name):
		return
	var g: Dictionary = _glow[mesh_name]
	g.on = on
	(g.mat as ShaderMaterial).set_shader_parameter("self_lit", 1.0 if on else SELF_LIT * 0.5)
	(g.light as OmniLight3D).light_energy = float(g.energy) if on else 0.0


func glow_names() -> Array:
	return _glow.keys()


static func _albedo_of(m: Material) -> Texture2D:
	if m is ShaderMaterial:
		return m.get_shader_parameter("albedo_tex")
	if m is BaseMaterial3D:
		return m.albedo_texture
	return null


## Godot turns "." into "_" in node names; the manifest uses Blender names. Only the side suffix has a dot.
static func _blender_name(n: String) -> String:
	if n.ends_with("_L") or n.ends_with("_R"):
		return n.substr(0, n.length() - 2) + "." + n.right(1)
	return n


func wears(id: String) -> bool:
	return id in worn


func item_name(id: String) -> String:
	return manifest.items[id].name if manifest.items.has(id) else id


func detachable(id: String) -> bool:
	return manifest.items.has(id) and bool(manifest.items[id].detachable)


## Show the body + worn items; hide body meshes covered by a worn item.
func refresh() -> void:
	var covered := {}
	for id in worn:
		for r in manifest.items[id].hides_body_roles:
			covered[r] = true
	for n: String in manifest.base.meshes:
		if _meshes.has(n):
			(_meshes[n] as MeshInstance3D).visible = not covered.has(manifest.base.meshes[n].role)
	var layered := {}                              # items hidden under another worn item (manifest layering)
	for id in worn:
		for h in manifest.get("layering", {}).get(id, {}).get("hides_items_while_worn", []):
			layered[h] = true
	for id: String in manifest.items:
		for n: String in manifest.items[id].meshes:
			if _meshes.has(n):
				(_meshes[n] as MeshInstance3D).visible = id in worn and not layered.has(id)


func visible_tris() -> int:
	var n := 0
	for mi: MeshInstance3D in _meshes.values():
		if mi.visible and mi.mesh:
			@warning_ignore("integer_division")
			n += mi.mesh.get_faces().size() / 3
	return n


## Knock an item off: its meshes leave the skeleton in the pose they are in and fly off in one RigidBody3D.
## Returns the flying body (meta "boss_item" = the item id, for a later pickup), or null if he isn't wearing it.
func knock_off(id: String, impulse: Vector3) -> RigidBody3D:
	if not wears(id):
		return null
	worn.erase(id)
	var parts: Array[MeshInstance3D] = []
	var centre := Vector3.ZERO
	var size := 0.0
	for n: String in manifest.items[id].meshes:
		var mi: MeshInstance3D = _meshes.get(n)
		if mi:
			parts.append(mi)
			centre += mi.global_transform * mi.get_aabb().get_center()
			size = maxf(size, (mi.global_transform.basis * mi.get_aabb().size).length())
			_meshes.erase(n)
	refresh()
	if parts.is_empty():
		return null
	var rb := RigidBody3D.new()
	rb.name = "Loose_" + id.replace("/", "_")
	rb.set_meta("boss_item", id)
	_world().add_child(rb)
	rb.global_transform = Transform3D(Basis.IDENTITY, centre / parts.size())
	for mi in parts:
		var xf := mi.global_transform
		mi.get_parent().remove_child(mi)
		rb.add_child(mi)
		mi.global_transform = xf
		mi.visible = true
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = clampf(size * 0.3, 0.05, 0.22)
	cs.shape = sh
	rb.add_child(cs)
	rb.mass = clampf(size * 3.0, 0.3, 3.0)
	rb.apply_central_impulse(impulse * rb.mass)
	rb.apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.25 * rb.mass)
	loose.append(rb)
	get_tree().create_timer(LOOSE_SECONDS).timeout.connect(func():
		if is_instance_valid(rb):
			rb.queue_free())
	return rb


## Where loose pieces go: the level the enemy stands in (inside the game's 3D world / SubViewport).
func _world() -> Node:
	var n: Node = self
	while n.get_parent() != null:
		if n.has_method("take_hit"):
			return n.get_parent()
		n = n.get_parent()
	return get_parent() if get_parent() else self
