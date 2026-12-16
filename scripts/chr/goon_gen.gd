class_name GoonGen
extends RefCounted
## Goon look generator: archetype + seed → look dictionary, plus the rules that turn a look into visible meshes and a
## bake layer list. Port of BlenderFiles/tools/goon_gen.py (generate, goon_visible, goon_layers): same look dict, same
## rules, same manifest (art/chr/NN_chr_goon_kit.json).
##
## Determinism (decision A, 2026-12-04): Godot's own RandomNumberGenerator, seeded from a hash of "<archetype>:<seed>".
## The same seed always gives the same goon in Godot, but NOT the same goon as the Blender preview with that seed
## (Python's random can't be reproduced bit for bit). The 35 presets in the manifest are fixed looks either way.
##
## Like a Unity static utility class: no node, call GoonGen.generate("gunner", 3).

const MANIFEST_PATH := "res://art/chr/NN_chr_goon_kit.json"
const CHANNELS := ["R", "G", "B"]

static var _manifest: Dictionary = {}


## The goon kit manifest (loaded once).
static func manifest() -> Dictionary:
	if _manifest.is_empty():
		var j: JSON = load(MANIFEST_PATH)
		_manifest = j.data
	return _manifest


static func archetypes() -> Array:
	return manifest().archetypes.keys()


## Ready-made look by preset id ("goon_00" … "riot_04"): {look, atlas (res path), visible}.
static func preset(id: String) -> Dictionary:
	for p in manifest().presets:
		if p.id == id:
			return p
	return {}


## Python's truthiness for `x or default`: empty dict / list / string / null count as false.
static func _or(v: Variant, fallback: Variant) -> Variant:
	if v == null:
		return fallback
	if (v is Dictionary or v is Array or v is String) and v.is_empty():
		return fallback
	return v


static func _choice(rng: RandomNumberGenerator, pool: Array) -> Variant:
	return pool[rng.randi_range(0, pool.size() - 1)]


## Prototype _cols(): one colour per channel the item uses or the rule names; rule values are a hex or a list.
static func _cols(rng: RandomNumberGenerator, item: Dictionary, rule: Dictionary, m: Dictionary) -> Dictionary:
	var out := {}
	var ch_used: Dictionary = item.get("channels", {})
	for ch in CHANNELS:
		if not ch_used.has(ch) and not rule.has(ch):
			continue
		var v: Variant = rule.get(ch)
		out[ch] = v if v is String else _choice(rng, _or(v, m.palettes.cloth))
	return out


## Seeded goon of one archetype. Same archetype + seed = same goon, on any machine.
static func generate(arch_id: String, seed_value: int, m: Dictionary = {}) -> Dictionary:
	if m.is_empty():
		m = manifest()
	var A: Dictionary = m.archetypes[arch_id]
	var cats: Dictionary = m.categories
	var F: Dictionary = m.face
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s:%d" % [arch_id, seed_value])
	var colors: Dictionary = A.get("colors", {})
	var look := {
		archetype = arch_id, seed = seed_value,
		skin = _choice(rng, m.palettes.skin),
		head = _choice(rng, A.get("heads", cats.head.keys())),
		build = _choice(rng, A.builds),
	}
	var hair_pal: Array = m.palettes.hair
	var hc: String = _choice(rng, hair_pal.slice(0, 7) if rng.randf() < 0.85 else hair_pal)
	look.hair = { id = _choice(rng, A.get("hair", cats.hair.keys())), color = hc }
	look.face = {
		eyes = _choice(rng, F.eyes.shapes), brows = _choice(rng, F.brows.shapes), mouth = _choice(rng, F.mouth.shapes),
		facial_hair = _choice(rng, F.facial_hair.options),
		scar = _choice(rng, F.scar.options + ["none", "none"]),
		tattoo = _choice(rng, F.tattoo.options + ["none", "none", "none"]),
		bruise = "none", mood = "angry",
	}
	for cat in ["top", "bottom", "shoes"]:
		var iid: String = _choice(rng, A[cat])
		look[cat] = { id = iid, colors = _cols(rng, cats[cat][iid], colors.get(cat, {}), m) }
	var hid: String = _choice(rng, A.get("hands", ["bare"]))
	look.hands = { id = hid, colors = _cols(rng, cats.hands[hid], {}, m) }
	var taken := {}
	look.gear = []
	look.armor = []
	var arm_cols: Variant = null
	for cat in ["armor", "gear"]:                      # armor first: it claims slots before gear
		for entry: Dictionary in A.get(cat, []):       # entry = {pick: [ids], p: chance}
			if rng.randf() > entry.get("p", 1.0):
				continue
			var opts := []
			for i: String in entry.pick:
				var free := true
				for s in cats[cat][i].slots:
					if taken.has(s):
						free = false
				if free:
					opts.append(i)
			if opts.is_empty():
				continue
			var iid: String = _choice(rng, opts)
			var it: Dictionary = cats[cat][iid]
			for s in it.slots:
				taken[s] = true
			var c := {}
			if cat == "armor":                         # one colour set for all armor (pieces share tiles)
				if arm_cols == null:
					arm_cols = _cols(rng, { channels = { R = 1, G = 1, B = 1 } }, colors.get("armor", {}), m)
				for k in arm_cols:
					if it.channels.has(k):
						c[k] = arm_cols[k]
			else:
				c = _cols(rng, it, colors.get(iid, {}), m)
			look[cat].append({ id = iid, colors = c })
	var excl := {}
	for cat in ["gear", "armor"]:
		for w in look[cat]:
			for t in cats[cat][w.id].get("excludes_tops", []):
				excl[t] = true
	if excl.has(look.top.id):                          # e.g. no puffer vest under chest armor
		var tops := (A.top as Array).filter(func(t): return not excl.has(t))
		var iid: String = _choice(rng, tops)
		look.top = { id = iid, colors = _cols(rng, cats.top[iid], colors.get("top", {}), m) }
	look.gore = []
	look.blood = "none"
	return look


