class_name GoonBody
extends Node3D
## One goon's model: an instance of NN_chr_goon_kit.glb (every piece in one file) dressed from a look.
## Like PlayerBody for the player: shows / hides the kit's meshes, puts this goon's baked atlas on its own copy of the
## material, applies the build, and handles damage looks, dismemberment and weapons in hand.
## The kit uses the player's skeleton (same 17 bones), so pose code written for one works on the other.
##
## Usage (code):  var b := GoonBody.new(); add_child(b); b.apply_look(GoonGen.generate("goon", 7))
##           or:  b.apply_preset("gunner_02")
## The whole body is visible to every camera (no first-person split for enemies).

const KIT := preload("res://art/chr/NN_chr_goon_kit.glb")
const LAYER_DIR := "res://art/chr/goon_kit"
const PRESET_DIR := "res://art/chr/"
const BASE_SCALE := 0.93                         ## same as the player: eyes at the prototype's 1.62 m camera
const WEAPONS := {
	pistol = { scene = "res://art/wpn/NN_wpn_pistol.glb", socket = "SOCKET_grip_gun_R" },
	shotgun = { scene = "res://art/wpn/NN_wpn_shotgun.glb", socket = "SOCKET_grip_R" },
	knife = { scene = "res://art/wpn/NN_wpn_knife.glb", socket = "SOCKET_grip_R" },
	bat = { scene = "res://art/wpn/NN_wpn_bat.glb", socket = "SOCKET_grip_R" },
	katana = { scene = "res://art/wpn/NN_wpn_katana.glb", socket = "SOCKET_grip_R" },
}

var look: Dictionary = {}
var kit: Node3D
var skeleton: Skeleton3D
var material: ShaderMaterial                     ## this goon's own copy (atlas + hit-flash emission)
var weapon: Node3D
var _meshes := {}                                ## mesh name (Blender name, with ".") → MeshInstance3D
var _attach := {}                                ## bone name → BoneAttachment3D
var _gone := {}                                  ## detached gore parts
var _bake_token := 0                             ## the latest atlas request; older background bakes are ignored


func _init() -> void:
	kit = KIT.instantiate()
	add_child(kit)
	skeleton = kit.find_child("Skeleton3D", true, false)
	for ba: BoneAttachment3D in skeleton.find_children("*", "BoneAttachment3D", false, false):
		_attach[ba.bone_name] = ba
	for mi: MeshInstance3D in kit.find_children("*", "MeshInstance3D", true, false):
		_meshes[_blender_name(mi.name)] = mi
	var shared: Material = (_meshes.values()[0] as MeshInstance3D).get_active_material(0)
	material = shared.duplicate()
	for mi: MeshInstance3D in _meshes.values():
		mi.material_override = material


## Triangles of the visible meshes (real counts from the imported meshes).
func visible_tris() -> int:
	var n := 0
	for mi: MeshInstance3D in _meshes.values():
		if mi.visible and mi.mesh:
			@warning_ignore("integer_division")
			n += mi.mesh.get_faces().size() / 3
	return n


## Godot turns "." into "_" in node names; the manifest uses Blender names. Only the side suffix has a dot.
static func _blender_name(n: String) -> String:
	if n.ends_with("_L") or n.ends_with("_R"):
		return n.substr(0, n.length() - 2) + "." + n.right(1)
	return n


## Dress the body from a look dict (GoonGen.generate or a preset's look). atlas: skip the bake (presets).
func apply_look(l: Dictionary, atlas: Texture2D = null) -> void:
	look = l.duplicate(true)
	var m := GoonGen.manifest()
	@warning_ignore("shadowed_variable_base_class")
	var show := GoonGen.visible(look, m)
	for n in _meshes:
		(_meshes[n] as MeshInstance3D).visible = show.has(n)
	if atlas:
		_bake_token += 1
		material.set_shader_parameter("albedo_tex", atlas)
	else:
		kit.visible = false                          # Dec 14: hidden until its atlas is ready (a frame or two, in the doorway)
		_bake_async()
	KitBuilds.apply(skeleton, kit, m.builds[look.get("build", "standard")], m.builds[m.default_look.get("build", "standard")])
	var arch: Dictionary = m.archetypes.get(look.get("archetype", "goon"), {})
	kit.scale = Vector3.ONE * BASE_SCALE         # archetype.scale is applied by the Enemy (its prototype scale)
	var wid := ""
	if String(arch.get("weapon", "")).begins_with("pistol"):
		wid = "pistol"
	elif String(arch.get("weapon", "")).begins_with("shotgun"):
		wid = "shotgun"
	set_weapon(wid)


