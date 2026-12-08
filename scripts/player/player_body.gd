class_name PlayerBody
extends Node3D
## Full-body player model (art/chr/NN_chr_player_kit.glb). Attach to the instanced .glb root inside player.tscn.
##  - Outfit: shows one hair / top / bottom / shoes item and the equipped jewelry, hides the rest (the .glb holds every
##    piece). Look comes from GameData.save["look"] (empty = the kit's default_look); jewelry from GameData.save["equip"].
##  - First person: the camera sees only the arms (manifest rule "first_person": hands, forearms, and the top's
##    upperarm / sleeve / cuff). Every other mesh goes on render layer 2 ("Player body"), which the FP camera's
##    cull mask leaves out. Cutscene / finisher cameras keep layer 2 on and see the whole body.
##  - The FP arm meshes go on render layer 3 ("Viewmodel", Dec 7) so a mirror camera can leave them out: the hideout
##    mirror shows a MirrorDouble (scripts/render/mirror_double.gd) on layer 20 instead.
##  - The FP arm meshes are drawn as a "viewmodel" (ps2_viewmodel instance uniform in ps2_surface): no vertex snap,
##    depth pulled to the near plane, so fists never clip into walls or enemies. Off for third-person shots.
## Game only (not @tool): in the editor every outfit piece shows at once. Running it in the editor would write ~200
## visibility overrides into player.tscn.

const KIT_JSON := "res://art/chr/NN_chr_player_kit.json"
const BODY_LAYER := 2            # render layer 2 (bit value 2)
const WORLD_LAYER := 1
const VIEWMODEL_LAYER := 4       # render layer 3 (bit value 4): first-person arms and the held weapon
const FP_ROLES := ["hand", "forearm", "upperarm", "sleeve", "sleeve_full", "cuff"]
const CATEGORIES := ["hair", "top", "bottom", "shoes"]

## On: gameplay view (arms only, viewmodel). Off: third person (everything on layer 1, normal depth, wobble).
## Finisher / cutscene code sets this off while its camera is live.
@export var first_person := true:
	set(v):
		first_person = v
		if is_inside_tree():
			_apply_view()

var manifest: Dictionary
var look: Dictionary             # current look (default_look merged with the saved look)
var _meshes := {}                # Godot node name -> MeshInstance3D


func _ready() -> void:
	var json := load(KIT_JSON) as JSON
	if json == null:
		push_error("PlayerBody: can't load %s" % KIT_JSON)
		return
	manifest = json.data
	for mi in find_children("*", "MeshInstance3D", true, false):
		_meshes[String(mi.name)] = mi
	apply_look(GameData.save.get("look", {}))
	apply_jewelry(GameData.save.get("equip", {}))
	_apply_view()


## look = same shape as the manifest's default_look ({"hair": {"id": "fade"}, "top": {"id": "tee"}, ...}).
## Missing keys fall back to default_look. Colours (runtime recolour bake) are not applied yet.
func apply_look(new_look: Dictionary) -> void:
	look = (manifest.default_look as Dictionary).duplicate(true)
	look.merge(new_look, true)
	for cat in CATEGORIES:
		var chosen: String = look[cat].id
		var items: Dictionary = manifest.categories[cat]
		for id in items:
			for m in items[id].meshes:
				_show(m, id == chosen)
	_hide_hair_under_hat()


## equip = GameData.save.equip shape: slot -> jewel id (neck, wristL, wristR, rings, face, head).
func apply_jewelry(equip: Dictionary) -> void:
	var items: Dictionary = manifest.categories.jewelry
	for id in items:
		var on: bool = equip.get(items[id].slot) == id
		for m in items[id].meshes:
			_show(m, on)
		for g in items[id].get("glints", []):
			var n := find_child(g, true, false) as Node3D
			if n:
				n.visible = on
	look["_hat"] = equip.get("head", "")
	_hide_hair_under_hat()


func _hide_hair_under_hat() -> void:
	if look.is_empty():
		return
	var hair: Dictionary = manifest.categories.hair[look.hair.id]
	var hat: String = look.get("_hat", "")
	for m in hair.meshes:
		_show(m, hat == "" or not (m in hair.hide_under_hat))


func _apply_view() -> void:
	for mi: MeshInstance3D in _meshes.values():
		var role: String = mi.get_meta("extras", {}).get("nn_role", "")
		var fp_part := first_person and role in FP_ROLES
		mi.layers = VIEWMODEL_LAYER if fp_part else (WORLD_LAYER if not first_person else BODY_LAYER)
		mi.set_instance_shader_parameter(&"ps2_viewmodel", 1.0 if fp_part else 0.0)
	_apply_arm_stretch()


## First person: FPArmRig lengthens the upper arm and forearm to the prototype's proportions; stretch the meshes on
## those bones to match (along the bone, +Y). Jewelry and glints are moved, not stretched. Third person: undo.
func _apply_arm_stretch() -> void:
	var arm_rig := find_child("FPArmRig", true, false) as FPArmRig
	if arm_rig:
		arm_rig.active = first_person
	for i in 2:
		var side := "L" if i == 0 else "R"
		var k := arm_rig.stretch_factors(i) if (arm_rig and first_person) else Vector2.ONE
		for bone_i in 2:
			var att := find_child(("upperarm_" if bone_i == 0 else "forearm_") + side, true, false) as Node3D
			if att == null:
				continue
			var f := k.x if bone_i == 0 else k.y
			var stretch := Basis.from_scale(Vector3(1.0, f, 1.0))
			for c in att.get_children():
				var n := c as Node3D
				if n == null:
					continue
				if not n.has_meta(&"nn_rest"):
					n.set_meta(&"nn_rest", n.transform)
				var rest: Transform3D = n.get_meta(&"nn_rest")
				var mi := n as MeshInstance3D
				if mi and not String(mi.name).contains("_jwl_"):
					n.transform = Transform3D(stretch, Vector3.ZERO) * rest
				else:
					# keep the shape: move its centre to where the stretched arm puts it
					var c0 := rest.origin
					if mi:
						c0 = rest * mi.mesh.get_aabb().get_center()
					n.transform = Transform3D(rest.basis, rest.origin + stretch * c0 - c0)


# Manifest names use Blender's ".L" / ".R"; glTF import turns the dot into "_".
func _show(manifest_name: String, on: bool) -> void:
	var mi: MeshInstance3D = _meshes.get(manifest_name.replace(".", "_"))
	if mi:
		mi.visible = on