## A goon of an archetype dressed in a level's look pool (manifest level_looks, written by goon_gear_usa.py): port of
## goon_gen.py generate_level(). level = "usa_L03" etc.; role = a sub-pool ("bodyguards" in usa_L06: always applied).
## The archetype's armor stays (armor_swap can change a piece: L03 helmets become welding masks); the level's gear
## wins its slot over the archetype's own gear. Same determinism rule as generate(): Godot's RNG, own seed string.
static func generate_level(arch_id: String, seed_value: int, level: String, role := "", m: Dictionary = {}) -> Dictionary:
	if m.is_empty():
		m = manifest()
	var look := generate(arch_id, seed_value, m)
	var LL: Dictionary = m.get("level_looks", {}).get(level, {})
	if LL.is_empty():
		return look
	if role != "" and LL.has(role):
		LL = LL.duplicate()
		LL.merge(LL[role], true)
		LL.p = 1.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash("%s:%d:%s" % [arch_id, seed_value, level])
	var cats: Dictionary = m.categories
	if rng.randf() > float(LL.get("p", 0.0)):
		return look
	var cols: Dictionary = LL.get("colors", {})
	for cat in ["top", "bottom", "shoes"]:
		if not (LL.get(cat, []) as Array).is_empty():
			var iid: String = _choice(rng, LL[cat])
			look[cat] = { id = iid, colors = _cols(rng, cats[cat][iid], cols.get(cat, {}), m) }
	if LL.get("match_bottom_to_top", false):
		look.bottom.colors = (look.top.colors as Dictionary).duplicate()
	if not (LL.get("hands", []) as Array).is_empty():
		var hid: String = _choice(rng, LL.hands)
		look.hands = { id = hid, colors = _cols(rng, cats.hands[hid], {}, m) }
	var swap: Dictionary = LL.get("armor_swap", {})
	for a in look.armor:
		if swap.has(a.id):
			var sw: String = swap[a.id]
			a.id = sw
			var keep := {}
			for k in a.colors:
				if cats.armor[sw].channels.has(k):
					keep[k] = a.colors[k]
			a.colors = keep
	var taken := _slots_taken(look, cats)
	var level_gear := []
	for entry: Dictionary in LL.get("gear", []):
		if rng.randf() > float(entry.get("p", 1.0)):
			continue
		var opts := []
		for i: String in entry.pick:
			var free := true
			for sl in cats.gear[i].slots:
				if taken.has(sl):
					free = false
			if free:
				opts.append(i)
		if opts.is_empty():                              # the level look wins over the archetype's own gear in that slot
			opts = (entry.pick as Array).duplicate()
			var want := {}
			for i in opts:
				for sl in cats.gear[i].slots:
					want[sl] = true
			look.gear = (look.gear as Array).filter(func(w):
				for sl in cats.gear[w.id].slots:
					if want.has(sl):
						return false
				return true)
			var blocked := false
			for w in look.armor:
				for sl in cats.armor[w.id].slots:
					if want.has(sl):
						blocked = true
			if blocked:
				continue
			taken = _slots_taken(look, cats)
		var iid: String = _choice(rng, opts)
		for sl in cats.gear[iid].slots:
			taken[sl] = true
		level_gear.append({ id = iid, colors = _cols(rng, cats.gear[iid], cols.get(iid, {}), m) })
	look.gear += level_gear
	var excl := {}
	for cat in ["gear", "armor"]:
		for w in look[cat]:
			for t in cats[cat][w.id].get("excludes_tops", []):
				excl[t] = true
	if excl.has(look.top.id):
		var src: Array = LL.get("top", [])
		if src.is_empty():
			src = m.archetypes[arch_id].top
		var pool := src.filter(func(t): return not excl.has(t))
		if pool.is_empty():
			pool = ["tee"]
		var iid: String = _choice(rng, pool)
		look.top = { id = iid, colors = _cols(rng, cats.top[iid], cols.get("top", {}), m) }
	look.level = level
	return look


