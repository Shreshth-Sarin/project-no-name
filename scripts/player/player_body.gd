class_name PlayerBody
extends Node3D
## Full-body player model, kit v2 (art/chr/NN_chr_player_v2_kit.glb, Dec 10). Attach to the instanced .glb root.
## The kit is one skinned body split by region (head, torso, arms, legs...) plus every item as its own skinned mesh.
##  - Dressing: shows the worn top / bottom / shoes / hands item / hair / jewelry, hides the rest, and hides the body
##    regions an item covers (manifest "hides"). Look comes from GameData.save["look"] (empty = DEFAULT_LOOK), jewelry
##    from GameData.save["equip"] (slot -> id).
##  - Colour: five atlases are baked at runtime from the paint layers in art/chr/player_kit_v2 (KitBaker): skin on the
##    arms, skin on the body, clothes on the arms (sleeves, wraps, gloves), clothes on the body, and the head (skin,
##    hair, face, hat). Each body instance owns a copy of the kit's five materials.
##  - First person: the camera sees only the arms (forearms, hands, the hands item, wrist / ring jewelry, the top's
##    sleeves, and the upper arms when the top leaves them bare). They go on render layer 3 ("Viewmodel") and are
##    drawn as a viewmodel (ps2_viewmodel: no vertex snap, depth at the near plane). Everything else goes on render
##    layer 2, which the FP camera's cull mask leaves out. Third person (first_person = false): all on layer 1.
##  - First-person arm length: FPArmRig (added by FPArms) stretches the skinned arms; nothing to do here but switch it.
## Game only (not @tool): in the editor every piece shows at once.
## Dec 16: closet pieces. Boss and goon outfit pieces the player owns can be worn too (GameData.save["outfit"]:
## closet slot -> item key, see scripts/chr/closet.gd). Closet.build_piece() copies their meshes onto this skeleton;
## a piece in a kit slot (top, bottom, shoes, hands, hair) replaces the kit item there, one in neck / face / head /
## rings replaces the shop jewelry of that slot. redress() re-reads look, jewelry and outfit from the save.

const KIT_JSON := "res://art/chr/NN_chr_player_v2_kit.json"
const LAYER_DIR := "res://art/chr/player_kit_v2"
const ATLAS := Vector2i(256, 256)
const BODY_LAYER := 2            # render layer 2 (bit value 2)
const WORLD_LAYER := 1
const VIEWMODEL_LAYER := 4       # render layer 3 (bit value 4): first-person arms and the held weapon
const SLOTS := ["top", "bottom", "shoes", "hands"]
const FP_REGIONS := ["arm_upper", "arm_lower", "hand"]
const FP_JEWEL_SLOTS := ["wristL", "wristR", "rings"]
const MAT := "M_NN_chr_player_v2_"
## Same shape the save has used since Dec 3 (hair / face / top / bottom / shoes), plus "hands".
const DEFAULT_LOOK := {
	"skin": "#8a5a3c",
	"hair": { "id": "buzz", "color": "#0d0b0a" },
	"face": { "eyes": "default", "brows": "thick", "mouth": "flat", "facial_hair": "stubble", "scar": "brow", "mood": "calm" },
	"top": { "id": "hoodie", "colors": null },
	"bottom": { "id": "track_pants", "colors": null },
	"shoes": { "id": "low_tops", "colors": null },
	"hands": { "id": "wraps", "colors": null },
}

## On: gameplay view (arms only, viewmodel). Off: third person (everything on layer 1, normal depth, wobble).
## Finisher / cutscene code sets this off while its camera is live.
@export var first_person := true:
	set(v):
		first_person = v
		if is_inside_tree():
			_apply_view()

var manifest: Dictionary
var look: Dictionary             # current look (DEFAULT_LOOK merged with the saved look)
var equip: Dictionary            # jewelry: slot -> id
var skeleton: Skeleton3D
var _meshes := {}                # Godot node name -> MeshInstance3D
var _mats := {}                  # material key ("arm", "skin_body", "cloth_arm", "cloth_body", "head") -> ShaderMaterial (own copy)
var _fp_names := {}              # mesh node names the first-person camera may see
var _layers_override := 0        # MirrorDouble / portraits: every mesh on these layers
var outfit: Dictionary = {}      # closet slot -> boss / goon item key (Dec 16)
var try_on := false              # shop / closet portrait: closet pieces not bought yet may be worn too
var _ext := {}                   # item key -> Closet.build_piece() result (built once, then shown / hidden)


