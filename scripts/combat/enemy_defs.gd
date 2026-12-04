class_name EnemyDefs
extends RefCounted
## Enemy definitions, copied from game.js (ETYPES, SPAR). Same numbers, snake_case keys.
## windup is [min, max] ms; dmg / post = damage and posture per hit; parry_post = posture they take when parried;
## regen = posture recovered per second; reach in metres; scale = body size; combo = hits per attack, picked at random;
## guards = holds a guard while approaching; armor = hits don't interrupt; unblock = chance the last hit is red.
## archetype = the goon kit type (art/chr/NN_chr_goon_kit.json) that dresses it; defs without one use the box body.
## body / limb / fist / head / acc = the prototype's box colours (box body only).

const SPAR := {
	name = "Sparring partner", sub = "NO DAMAGE · PRACTICE YOUR READS", hp = 120.0, posture = 80.0, marks = 999,
	windup = [650.0, 900.0], active = 95.0, recover = 480.0, dmg = 0.0, post = 16.0, parry_post = 26.0, regen = 10.0,
	speed = 2.6, combo_max = 2, feint = 0.15, unblock = 0.1, guard_adapt = 0.35, reach = 2.1, scale = 1.0,
	body = "#f4a261", limb = "#1c1a1f", fist = "#f2ead8", head = "#1c1a1f", acc = "#f2ead8", practice = true,
}

const GOON := {
	name = "Goon", archetype = "goon", hp = 28.0, posture = 32.0, speed = 3.2, windup = [640.0, 840.0], active = 90.0,
	recover = 430.0, dmg = 10.0, post = 14.0, parry_post = 26.0, regen = 10.0, reach = 2.0, scale = 1.0,
	combo = [1, 1, 1, 2], guards = false, armor = false, unblock = 0.0, grabbable = true, rep = 100, cash = [10, 40],
	body = "#f2ead8", limb = "#1c1a1f", fist = "#1c1a1f", head = "#1c1a1f", acc = "#e63946",
}

const BLOCKER := {
	name = "Blocker", archetype = "blocker", hp = 34.0, posture = 42.0, speed = 3.0, windup = [580.0, 780.0],
	active = 90.0, recover = 400.0, dmg = 11.0, post = 15.0, parry_post = 22.0, regen = 12.0, reach = 2.0, scale = 1.03,
	combo = [1, 2, 2], guards = true, armor = false, unblock = 0.0, grabbable = true, rep = 150, cash = [20, 50],
	body = "#7ec8e3", limb = "#1c1a1f", fist = "#1c1a1f", head = "#1c1a1f", acc = "#f2ead8",
}

## Gun AI isn't ported yet: gunners hold their pistol and fight like goons up close (prototype: melee under 1.9 m).
const GUNNER := {
	name = "Gunner", archetype = "gunner", hp = 26.0, posture = 28.0, speed = 3.0, windup = [700.0, 900.0],
	active = 90.0, recover = 450.0, dmg = 8.0, post = 12.0, parry_post = 30.0, regen = 10.0, reach = 1.9, scale = 1.0,
	combo = [1], guards = false, armor = false, unblock = 0.0, grabbable = true, rep = 150, gun = "pistol",
	cash = [30, 70], body = "#3d5a80", limb = "#1c1a1f", fist = "#1c1a1f", head = "#1c1a1f", acc = "#e63946",
}

const SHOTGUNNER := {
	name = "Shotgunner", archetype = "shotgunner", hp = 36.0, posture = 34.0, speed = 2.8, windup = [700.0, 900.0],
	active = 90.0, recover = 450.0, dmg = 9.0, post = 12.0, parry_post = 28.0, regen = 10.0, reach = 1.9, scale = 1.05,
	combo = [1], guards = false, armor = false, unblock = 0.0, grabbable = true, rep = 220, gun = "shotgun",
	cash = [50, 100], body = "#6b4f2c", limb = "#1c1a1f", fist = "#1c1a1f", head = "#1c1a1f", acc = "#ffd166",
}

const BRUISER := {
	name = "Bruiser", archetype = "bruiser", hp = 70.0, posture = 60.0, speed = 2.5, windup = [740.0, 940.0],
	active = 110.0, recover = 620.0, dmg = 16.0, post = 22.0, parry_post = 18.0, regen = 8.0, reach = 2.2, scale = 1.22,
	combo = [1, 1, 2], guards = false, armor = true, unblock = 0.35, grabbable = false, rep = 300, cash = [60, 120],
	native_build = "heavy",   # always heavy: its prototype numbers are already the heavy ones (build multipliers ×1)
	body = "#f2ead8", limb = "#3b0d11", fist = "#3b0d11", head = "#3b0d11", acc = "#ffd166",
}

