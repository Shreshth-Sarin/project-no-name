class_name Closet
extends RefCounted
## The hideout closet (Dec 16): every piece of clothing and every accessory the player can wear, where it comes from,
## what it costs, and how to put it on the player kit. Static, like GoonGen (no node).
##
## Three sources:
##   kit   the player kit's own tops / bottoms / shoes / hand wraps / hair (art/chr/NN_chr_player_v2_kit.json).
##         Always yours, free: they are what the look has always used (GameData.save.look).
##   boss  every boss's outfit pieces and accessories (art/chr/NN_chr_boss_<country>_L<nn>_<name>.json "items", minus
##         the props). They turn up in the closet when you beat that boss; then you buy them.
##   goon  the goon kit's pieces the player kit doesn't already have (leather jacket, suit, coveralls, beanies, masks,
##         armour...). A downed goon sometimes drops a piece he wears; it turns up in the closet after the run.
## Item keys: "kit:top/hoodie", "boss:usa_L01:top/puffer", "goon:top/leather_jacket".
##
## Save (GameData.save):
##   closet  { key: "found" | "owned" }   found = in the closet, not paid for yet
##   outfit  { slot: key }                boss / goon pieces worn (a kit piece is worn through save.look instead)
## A boss / goon piece in a clothing slot replaces the kit piece of that slot; in neck / face / head / rings it takes
## the place of the shop jewelry of that slot (one piece per slot).
##
## Fitting: boss and goon pieces are rigid meshes on the same 17-bone rig as the player kit (the manifests say "same
## bones, rest pose and rolls as NN_chr_player_rig"), so build_piece() copies each mesh onto a BoneAttachment3D of
## the player's skeleton with the same offset from its bone. Arm pieces ride the _def bones, so the first-person arm
## stretch (FPArmRig) stretches them with the skin.

const KIT_JSON := "res://art/chr/NN_chr_player_v2_kit.json"
const GOON_GLB := "res://art/chr/NN_chr_goon_kit.glb"
const BOSS_DIR := "res://art/chr/"
const SMOOTH_VM := preload("res://shaders/ps2/ps2_surface_smooth_vm.gdshader")
const PS2VM := preload("res://scripts/render/ps2_vm.gd")
const GOON_DROP_CHANCE := 0.3

## Closet slots in list order: [id, label]. Clothing first, then accessories.
const SLOTS := [["top", "TOPS"], ["outer", "OVER THE TOP"], ["bottom", "BOTTOMS"], ["shoes", "SHOES"], ["hands", "HANDS"],
		["hair", "HAIR"], ["head", "HEAD"], ["face", "FACE"], ["neck", "NECK"], ["mouth", "MOUTH"], ["ear", "EAR"],
		["rings", "RINGS"], ["pin", "LAPEL"], ["back", "BACK"], ["belt", "BELT"], ["shoulders", "SHOULDERS"],
		["arms", "FOREARMS"], ["legs", "KNEES / SHINS"]]
## Slots the player kit fills itself (a kit piece is always worn there unless a boss / goon piece replaces it).
const KIT_SLOTS := ["top", "bottom", "shoes", "hands", "hair"]
## Slots shared with the jewelry shop (GameData.save.equip).
const JEWEL_SLOTS := ["neck", "face", "head", "rings"]
const BOSS_SLOT := { top = "top", bottom = "bottom", shoes = "shoes", hair = "hair", gloves = "hands", outer = "outer",
		apron = "outer", face = "face", neck = "neck", rings = "rings", hat = "head", teeth = "mouth", ear = "ear",
		pin = "pin", back = "back" }
const GOON_SLOT := { beanie = "head", cap_back = "head", wool_cap = "head", helmet = "head", bandana_mask = "face",
		balaclava = "face", shades = "face", hockey_mask = "face", welding_mask = "face", cigarette = "mouth",
		belt_holster = "belt", bandolier = "belt", store_apron = "outer", hivis_vest = "outer", vest_plate = "outer",
		vest_junk = "outer", earpiece = "ear", shoulders = "shoulders", bracers = "arms", bracers_tape = "arms",
		knee_pads = "legs", shin_guards = "legs" }
## Boss body roles -> player kit regions to hide. Forearm sleeves go over the player's forearms (the Blender fit
## check): nothing hidden for them.
const ROLE_REGION := { torso = "torso", upperarm = "arm_upper", pelvis = "pelvis", thigh = "thigh", shin = "shin",
		foot = "foot", hand = "hand", neck = "neck" }