static func _slots_taken(look: Dictionary, cats: Dictionary) -> Dictionary:
	var taken := {}
	for c in ["gear", "armor"]:
		for w in look[c]:
			for sl in cats[c][w.id].slots:
				taken[sl] = true
	return taken


## Mesh names to show for this look (goon_visible()). Returned as a set: {name: true}.
static func visible(look: Dictionary, m: Dictionary = {}) -> Dictionary:
	if m.is_empty():
		m = manifest()
	var cats: Dictionary = m.categories
	var show := {}
	for n in m.base.meshes:
		show[n] = true
	for cat in ["top", "bottom", "shoes"]:
		for n in cats[cat][look[cat].id].meshes:
			show[n] = true
	for n in cats.head[look.head].meshes:
		show[n] = true
	var worn := []
	for cat in ["gear", "armor"]:
		for w in look.get(cat, []):
			worn.append(cats[cat][w.id])
	var hair: Dictionary = cats.hair[look.hair.id]
	var hair_m := {}
	for n in hair.meshes:
		hair_m[n] = true
	for it in worn:
		if it.get("hides_hair", false):
			for n in hair.get("hide_under_hat", []):
				hair_m.erase(n)
	show.merge(hair_m)
	for it in worn:
		for n in it.meshes:
			show[n] = true
	for it in worn:
		for n in it.get("hides_meshes", []):
			show.erase(n)
	var gore: Dictionary = cats.get("gore", {})
	for part in look.get("gore", []):
		if gore.has(part):
			for n in gore[part].meshes:
				show[n] = true
	return show


## Bake layers for this look, in the manifest's layer_order (goon_layers()): [[path, {R, G, B}], ...].
static func layers(look: Dictionary, m: Dictionary = {}) -> Array:
	if m.is_empty():
		m = manifest()
	var f: Dictionary = look.face
	var mood: String = f.get("mood", "angry")
	var hc: String = look.hair.color
	var cats: Dictionary = m.categories
	var groups := { mask = [], headwear = [], gear = [], armor = [] }
	for c in ["gear", "armor"]:
		for w in look.get(c, []):
			var it: Dictionary = cats[c][w.id]
			if it.get("layer"):
				groups[it.get("layer_group", c)].append([it.layer, _or(w.get("colors"), it.defaults)])
	var hands: Dictionary = look.get("hands", { id = "bare" })
	var hi: Dictionary = cats.hands[hands.id]
	var hand_layers := [["base/hands", {}]]
	if hi.get("layer"):
		hand_layers.append([hi.layer, _or(hands.get("colors"), hi.defaults)])
	var seq := {
		skin = [["base/skin", {}], ["gore/caps", {}]],
		hands = hand_layers,
		tattoo = [["face/tattoo_" + f.tattoo, {}]] if f.get("tattoo", "none") != "none" else [],
		hair = [[cats.hair[look.hair.id].layer, { R = hc }]],
		facial_hair = [["face/fhair_" + f.facial_hair, { R = hc }]] if f.get("facial_hair", "none") != "none" else [],
		eyes = [["face/eyes_%s_%s" % [f.eyes, mood], {}]],
		brows = [["face/brows_%s_%s" % [f.brows, mood], { R = hc }]],
		mouth = [["face/mouth_%s_%s" % [f.mouth, mood], {}]],
		scar = [["face/scar_" + f.scar, {}]] if f.get("scar", "none") != "none" else [],
		bruise = [["face/bruise_" + f.bruise, {}]] if f.get("bruise", "none") != "none" else [],
		mask = groups.mask,
		top = [[cats.top[look.top.id].layer, look.top.colors]],
		bottom = [[cats.bottom[look.bottom.id].layer, look.bottom.colors]],
		shoes = [[cats.shoes[look.shoes.id].layer, look.shoes.colors]],
		headwear = groups.headwear, gear = groups.gear, armor = groups.armor,
		blood = [["gore/blood_" + look.blood, {}]] if look.get("blood", "none") != "none" else [],
	}
	var out := []
	for k in m.layer_order:
		for l in seq.get(k, []):
			if l[0]:
				out.append(l)
	return out