## NOT in the prototype: the goon kit adds two armored types. Their base stats are the goon's / blocker's; what makes
## them different is the armor they wear (ARMOR below: pieces soak hits and break off first).
const GOON_ARMORED := {
	name = "Armored goon", archetype = "goon_armored", hp = 28.0, posture = 32.0, speed = 3.2,
	windup = [640.0, 840.0], active = 90.0, recover = 430.0, dmg = 10.0, post = 14.0, parry_post = 26.0, regen = 10.0,
	reach = 2.0, scale = 1.0, combo = [1, 1, 1, 2], guards = false, armor = false, unblock = 0.0,
	grabbable = true, rep = 140, cash = [15, 45],
	body = "#f2ead8", limb = "#1c1a1f", fist = "#1c1a1f", head = "#1c1a1f", acc = "#7a7a80",
}

const RIOT := {
	name = "Riot goon", archetype = "riot", hp = 34.0, posture = 42.0, speed = 3.0, windup = [580.0, 780.0],
	active = 90.0, recover = 400.0, dmg = 11.0, post = 15.0, parry_post = 22.0, regen = 12.0, reach = 2.0, scale = 1.05,
	combo = [1, 2, 2], guards = true, armor = false, unblock = 0.0, grabbable = true, rep = 250,
	cash = [30, 70], body = "#1c1b20", limb = "#1c1a1f", fist = "#1c1a1f", head = "#1c1a1f", acc = "#e9b949",
}

## By archetype id (matches the kit's archetypes).
const BY_TYPE := {
	goon = GOON, blocker = BLOCKER, gunner = GUNNER, shotgunner = SHOTGUNNER, bruiser = BRUISER,
	goon_armored = GOON_ARMORED, riot = RIOT,
}

# ───────────── NOT in the prototype (added 2026-12-04): builds, armor, level mix ─────────────

## Body builds change health and fighting style on top of the type's numbers. Multipliers: hp, posture, speed, windup,
## recover, dmg, post (posture damage dealt), knock (how far hits push them). combo_add: hits added to each combo
## (clamped 1..4). dir: chance of each attack direction (L hook, R hook, S straight; prototype = equal).
## feint_add / unblock_add: added chances. shrug: straights don't stagger them (only hooks and punishes do).
##   lean     — fragile and fast: quick 2-3 hit flurries, mostly straights, the odd feint.
##   standard — the type's prototype numbers.
##   heavy    — soaks hits, slow wind-ups, big single hooks, more red unblockables, shrugs off jabs.
const BUILDS := {
	lean = { hp = 0.75, posture = 0.85, speed = 1.15, windup = 0.85, recover = 0.85, dmg = 0.8, post = 0.8,
			knock = 1.3, combo_add = 1, dir = { L = 0.2, R = 0.2, S = 0.6 }, feint_add = 0.1, unblock_add = 0.0, shrug = false },
	standard = { hp = 1.0, posture = 1.0, speed = 1.0, windup = 1.0, recover = 1.0, dmg = 1.0, post = 1.0,
			knock = 1.0, combo_add = 0, dir = {}, feint_add = 0.0, unblock_add = 0.0, shrug = false },
	heavy = { hp = 1.6, posture = 1.4, speed = 0.8, windup = 1.2, recover = 1.15, dmg = 1.3, post = 1.35,
			knock = 0.5, combo_add = -1, dir = { L = 0.4, R = 0.4, S = 0.2 }, feint_add = 0.0, unblock_add = 0.15, shrug = true },
}

## Armor pieces soak hits at their height and break off first; damage left over goes through. hp = what the piece
## absorbs; heights = 0 high, 1 mid, 2 low; guard = bracers: while intact they take the blocked posture instead of the goon.
## When several pieces cover a height, the first one worn takes the hits.
const ARMOR := {
	helmet = { hp = 24.0, heights = [0] }, hockey_mask = { hp = 14.0, heights = [0] },
	vest_plate = { hp = 36.0, heights = [1] }, vest_junk = { hp = 20.0, heights = [1] }, shoulders = { hp = 16.0, heights = [1] },
	knee_pads = { hp = 12.0, heights = [2] }, shin_guards = { hp = 14.0, heights = [2] },
	bracers = { hp = 16.0, heights = [], guard = true }, bracers_tape = { hp = 10.0, heights = [], guard = true },
}