## Goon piece meshes (by the word after the last "_") -> player regions they replace.
const GOON_REGION := { torso = "torso", upperarm = "arm_upper", pelvis = "pelvis", thigh = "thigh", shin = "shin",
		shoe = "foot", sockfoot = "foot" }
const BOSS_PRICE := { top = 1400, outer = 1200, bottom = 900, shoes = 800, hands = 600, hair = 400, head = 600,
		face = 700, neck = 1000, mouth = 500, ear = 250, rings = 800, pin = 300, back = 1500 }
const GOON_PRICE := { top = 350, outer = 300, bottom = 250, shoes = 200, head = 150, face = 150, mouth = 60, ear = 80,
		belt = 200, shoulders = 300, arms = 250, legs = 200 }

static var _catalog: Array = []
static var _by_key := {}
static var _src := {}            ## glb path -> instance kept off-tree (meshes are copied from it)
static var _mats := {}           ## source material / goon key -> material for the player


# ───────────── catalog ─────────────

static func catalog() -> Array:
	if _catalog.is_empty():
		_build_catalog()
	return _catalog


static func item(key: String) -> Dictionary:
	catalog()
	return _by_key.get(key, {})


static func slot_label(slot: String) -> String:
	for s in SLOTS:
		if s[0] == slot:
			return s[1]
	return slot.to_upper()


static func _add(it: Dictionary) -> void:
	_catalog.append(it)
	_by_key[it.key] = it


static func _build_catalog() -> void:
	var kit: Dictionary = (load(KIT_JSON) as JSON).data
	for slot in KIT_SLOTS:
		var items: Dictionary = kit.slots[slot]
		for id in items:
			_add({ key = "kit:%s/%s" % [slot, id], src = "kit", slot = slot, id = id, name = items[id].name,
					from = "Yours", price = 0 })
	# bosses: every manifest next to the boss models, in level order
	var files := Array(ResourceLoader.list_directory(BOSS_DIR)).filter(func(f): return String(f).begins_with("NN_chr_boss_") and String(f).ends_with(".json"))
	files.sort()
	for f in files:
		var m: Dictionary = (load(BOSS_DIR + f) as JSON).data
		var lvl: String = m.get("level", "")
		var n := int(lvl.get_slice("_L", 1)) if lvl.contains("_L") else 1
		for iid: String in m.items:
			var src: Dictionary = m.items[iid]
			var cat := iid.get_slice("/", 0)
			if not BOSS_SLOT.has(cat):
				continue                                   # props (megaphone, cane, torch ...) are weapons, not clothes
			var slot: String = BOSS_SLOT[cat]
			var hides := []
			for r in src.get("hides_body_roles", []):
				if ROLE_REGION.has(r):
					hides.append(ROLE_REGION[r])
			var price := snappedi(roundi(float(BOSS_PRICE.get(slot, 500)) * (1.0 + 0.12 * (n - 1))), 50)
			_add({ key = "boss:%s:%s" % [lvl, iid], src = "boss", slot = slot, id = iid, name = src.name,
					from = m.get("boss", "Boss"), level = lvl, path = BOSS_DIR + String(f).get_basename() + ".glb",
					meshes = (src.meshes as Dictionary).keys(), hides = hides, price = price })
	# goons: only what the player kit doesn't have already
	var g := GoonGen.manifest()
	for cat in ["top", "bottom", "shoes", "gear", "armor"]:
		for gid: String in g.categories[cat]:
			var src: Dictionary = g.categories[cat][gid]
			if (src.get("meshes", []) as Array).is_empty():
				continue                                   # painted-only pieces (the balaclava) need the goon's head
			var slot: String = cat if cat in ["top", "bottom", "shoes"] else GOON_SLOT.get(gid, "")
			if slot == "" or (slot in KIT_SLOTS and (kit.slots[slot] as Dictionary).has(gid)):
				continue
			var hides := []
			for mn: String in src.meshes:
				var word := mn.get_slice(".", 0).get_slice("_", mn.get_slice(".", 0).get_slice_count("_") - 1)
				if GOON_REGION.has(word) and not hides.has(GOON_REGION[word]):
					hides.append(GOON_REGION[word])
			_add({ key = "goon:%s/%s" % [cat, gid], src = "goon", slot = slot, id = gid, cat = cat, name = src.name,
					from = "Street goons", path = GOON_GLB, meshes = src.meshes, hides = hides,
					layer = src.get("layer", ""), colors = src.get("defaults", {}), price = GOON_PRICE.get(slot, 150) })


# ───────────── ownership ─────────────