const PS2VM := preload("res://scripts/render/ps2_vm.gd")


func _ready() -> void:
	var json := load(KIT_JSON) as JSON
	if json == null:
		push_error("PlayerBody: can't load %s" % KIT_JSON)
		return
	manifest = json.data
	skeleton = find_child("Skeleton3D", true, false) as Skeleton3D
	for mi: MeshInstance3D in find_children("*", "MeshInstance3D", true, false):
		_meshes[String(mi.name)] = mi
		if mi.mesh == null or mi.mesh.get_surface_count() == 0:
			continue
		var src := mi.mesh.surface_get_material(0)
		if src == null:
			continue
		var key := String(src.resource_name).trim_prefix(MAT)
		if not _mats.has(key):
			_mats[key] = src.duplicate()
			PS2VM.convert(_mats[key])               # Dec 14: viewmodel-capable shader (see scripts/render/ps2_vm.gd)
		mi.set_surface_override_material(0, _mats[key])
	PS2VM.adopt(self)                                # surfaces the loop above didn't cover (extra surfaces)
	_collect_fp_names()
	equip = (GameData.save.get("equip", {}) as Dictionary).duplicate()
	outfit = (GameData.save.get("outfit", {}) as Dictionary).duplicate()
	apply_look(GameData.save.get("look", {}))
	_apply_view()


## Look, jewelry and closet outfit from the save (after a change in the hideout).
func redress() -> void:
	equip = (GameData.save.get("equip", {}) as Dictionary).duplicate()
	outfit = (GameData.save.get("outfit", {}) as Dictionary).duplicate()
	apply_look(GameData.save.get("look", {}))


## Closet pieces worn (slot -> item key). Keys that aren't owned boss / goon pieces are ignored.
func apply_outfit(new_outfit: Dictionary) -> void:
	outfit = new_outfit.duplicate()
	if not look.is_empty():
		_dress()


## look = DEFAULT_LOOK shape. Missing keys fall back to DEFAULT_LOOK; unknown item ids fall back too.
func apply_look(new_look: Dictionary) -> void:
	look = DEFAULT_LOOK.duplicate(true)
	for k in new_look:
		if new_look[k] is Dictionary and look.get(k) is Dictionary:
			(look[k] as Dictionary).merge(new_look[k], true)
		else:
			look[k] = new_look[k]
	if new_look.has("wraps") and not new_look.has("hands"):          # pre-v2 saves: "wraps" = the wrap colour
		look["hands"] = { "id": "wraps", "colors": { "R": new_look["wraps"] } }
	for slot in SLOTS:
		if not (look[slot] is Dictionary) or not _slot(slot).has(look[slot].get("id", "")):
			look[slot] = (DEFAULT_LOOK[slot] as Dictionary).duplicate(true)
	if not _slot("hair").has(look.hair.get("id", "")):
		look["hair"] = (DEFAULT_LOOK.hair as Dictionary).duplicate(true)
	_dress()


## equip = GameData.save.equip shape: slot -> jewel id (neck, wristL, wristR, rings, face, head).
func apply_jewelry(new_equip: Dictionary) -> void:
	equip = new_equip.duplicate()
	if not look.is_empty():
		_dress()


func _slot(slot: String) -> Dictionary:
	return manifest.slots[slot]


func _worn(slot: String) -> Dictionary:
	return _slot(slot)[look[slot].id]


## Colours of a worn item: the look's own, else the item's defaults.
func _colors(slot: String) -> Dictionary:
	var c: Variant = look[slot].get("colors")
	var out: Dictionary = (_worn(slot).get("defaults", {}) as Dictionary).duplicate()
	if c is Dictionary:
		out.merge(c, true)
	return out