func apply_preset(id: String) -> void:
	var p := GoonGen.preset(id)
	assert(not p.is_empty(), "GoonBody: no preset %s" % id)
	apply_look(p.look, load(PRESET_DIR + p.atlas))


func _bake() -> Texture2D:
	var m := GoonGen.manifest()
	var sz: Array = m.atlas.size
	return KitBaker.bake(LAYER_DIR, Vector2i(sz[0], sz[1]), GoonGen.layers(look, m), look.skin)


## Dec 14: the same bake on a worker thread (KitBaker.bake_async); the atlas goes on when it's ready. Spawning a goon
## and every change of his damage look used to bake on the main thread: the spawn and hit hitches.
func _bake_async() -> void:
	var m := GoonGen.manifest()
	var sz: Array = m.atlas.size
	_bake_token += 1
	KitBaker.bake_async(LAYER_DIR, Vector2i(sz[0], sz[1]), GoonGen.layers(look, m), look.skin, _on_atlas.bind(_bake_token))


func _on_atlas(tex: Texture2D, token: int) -> void:
	if token != _bake_token:
		return
	material.set_shader_parameter("albedo_tex", tex)
	kit.visible = true


## Damage looks (re-bakes; identical looks are cached). bruise / blood: none|light|heavy; mood: calm|angry|smirk|hurt|dead.
func set_damage(bruise: String, blood: String, mood: String) -> void:
	if look.is_empty():
		return
	if look.face.bruise == bruise and look.blood == blood and look.face.mood == mood:
		return
	look.face.bruise = bruise
	look.face.mood = mood
	look.blood = blood
	_bake_async()


func bone_global(bone: String) -> Transform3D:
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone))


# ───────────── weapons (visual only until the gun AI is ported) ─────────────

func set_weapon(id: String) -> void:
	if weapon:
		weapon.queue_free()
		weapon = null
	if id == "" or not WEAPONS.has(id):
		return
	var w: Dictionary = WEAPONS[id]
	var sock := kit.find_child(w.socket, true, false) as Node3D
	if sock == null:
		push_warning("GoonBody: no socket %s" % w.socket)
		return
	weapon = (load(w.scene) as PackedScene).instantiate()
	sock.add_child(weapon)
	# weapons: origin = main grip, barrel +Z; sockets: -Y along the forearm, +Z toward the thumb
	weapon.transform = Transform3D(Basis(Vector3.RIGHT, -PI / 2.0), Vector3.ZERO)


# ───────────── gore ─────────────

## Detach a body part ("head", "forearm.L", "forearm.R"): every mesh under the part's bone (and child bones) moves
## into a RigidBody3D that flies off; stump caps show on both sides. Returns the flying body (or null).
func dismember(part: String, impulse: Vector3) -> RigidBody3D:
	var m := GoonGen.manifest()
	var g: Dictionary = m.categories.gore.get(part, {})
	if g.is_empty() or _gone.has(part) or not GameData.cfg_get("gore"):
		return null
	_gone[part] = true
	look.gore.append(part)
	var bones := [g.detach_bone]
	var i := 0
	while i < bones.size():                      # the bone and all its children (forearm → hand)
		var bi := skeleton.find_bone(bones[i])
		for c in skeleton.get_bone_children(bi):
			bones.append(skeleton.get_bone_name(c))
		i += 1
	var rb := RigidBody3D.new()
	rb.name = "Gore_" + part.replace(".", "_")
	_world().add_child(rb)
	var origin := bone_global(g.detach_bone)
	rb.global_transform = Transform3D(Basis.IDENTITY, origin.origin)
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.12 * global_basis.get_scale().x
	cs.shape = sh
	rb.add_child(cs)
	rb.mass = 4.0 if part == "head" else 2.5
	for b in bones:
		var ba: BoneAttachment3D = _attach.get(b)
		if ba == null:
			continue
		for c in ba.get_children():
			var n3 := c as Node3D
			if n3 == null:
				continue
			if n3 is MeshInstance3D and _blender_name(n3.name) in g.stay_meshes:
				continue
			var xf := n3.global_transform
			ba.remove_child(n3)
			rb.add_child(n3)
			n3.global_transform = xf
	for n in g.stay_meshes:
		if _meshes.has(n):
			_meshes[n].visible = true
	for n in g.fly_meshes:
		if _meshes.has(n):
			_meshes[n].visible = true
	rb.apply_central_impulse(impulse * rb.mass)
	rb.apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.6)
	_spurt(origin.origin, impulse.normalized())
	get_tree().create_timer(15.0).timeout.connect(rb.queue_free)   # dropped automatically if rb is gone
	return rb


