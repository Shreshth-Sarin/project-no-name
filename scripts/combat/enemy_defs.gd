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
	welding_mask = { hp = 20.0, heights = [0] },        # L03 dress code (goon kit level_looks armor_swap), Dec 11
}

## The USA campaign (Dec 7, replaces the prototype's five retired levels). One new threat per level, so each level
## teaches one thing (see claude/NN_Progression_Plan.md, option A). Per level:
##   waves     areas A, B, C, then the boss court's crew (prototype wave format: type -> count)
##   upgrade   chance a goon becomes an armored goon / a blocker a riot goon
##   builds    weights for lean / standard / heavy (limited to the builds the type's kit allows)
##   armed     chance a goon / blocker walks out holding a melee weapon (WeaponDefs.ENEMY_MELEE)
##   max_alive goons on their feet at once, max_guns gunners aiming at once
##   attackers planned attack-token cap per level (not wired yet: the Max attackers setting still decides)
##   new       what the level introduces (first-encounter tip cards key off this)
## L01 is the tutorial level: goons only, knives and bats, no guns, no katanas, no heavy builds.
const LEVELS := [
	{ name = "Skid Row", new = ["goon", "knife", "bat"],
		waves = [{ goon = 2 }, { goon = 3 }, { goon = 4 }, { goon = 3 }],
		upgrade = { goon = ["goon_armored", 0.0], blocker = ["riot", 0.0] }, builds = { lean = 6, standard = 4, heavy = 0 },
		armed = { knife = 0.15, bat = 0.12 }, max_alive = 3, max_guns = 0, attackers = 2 },
	{ name = "Pier 52", new = ["blocker", "heavy build", "katana pickup"],
		waves = [{ goon = 3 }, { goon = 2, blocker = 1 }, { goon = 3, blocker = 2 }, { goon = 2, blocker = 1 }],
		upgrade = { goon = ["goon_armored", 0.0], blocker = ["riot", 0.0] }, builds = { lean = 4, standard = 5, heavy = 1 },
		armed = { knife = 0.15, bat = 0.15 }, max_alive = 3, max_guns = 0, attackers = 2 },
	{ name = "Chop Shop", new = ["gunner", "pistol", "rush stim"],
		waves = [{ goon = 3, blocker = 1 }, { goon = 2, gunner = 1 }, { goon = 3, blocker = 1, gunner = 1 }, { goon = 2, blocker = 1 }],
		upgrade = { goon = ["goon_armored", 0.0], blocker = ["riot", 0.0] }, builds = { lean = 3, standard = 5, heavy = 2 },
		armed = { knife = 0.15, bat = 0.15, katana = 0.03 }, max_alive = 4, max_guns = 1, attackers = 2 },
	{ name = "Corner Store", new = ["shotgunner", "shotgun"],
		waves = [{ goon = 3, gunner = 1 }, { goon = 2, blocker = 1, shotgunner = 1 }, { goon = 3, blocker = 1, gunner = 1, shotgunner = 1 }, { goon = 2, blocker = 1 }],
		upgrade = { goon = ["goon_armored", 0.0], blocker = ["riot", 0.0] }, builds = { lean = 3, standard = 4, heavy = 3 },
		armed = { knife = 0.18, bat = 0.15, katana = 0.05 }, max_alive = 4, max_guns = 1, attackers = 2 },
	{ name = "The El", new = ["bruiser", "armored goon", "iron stim"],
		waves = [{ goon = 3, blocker = 1 }, { goon = 2, bruiser = 1 }, { goon = 3, blocker = 1, gunner = 1, bruiser = 1 }, { goon = 2, bruiser = 1 }],
		upgrade = { goon = ["goon_armored", 0.25], blocker = ["riot", 0.0] }, builds = { lean = 2, standard = 4, heavy = 4 },
		armed = { knife = 0.18, bat = 0.18, katana = 0.06 }, max_alive = 4, max_guns = 1, attackers = 2 },
	{ name = "Rooftops", new = ["riot goon"],
		waves = [{ goon = 3, blocker = 2, gunner = 1 }, { goon = 2, blocker = 2, shotgunner = 1, bruiser = 1 }, { goon = 3, blocker = 2, gunner = 2, bruiser = 1 }, { goon = 2, blocker = 2 }],
		upgrade = { goon = ["goon_armored", 0.3], blocker = ["riot", 0.35] }, builds = { lean = 2, standard = 3, heavy = 5 },
		armed = { knife = 0.2, bat = 0.2, katana = 0.08 }, max_alive = 5, max_guns = 2, attackers = 2 },
	{ name = "The Hill", new = [],
		waves = [{ goon = 4, blocker = 2, gunner = 1 }, { goon = 3, blocker = 3, bruiser = 1, shotgunner = 1 }, { goon = 3, blocker = 2, bruiser = 2, gunner = 2 }, { goon = 2, blocker = 2, bruiser = 1 }],
		upgrade = { goon = ["goon_armored", 0.35], blocker = ["riot", 0.45] }, builds = { lean = 2, standard = 3, heavy = 5 },
		armed = { knife = 0.22, bat = 0.2, katana = 0.1 }, max_alive = 5, max_guns = 2, attackers = 3 },
]