func _dress() -> void:
	var ext := _ext_worn()
	# clothes: one item per slot; the body regions they cover are hidden. A closet piece takes the slot over.
	var hidden := {}
	for slot in SLOTS:
		var chosen: String = "" if ext.has(slot) else look[slot].id
		var items := _slot(slot)
		for id in items:
			for m in items[id].meshes:
				_show(m, id == chosen)
		if chosen != "":
			for r in items[chosen].get("hides", []):
				hidden[r] = true
	# closet pieces (Dec 16)
	var built_new := false
	for key in _ext:
		if not ext.values().has(key):
			for mi: MeshInstance3D in _ext[key].get("meshes", []):
				mi.visible = false
	for slot in ext:
		var key: String = ext[slot]
		if not _ext.has(key):
			_ext[key] = Closet.build_piece(key, skeleton, look.get("skin", DEFAULT_LOOK.skin))
			_register_ext(_ext[key])
			built_new = true
		for mi: MeshInstance3D in _ext[key].get("meshes", []):
			mi.visible = true
		for r in _ext[key].get("hides", []):
			hidden[r] = true
	for r in manifest.regions:
		for m in manifest.regions[r]:
			_show(m, not hidden.has(r))
	# jewelry
	var jw := _slot("jewelry")
	var hat := ""
	for id in jw:
		var on: bool = equip.get(jw[id].jslot) == id and not ext.has(jw[id].jslot)
		for m in jw[id].meshes:
			_show(m, on)
		if on and jw[id].jslot == "head":
			hat = id
		if on and jw[id].has("shape_key"):                       # chains sit on top of the worn top
			for m in jw[id].meshes:
				var mi: MeshInstance3D = _meshes.get(String(m).replace(".", "_"))
				if mi and mi.get_blend_shape_count() > 0:
					mi.set_blend_shape_value(0, 0.6 if ext.has("top") else float(_worn("top").get("chain_bulk", 0.0)))
	# hair: shell meshes hide under a hat (a closet hat or closet hair too)
	var hairs := _slot("hair")
	for id in hairs:
		for m in hairs[id].meshes:
			_show(m, id == look.hair.id and hat == "" and not ext.has("head") and not ext.has("hair"))
	_bake(hat, ext)
	if built_new:
		_apply_view()


## Worn closet pieces that can be shown: slot -> key (owned boss / goon pieces only).
func _ext_worn() -> Dictionary:
	var out := {}
	for slot in outfit:
		var key: String = outfit[slot]
		if key.begins_with("kit:") or Closet.item(key).is_empty():
			continue
		if Closet.state(key) != "owned" and not try_on:
			continue                              # only the portrait tries on pieces you haven't bought
		if _ext.has(key) and _ext[key].is_empty():
			continue                              # tried before and couldn't be built
		out[slot] = key
	return out


## A built closet piece joins the body's meshes: render layers and first-person rules like the kit's own items.
func _register_ext(piece: Dictionary) -> void:
	for mi: MeshInstance3D in piece.get("meshes", []):
		_meshes[String(mi.name) + "#" + str(mi.get_instance_id())] = mi
	for mi: MeshInstance3D in piece.get("fp", []):
		_fp_names[String(mi.name) + "#" + str(mi.get_instance_id())] = true