## Knock an armor piece off: its meshes fly off in a RigidBody3D (keeping the current atlas, so the piece stays
## painted after later re-bakes), the piece leaves the look, and hair hidden under a helmet comes back.
func break_armor(id: String, impulse: Vector3) -> RigidBody3D:
	var m := GoonGen.manifest()
	var worn: Array = look.get("armor", [])
	var idx := -1
	for i in worn.size():
		if worn[i].id == id:
			idx = i
	if idx < 0:
		return null
	worn.remove_at(idx)
	var rb := RigidBody3D.new()
	rb.name = "Armor_" + id
	_world().add_child(rb)
	var mat: ShaderMaterial = material.duplicate()
	var centre := Vector3.ZERO
	var n := 0
	for mn in m.categories.armor[id].meshes:
		var mi: MeshInstance3D = _meshes.get(mn)
		if mi:
			centre += mi.global_transform * mi.get_aabb().get_center()
			n += 1
	rb.global_transform = Transform3D(Basis.IDENTITY, centre / maxf(1.0, n))
	for mn in m.categories.armor[id].meshes:
		var mi: MeshInstance3D = _meshes.get(mn)
		if mi == null:
			continue
		_meshes.erase(mn)
		var xf := mi.global_transform
		mi.get_parent().remove_child(mi)
		rb.add_child(mi)
		mi.global_transform = xf
		mi.material_override = mat
		mi.visible = true
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.1 * global_basis.get_scale().x
	cs.shape = sh
	rb.add_child(cs)
	rb.mass = 1.5
	rb.apply_central_impulse(impulse * rb.mass)
	rb.apply_torque_impulse(Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * 0.4)
	@warning_ignore("shadowed_variable_base_class")
	var show := GoonGen.visible(look, m)          # e.g. hair under a broken helmet
	for k in _meshes:
		(_meshes[k] as MeshInstance3D).visible = show.has(k)
	get_tree().create_timer(15.0).timeout.connect(rb.queue_free)   # dropped automatically if rb is gone
	return rb


## Where loose pieces go: the level the enemy stands in (inside the game's 3D world / SubViewport).
func _world() -> Node:
	var n: Node = self
	while n.get_parent() != null:
		if n.has_method("take_hit"):
			return n.get_parent()
		n = n.get_parent()
	return get_parent() if get_parent() else self


## Blood spurt at a stump (one-shot particles, PS2 squares).
func _spurt(at: Vector3, dir: Vector3) -> void:
	var p := CPUParticles3D.new()
	p.one_shot = true
	p.amount = 40
	p.lifetime = 0.9
	p.explosiveness = 0.7
	p.direction = (dir + Vector3.UP).normalized()
	p.spread = 35.0
	p.initial_velocity_min = 2.0
	p.initial_velocity_max = 4.5
	p.gravity = Vector3(0, -12, 0)
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE * 0.04
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.albedo_color = Color("#8a0b17")
	mesh.material = mat
	p.mesh = mesh
	_world().add_child(p)
	p.global_position = at
	p.emitting = true
	get_tree().create_timer(2.0).timeout.connect(func(): if is_instance_valid(p): p.queue_free())