static func _closet() -> Dictionary:
	if not (GameData.save.get("closet") is Dictionary):
		GameData.save["closet"] = {}
	return GameData.save["closet"]


static func _outfit() -> Dictionary:
	if not (GameData.save.get("outfit") is Dictionary):
		GameData.save["outfit"] = {}
	return GameData.save["outfit"]


## "owned" | "found" | "" (not in your closet yet). Kit pieces are always owned.
static func state(key: String) -> String:
	if key.begins_with("kit:"):
		return "owned"
	return String(_closet().get(key, ""))


## The items to list in the closet: kit pieces and everything found or owned, in SLOTS order.
static func visible_items() -> Array:
	var out := []
	for s in SLOTS:
		for it in catalog():
			if it.slot == s[0] and state(it.key) != "":
				out.append(it)
	return out


## Puts pieces in the closet as "found" (after a run). Returns the ones that are new.
static func add_found(keys: Array) -> Array:
	var c := _closet()
	var fresh := []
	for k in keys:
		if item(k).is_empty():
			continue
		if not c.has(k):
			c[k] = "found"
			fresh.append(item(k))
	if not fresh.is_empty():
		GameData.save_soon()
	return fresh


static func buy(key: String) -> bool:
	var it := item(key)
	var cash := int(GameData.save.get("cash", 0))
	if it.is_empty() or state(key) != "found" or cash < int(it.price):
		return false
	GameData.save["cash"] = cash - int(it.price)
	_closet()[key] = "owned"
	GameData.save_soon()
	return true


## What is worn in a closet slot: a key, or "" (nothing / shop jewelry).
static func worn(slot: String) -> String:
	var o: String = _outfit().get(slot, "")
	if o != "" and state(o) == "owned":
		return o
	if slot in KIT_SLOTS:
		var look: Dictionary = GameData.save.get("look", {})
		var l: Variant = look.get(slot)
		var id := ""
		if l is Dictionary:
			id = String(l.get("id", ""))
		if id == "" or not _by_key.has("kit:%s/%s" % [slot, id]):
			var d: Variant = PlayerBody.DEFAULT_LOOK[slot]
			id = String(d.id)
		return "kit:%s/%s" % [slot, id]
	return ""


static func wear(key: String) -> void:
	var it := item(key)
	if it.is_empty() or state(key) != "owned":
		return
	var slot: String = it.slot
	if it.src == "kit":
		_outfit().erase(slot)
		if not (GameData.save.get("look") is Dictionary):
			GameData.save["look"] = {}
		var look: Dictionary = GameData.save["look"]
		if slot == "hair":
			var old: Variant = look.get("hair", {})
			look["hair"] = { "id": it.id, "color": old.get("color", "#0d0b0a") if old is Dictionary else "#0d0b0a" }
		else:
			look[slot] = { "id": it.id, "colors": null }
	else:
		_outfit()[slot] = key
		if slot in JEWEL_SLOTS:
			(GameData.save["equip"] as Dictionary).erase(slot)       # one piece per slot: the shop piece comes off
	GameData.save_soon()


## Take a boss / goon piece off. Clothing slots go back to the look's kit piece.
static func take_off(slot: String) -> void:
	_outfit().erase(slot)
	GameData.save_soon()


## Boss / goon pieces worn, for the drip bonus (+4 % rep each, like jewelry).
static func worn_extras() -> int:
	var n := 0
	for slot in _outfit():
		if state(_outfit()[slot]) == "owned":
			n += 1
	return n


# ───────────── drops ─────────────

## Everything a level's boss wears that the player can wear (level id "usa_L01").
static func boss_keys(level_id: String) -> Array:
	var out := []
	for it in catalog():
		if it.src == "boss" and it.level == level_id:
			out.append(it.key)
	return out


## A downed goon's drop: a piece he wears that isn't in the closet yet (GOON_DROP_CHANCE), or "".
static func goon_drop(look: Dictionary, skip: Array = []) -> String:
	if look.is_empty() or randf() >= GOON_DROP_CHANCE:
		return ""
	var pool := []
	for cat in ["top", "bottom", "shoes"]:
		var w: Variant = look.get(cat)
		if w is Dictionary:
			pool.append("goon:%s/%s" % [cat, w.get("id", "")])
	for cat in ["gear", "armor"]:
		for w in look.get(cat, []):
			pool.append("goon:%s/%s" % [cat, w.get("id", "")])
	pool = pool.filter(func(k): return not item(k).is_empty() and state(k) == "" and not skip.has(k))
	return "" if pool.is_empty() else pool[randi() % pool.size()]