static func level(level_number: int) -> Dictionary:
	return LEVELS[clampi(level_number, 1, LEVELS.size()) - 1]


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
@warning_ignore("shadowed_variable")
static func level_type(level: int, base_type: String) -> String:
	var L: Dictionary = LEVELS[clampi(level, 1, LEVELS.size()) - 1]
	var up: Array = L.upgrade.get(base_type, [])
	return up[0] if up.size() > 0 and randf() < float(up[1]) else base_type


## Build for a type at a level: the level's weights, limited to the builds the type's kit allows.
@warning_ignore("shadowed_variable")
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
@warning_ignore("shadowed_variable")
static func level_roll(level: int) -> Array:
	var L: Dictionary = LEVELS[clampi(level, 1, LEVELS.size()) - 1]
	var pool := []
	for w in L.waves:
		for t in w:
			for i in w[t]:
				pool.append(t)
	var t := level_type(level, pool.pick_random())
	return [t, level_build(level, t)]


## Chance a goon / blocker walks out holding a melee weapon: LEVELS[].armed (Dec 7). Parry or grab them to take it.
@warning_ignore("shadowed_variable")
static func level_melee(level: int, type: String) -> String:
	if not (type in ["goon", "blocker", "goon_armored", "riot"]):
		return ""
	var A: Dictionary = level(level).get("armed", {})
	var r := randf()
	for id in A:
		if r < float(A[id]):
			return id
		r -= float(A[id])
	return ""