func _bake(hat: String, ext := {}) -> void:
	var skin: String = look.get("skin", DEFAULT_LOOK.skin)
	var top := _worn("top")
	var hands := _worn("hands")
	var hl: Dictionary = {} if ext.has("hands") else hands.get("layers", {})
	var tl: Dictionary = {} if ext.has("top") else top.get("layers", {})
	var bl: Dictionary = {} if ext.has("bottom") else _worn("bottom").layers
	var sl: Dictionary = {} if ext.has("shoes") else _worn("shoes").layers
	var none := {}
	_set_atlas("skin_body", [["base/skin_body", none]], skin)
	_set_atlas("arm", [["base/skin_arm", none], [hl.get("skin_arm", ""), _colors("hands")]], skin)
	_set_atlas("cloth_arm", [[tl.get("arm", ""), _colors("top")], [hl.get("arm", ""), _colors("hands")], ["base/jewelry_arm", none]], skin)
	_set_atlas("cloth_body", [[tl.get("body", ""), _colors("top")], [bl.get("body", ""), _colors("bottom")],
			[sl.get("body", ""), _colors("shoes")]], skin)
	var face: Dictionary = look.face
	var mood: String = face.get("mood", "calm")
	var hair_col := { "R": look.hair.get("color", "#0d0b0a") }
	var hair_id: String = "bald" if ext.has("hair") and _slot("hair").has("bald") else look.hair.id   # closet hair: no painted scalp under it
	var head := [["base/skin_head", none], [_slot("hair")[hair_id].get("layers", {}).get("head", ""), hair_col]]
	if face.get("facial_hair", "none") != "none":
		head.append(["face/fhair_%s" % face.facial_hair, hair_col])
	head.append(["face/eyes_%s_%s" % [face.get("eyes", "default"), mood], none])
	head.append(["face/brows_%s_%s" % [face.get("brows", "thick"), mood], hair_col])
	head.append(["face/mouth_%s_%s" % [face.get("mouth", "flat"), mood], none])
	if face.get("scar", "none") != "none":
		head.append(["face/scar_%s" % face.scar, none])
	if hat != "":
		head.append([_slot("jewelry")[hat].get("layers", {}).get("head", ""), none])
	_set_atlas("head", head, skin)


func _set_atlas(key: String, layers: Array, skin: String) -> void:
	var m: ShaderMaterial = _mats.get(key)
	if m == null:
		return
	var used := layers.filter(func(l): return l[0] != "")
	m.set_shader_parameter("albedo_tex", KitBaker.bake(LAYER_DIR, ATLAS, used, skin))


## The meshes the first-person camera may see (by Godot node name).
func _collect_fp_names() -> void:
	for r in FP_REGIONS:
		for m in manifest.regions[r]:
			_fp_names[String(m).replace(".", "_")] = true
	for id in _slot("hands"):
		for m in _slot("hands")[id].meshes:
			_fp_names[String(m).replace(".", "_")] = true
	for id in _slot("top"):
		for m in _slot("top")[id].meshes:
			if String(m).contains("_sleeve"):
				_fp_names[String(m).replace(".", "_")] = true
	var jw := _slot("jewelry")
	for id in jw:
		if jw[id].jslot in FP_JEWEL_SLOTS:
			for m in jw[id].meshes:
				_fp_names[String(m).replace(".", "_")] = true


## Put every mesh on the given render layers and keep it there (mirror double, shop portrait).
func force_layers(bits: int) -> void:
	_layers_override = bits
	_apply_view()


func _apply_view() -> void:
	for n in _meshes:
		var mi: MeshInstance3D = _meshes[n]
		var fp_part: bool = first_person and _fp_names.has(n)
		if _layers_override != 0:
			mi.layers = _layers_override
		else:
			mi.layers = VIEWMODEL_LAYER if fp_part else (WORLD_LAYER if not first_person else BODY_LAYER)
		mi.set_instance_shader_parameter(&"ps2_viewmodel", 1.0 if fp_part else 0.0)
	var arm_rig := find_child("FPArmRig", true, false) as FPArmRig
	if arm_rig:
		arm_rig.active = first_person


## A socket node of the kit ("grip.R", "grip_gun.R", "wrist.L", "neck", "head_top", "face"), or null.
func socket(id: String) -> Node3D:
	var n: String = String(manifest.sockets.get(id, "")).replace(".", "_")
	return find_child(n, true, false) as Node3D if n != "" else null


# Manifest names use Blender's ".L" / ".R"; glTF import turns the dot into "_".
func _show(manifest_name: String, on: bool) -> void:
	var mi: MeshInstance3D = _meshes.get(manifest_name.replace(".", "_"))
	if mi:
		mi.visible = on


## Third-person bodies with nothing driving them (shop portrait): stand in the kit's idle instead of the bind pose.
func play_idle(clip := "tp_idle") -> void:
	var ap := find_child("AnimationPlayer", true, false) as AnimationPlayer
	if ap and ap.has_animation(clip):
		ap.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
		ap.play(clip)