## Which goons each level sends. waves = the prototype's LEVELS waves, unchanged. New on top: upgrade = chance a goon
## becomes an armored goon / a blocker becomes a riot goon; builds = weights for lean / standard / heavy (limited to
## the builds the type's kit allows: bruisers are always heavy, blockers never lean).
const LEVELS := [
	{ name = "The Gully", waves = [{ goon = 3 }, { goon = 3, gunner = 1 }, { goon = 3, gunner = 1, shotgunner = 1 }],
		upgrade = { goon = ["goon_armored", 0.0], blocker = ["riot", 0.0] }, builds = { lean = 4, standard = 5, heavy = 1 } },
	{ name = "Corner Store Row", waves = [{ goon = 3, gunner = 1 }, { goon = 3, blocker = 2 }, { goon = 2, blocker = 1, gunner = 1, shotgunner = 1 }],
		upgrade = { goon = ["goon_armored", 0.0], blocker = ["riot", 0.0] }, builds = { lean = 3, standard = 5, heavy = 2 } },
	{ name = "Fire Escapes", waves = [{ goon = 3, blocker = 1, gunner = 1 }, { goon = 2, blocker = 2, bruiser = 1 }, { goon = 3, gunner = 2 }, { goon = 2, blocker = 2, bruiser = 1, shotgunner = 1 }],
		upgrade = { goon = ["goon_armored", 0.2], blocker = ["riot", 0.0] }, builds = { lean = 3, standard = 4, heavy = 3 } },
	{ name = "The Yards", waves = [{ goon = 3, blocker = 2, gunner = 1 }, { goon = 3, blocker = 2, bruiser = 1, shotgunner = 1 }, { goon = 3, blocker = 2, gunner = 2 }, { goon = 3, blocker = 2, bruiser = 1, shotgunner = 1 }],
		upgrade = { goon = ["goon_armored", 0.3], blocker = ["riot", 0.15] }, builds = { lean = 2, standard = 4, heavy = 4 } },
	{ name = "The Crown", waves = [{ goon = 4, blocker = 2, gunner = 1 }, { goon = 3, blocker = 3, bruiser = 1, shotgunner = 1 }, { goon = 3, blocker = 2, bruiser = 1, gunner = 2 }, { goon = 4, blocker = 3, shotgunner = 1 }, { goon = 3, blocker = 3, bruiser = 2, gunner = 1 }],
		upgrade = { goon = ["goon_armored", 0.35], blocker = ["riot", 0.4] }, builds = { lean = 2, standard = 3, heavy = 5 } },
]


## A type's numbers with a build applied. Multipliers are relative to the type's native build (standard, or heavy
## for the bruiser), so a type at its native build keeps the prototype numbers exactly.
static func with_build(d: Dictionary, build: String) -> Dictionary:
	var nat: Dictionary = BUILDS[d.get("native_build", "standard")]
	var b: Dictionary = BUILDS.get(build, BUILDS.standard)
	var r := d.duplicate(true)
	r.build = build
	for k in ["hp", "posture", "speed", "recover", "dmg", "post"]:
		r[k] = float(d[k]) * float(b[k]) / float(nat[k])
	var wm: float = float(b.windup) / float(nat.windup)
	r.windup = [float(d.windup[0]) * wm, float(d.windup[1]) * wm]
	r.knock = float(b.knock) / float(nat.knock)
	var ca: int = int(b.combo_add) - int(nat.combo_add)
	var combo := []
	for n in d.get("combo", [1]):
		combo.append(clampi(int(n) + ca, 1, 4))
	r.combo = combo
	r.feint = maxf(0.0, float(d.get("feint", 0.0)) + float(b.feint_add) - float(nat.feint_add))
	r.unblock = maxf(0.0, float(d.get("unblock", 0.0)) + float(b.unblock_add) - float(nat.unblock_add))
	if build != d.get("native_build", "standard"):
		r.dir = b.dir
	r.shrug = b.shrug
	return r


## Type after the level's upgrade roll (goon → armored goon, blocker → riot goon).
static func level_type(level: int, base_type: String) -> String:
	var L: Dictionary = LEVELS[clampi(level, 1, LEVELS.size()) - 1]
	var up: Array = L.upgrade.get(base_type, [])
	return up[0] if up.size() > 0 and randf() < float(up[1]) else base_type


## Build for a type at a level: the level's weights, limited to the builds the type's kit allows.
static func level_build(level: int, type: String) -> String:
	var L: Dictionary = LEVELS[clampi(level, 1, LEVELS.size()) - 1]
	var allowed: Array = GoonGen.manifest().archetypes[BY_TYPE[type].archetype].builds
	var total := 0.0
	for b in L.builds:
		if b in allowed:
			total += float(L.builds[b])
	var r := randf() * total
	for b in L.builds:
		if b in allowed:
			r -= float(L.builds[b])
			if r <= 0.0:
				return b
	return allowed[0]


## A random goon from anywhere in a level's waves (for Spar's level mix): [type, build].
static func level_roll(level: int) -> Array:
	var L: Dictionary = LEVELS[clampi(level, 1, LEVELS.size()) - 1]
	var pool := []
	for w in L.waves:
		for t in w:
			for i in w[t]:
				pool.append(t)
	var t := level_type(level, pool.pick_random())
	return [t, level_build(level, t)]


const SKINS := ["#e0ac69", "#c68642", "#8d5524", "#f1c27d", "#6b4226"]