## Bosses with their own model, by level ("<country>_L<nn>"); merged over the level's boss numbers (level_alley.gd).
## model = res path without extension: <model>.glb + <model>.json (base body + separate items, scripts/chr/boss_body.gd).
## fly_off = items knocked off during the fight (Enemy._fly_off_check): on "hp" = the hit that leaves him at that share
## of the current mark's health or lower, "hit" = nth hit that gets through his guard, "break" = nth posture break,
## "finisher" = nth finisher. NOT in the prototype.
## L02-L07 (Dec 11): the numbers are the design sheet's boss difficulty curve (Dec 10): marks, wind-up ms, feints,
## unblockables, HP per mark (hp), damage (dmg). Posture and speed keep the L01 boss numbers (not on the sheet).
## Gimmicks: only Sparks' blackout runs (LevelHazards); the others are listed in claude/NN_USA_Campaign_Assets.md.
const BOSSES := {
	# L01 (Dec 11): the sheet's curve (2 marks, was 3). With 2 marks the chain and jacket come off at the first
	# finisher with the grill, so his last mark is still fought in the tank top.
	"usa_L01": {
		model = "res://art/chr/NN_chr_boss_usa_L01_ronnie",
		marks = 2, windup = [520.0, 740.0], feint = 0.15, unblock = 0.1, hp = 160.0, dmg = 13.0,
		fly_off = [
			{ item = "face/visor", on = "hp", at = 0.6 },          # shades fly off once he is hurt
			{ item = "prop/megaphone", on = "break", at = 1 },     # drops the megaphone the first time his guard breaks
			{ item = "teeth/grill", on = "finisher", at = 1 },     # first mark: grill, chain and jacket
			{ item = "neck/r_chain", on = "finisher", at = 1 },
			{ item = "top/puffer", on = "finisher", at = 1 },      # last mark in his tank top
		],
	},
	"usa_L02": {
		model = "res://art/chr/NN_chr_boss_usa_L02_hook",
		marks = 2, windup = [500.0, 720.0], feint = 0.18, unblock = 0.12, hp = 170.0, dmg = 14.0,
		fly_off = [
			{ item = "teeth/pipe", on = "hit", at = 1 },            # first hit that gets through
			{ item = "hat/wool_cap", on = "hp", at = 0.6 },
			{ item = "prop/cargo_hook", on = "finisher", at = 2 },  # last finisher
		],
	},
	"usa_L03": {
		model = "res://art/chr/NN_chr_boss_usa_L03_sparks",
		marks = 2, windup = [480.0, 700.0], feint = 0.22, feint_blackout = 0.32, unblock = 0.14, hp = 180.0, dmg = 14.0,
		fly_off = [
			{ item = "hat/welding_mask", on = "break", at = 1 },
			{ item = "gloves/welding", on = "finisher", at = 1 },
			{ item = "prop/cutting_torch", on = "finisher", at = 2 },
		],
	},
	"usa_L04": {
		model = "res://art/chr/NN_chr_boss_usa_L04_cashbox",
		marks = 3, windup = [460.0, 680.0], feint = 0.25, unblock = 0.16, hp = 180.0, dmg = 15.0,
		fly_off = [
			{ item = "ear/pencil", on = "hit", at = 1 },
			{ item = "face/readers", on = "hp", at = 0.6 },
			{ item = "apron/store_apron", on = "finisher", at = 1 },
			{ item = "neck/cuban_chain", on = "finisher", at = 2 },
		],
	},
	"usa_L05": {
		model = "res://art/chr/NN_chr_boss_usa_L05_conductor",
		marks = 3, windup = [440.0, 660.0], feint = 0.28, unblock = 0.18, hp = 190.0, dmg = 16.0,
		fly_off = [
			{ item = "hat/conductor_cap", on = "break", at = 1 },
			{ item = "neck/whistle", on = "hp", at = 0.6 },
			{ item = "prop/signal_lantern", on = "finisher", at = 1 },
		],
	},
	"usa_L06": {
		model = "res://art/chr/NN_chr_boss_usa_L06_vic",
		marks = 3, windup = [420.0, 640.0], feint = 0.32, unblock = 0.2, hp = 200.0, dmg = 17.0,
		fly_off = [
			{ item = "rings/silver", on = "hit", at = 1 },
			{ item = "outer/overcoat", on = "break", at = 1 },      # the silk shirt shows once the coat is off
			{ item = "prop/shock_cane", on = "finisher", at = 1 },
		],
	},
	"usa_L07": {
		model = "res://art/chr/NN_chr_boss_usa_L07_commander",
		marks = 3, windup = [400.0, 620.0], feint = 0.35, unblock = 0.22, hp = 220.0, dmg = 18.0,
		fly_off = [
			{ item = "pin/flag_pin", on = "hit", at = 1 },
			{ item = "neck/tie", on = "break", at = 1 },
			{ item = "back/eagle_cape", on = "finisher", at = 1 },
			{ item = "prop/gold_pen", on = "finisher", at = 2 },
		],
	},
}

const SKINS := ["#e0ac69", "#c68642", "#8d5524", "#f1c27d", "#6b4226"]