# ───────────── fitting on the player kit ─────────────

## Copies a boss / goon piece onto a player kit skeleton. Returns { meshes: [MeshInstance3D], fp: [MeshInstance3D],
## hides: [region] } or {} if it can't be built. skin: the player's skin colour (goon pieces paint bare skin with it).
static func build_piece(key: String, skeleton: Skeleton3D, skin: String) -> Dictionary:
	var it := item(key)
	if it.is_empty() or it.src == "kit" or skeleton == null:
		return {}
	if not _src.has(it.path):
		var ps := load(it.path) as PackedScene
		if ps == null:
			push_warning("Closet: can't load %s" % it.path)
			return {}
		_src[it.path] = ps.instantiate()
	var root: Node = _src[it.path]
	var mat: Material = _goon_material(it, root, skin) if it.src == "goon" else null
	var out := { meshes = [], fp = [], hides = it.hides }
	for mname: String in it.meshes:
		var src := root.find_child(mname.replace(".", "_"), true, false) as MeshInstance3D
		if src == null:
			continue
		# offset from the bone: the mesh's transforms up to its BoneAttachment3D
		var rel := Transform3D.IDENTITY
		var n: Node = src
		var bone := ""
		while n != null and n != root:
			if n is BoneAttachment3D:
				bone = (n as BoneAttachment3D).bone_name
				break
			rel = (n as Node3D).transform * rel
			n = n.get_parent()
		var bi := skeleton.find_bone(bone)
		if bi < 0:
			continue
		var ride := bone
		for part in ["upperarm", "forearm"]:
			if bone.begins_with(part + ".") and skeleton.find_bone(part + "_def." + bone.get_slice(".", 1)) >= 0:
				ride = part + "_def." + bone.get_slice(".", 1)
		var ri := skeleton.find_bone(ride)
		var xf := skeleton.get_bone_global_rest(ri).affine_inverse() * skeleton.get_bone_global_rest(bi) * rel
		var att := skeleton.get_node_or_null("EXT_" + ride.replace(".", "_")) as BoneAttachment3D
		if att == null:
			att = BoneAttachment3D.new()
			att.name = "EXT_" + ride.replace(".", "_")
			att.bone_name = ride
			skeleton.add_child(att)
		var mi := MeshInstance3D.new()
		mi.name = "EXT_%s" % mname.replace(".", "_")
		mi.mesh = src.mesh
		mi.transform = xf
		mi.cast_shadow = src.cast_shadow
		mi.material_override = mat if mat else _boss_material(src.get_active_material(0))
		att.add_child(mi)
		out.meshes.append(mi)
		if bone.begins_with("upperarm.") or bone.begins_with("forearm.") or bone.begins_with("hand."):
			out.fp.append(mi)
	return out if not (out.meshes as Array).is_empty() else {}


## Boss pieces keep their own painted atlas (lighting baked in), sampled smoothly like the boss himself, but with no
## self-light (the hideout lights you) and the viewmodel switch for first person.
static func _boss_material(src: Material) -> Material:
	if src == null:
		return null
	if not _mats.has(src):
		var sm := ShaderMaterial.new()
		sm.shader = SMOOTH_VM
		var tex: Texture2D = null
		if src is ShaderMaterial:
			tex = src.get_shader_parameter("albedo_tex")
		elif src is BaseMaterial3D:
			tex = src.albedo_texture
		sm.set_shader_parameter("albedo_tex", tex)
		sm.set_shader_parameter("snap_amount", 0.0)
		sm.set_shader_parameter("self_lit", 0.0)
		_mats[src] = sm
	return _mats[src]


## Goon pieces: the goon kit material with an atlas holding just this piece's paint layer, in its default colours.
static func _goon_material(it: Dictionary, root: Node, skin: String) -> Material:
	var mk := "%s|%s" % [it.key, skin]
	if _mats.has(mk):
		return _mats[mk]
	var any := root.find_children("*", "MeshInstance3D", true, false)
	if any.is_empty():
		return null
	var m := ((any[0] as MeshInstance3D).get_active_material(0)).duplicate()
	PS2VM.convert(m)
	if it.layer != "":
		var sz: Array = GoonGen.manifest().atlas.size
		var tex := KitBaker.bake(GoonBody.LAYER_DIR, Vector2i(sz[0], sz[1]), [[it.layer, it.colors]], skin)
		(m as ShaderMaterial).set_shader_parameter("albedo_tex", tex)
	_mats[mk] = m
	return m
