class_name WeaponDefs
extends RefCounted
## Weapons and guns, copied from game.js (WEAPONS, MV movesets, ANIMS, GUNS, MOVE_HELP). Same numbers.
## Weapons change what the three attack buttons do; they never add buttons (brief). Melee weapons break after `dur`
## hits; guns throw when empty.
##
## Player weapons (WEAPONS): kind, name, and
##   gun:   ammo, dmg (per pellet), rate (ms between shots), range (m), cone (rad), pellets
##   melee: dur (hits before it breaks), dmg / post (added to / multiplying the punch), speed (windup ×),
##          reach, bleed (knife), knock (bat), decap (katana)
## Movesets (MV): per weapon, the moves the buttons map to (pick_move()); each move has the prototype's timing
## (wu / act / rec ms), dmg, post, range, arc, max targets, anim (ANIMS keyframes), sfx, and extras:
##   hits = shank's three stabs (fractions of the active time), gbreak = bat SLAM breaks a guard,
##   unblock = katana IAI can't be blocked, dash = IAI dash speed, name = callout, knock = push.
## idle / guard: right-hand pose per stance [x, y, z, blade dx, dy, dz] in camera space (prototype arm camera).

const WEAPONS := {
	pistol = { kind = "gun", name = "PISTOL", ammo = 6, dmg = 14.0, rate = 260.0, range = 22.0, cone = 0.24, pellets = 1 },
	shotgun = { kind = "gun", name = "SHOTGUN", ammo = 2, dmg = 22.0, rate = 750.0, range = 9.0, cone = 0.45, pellets = 6 },
	knife = { kind = "melee", name = "KNIFE", dur = 10, dmg = 7.0, post = 0.6, speed = 0.72, reach = 0.0, bleed = true },
	bat = { kind = "melee", name = "BAT", dur = 7, dmg = 9.0, post = 1.9, speed = 1.25, reach = 0.35, knock = 2.2 },
	katana = { kind = "melee", name = "KATANA", dur = 12, dmg = 14.0, post = 1.1, speed = 1.0, reach = 0.9, decap = true },
}

const MV := {
	knife = {
		two = false, len = 0.36,
		stab = { wu = 55.0, act = 60.0, rec = 150.0, dmg = 11.0, post = 6.0, range = 2.1, arc = 0.45, max = 1, anim = "stab", sfx = "knife" },
		slash = { wu = 85.0, act = 85.0, rec = 200.0, dmg = 13.0, post = 9.0, range = 2.1, arc = 1.15, max = 2, anim = "slash", heavy = true, sfx = "knife" },
		ender = { wu = 60.0, act = 270.0, rec = 280.0, dmg = 9.0, post = 7.0, range = 2.25, arc = 0.55, max = 1, anim = "shank", hits = [0.0, 0.45, 0.9], name = "SHANK", sfx = "knife" },
		idle = [[0.15, -0.05, -0.42, -0.15, 0.3, -1.0], [0.17, -0.14, -0.46, -0.15, 0.25, -1.0], [0.18, -0.24, -0.48, -0.2, 0.15, -1.0]],
		guard = [0.07, 0.0, -0.36, -0.75, 0.55, -0.5],
	},
	bat = {
		two = true, len = 0.92, grip = 0.1,
		sweep = { wu = 230.0, act = 140.0, rec = 360.0, dmg = 18.0, post = 22.0, range = 2.5, arc = 1.7, max = 3, knock = 4.5, anim = "sweep", heavy = true, sfx = "bat" },
		poke = { wu = 110.0, act = 90.0, rec = 240.0, dmg = 10.0, post = 16.0, range = 2.6, arc = 0.45, max = 1, knock = 3.5, anim = "stab", sfx = "bat" },
		slam = { wu = 300.0, act = 120.0, rec = 420.0, dmg = 24.0, post = 45.0, range = 2.4, arc = 0.6, max = 1, gbreak = true, anim = "overhead", heavy = true, name = "SLAM", sfx = "bat" },
		idle = [[0.16, -0.14, -0.38, 0.15, 0.95, 0.25], [0.14, -0.2, -0.42, 0.3, 0.75, -0.4], [0.12, -0.28, -0.45, 0.35, 0.35, -0.85]],
		guard = [0.1, 0.0, -0.38, -1.0, 0.08, -0.25],
	},
	katana = {
		two = true, len = 1.1, grip = 0.11,
		slash = { wu = 120.0, act = 90.0, rec = 240.0, dmg = 17.0, post = 12.0, range = 2.7, arc = 1.25, max = 2, anim = "slash", heavy = true, sfx = "katana" },
		thrust = { wu = 90.0, act = 80.0, rec = 230.0, dmg = 15.0, post = 10.0, range = 3.3, arc = 0.35, max = 2, anim = "stab", sfx = "katana" },
		ender = { wu = 160.0, act = 110.0, rec = 380.0, dmg = 30.0, post = 35.0, range = 3.2, arc = 1.6, max = 3, unblock = true, anim = "iai", heavy = true, name = "IAI", dash = 9.0, sfx = "katana" },
		idle = [[0.06, -0.1, -0.4, 0.05, 0.9, -0.4], [0.05, -0.2, -0.42, 0.0, 0.45, -0.9], [0.06, -0.28, -0.42, 0.1, -0.05, -1.0]],
		guard = [0.08, 0.0, -0.4, -1.0, 0.15, -0.2],
	},
}

## Keyframes: [windup pose, mid-swing, follow-through]; each [px, py, pz, dx, dy, dz] (camera space, right hand).
const ANIMS := {
	slash = [[0.34, 0.05, -0.3, 0.9, 0.3, 0.3], [0.05, 0.0, -0.6, 0.0, 0.05, -1.0], [-0.28, -0.06, -0.42, -0.95, -0.1, 0.1]],
	sweep = [[0.38, 0.0, -0.18, 0.75, 0.2, 0.65], [0.06, -0.02, -0.62, 0.0, 0.0, -1.0], [-0.32, -0.08, -0.4, -0.9, -0.1, 0.35]],
	stab = [[0.15, -0.02, -0.26, 0.0, 0.1, -1.0], [0.08, 0.02, -0.7, 0.0, 0.05, -1.0], [0.05, 0.03, -0.92, 0.0, 0.04, -1.0]],
	overhead = [[0.12, 0.14, -0.22, 0.05, 0.8, 0.6], [0.06, 0.02, -0.55, 0.0, 0.55, -0.85], [0.03, -0.3, -0.58, 0.0, -0.6, -0.8]],
	iai = [[-0.18, -0.28, -0.22, -0.55, -0.25, 0.8], [0.0, -0.1, -0.65, 0.2, 0.05, -1.0], [0.36, 0.02, -0.4, 0.95, 0.25, -0.1]],
}

const MOVE_HELP := {
	knife = "KNIFE · hooks slash · straight stabs · 3rd hit in a chain = SHANK · hits on staggered enemies ×2 · weak guard",
	bat = "BAT · hooks sweep up to 3 · straight pokes · HIGH stance straight = SLAM (breaks guard)",
	katana = "KATANA · hooks slash · straight thrusts (long reach) · 3rd hit in a chain = IAI (unblockable)",
}

## Enemy guns (prototype GUNS): aim time (ms), preferred distance band (m), damage, max range, laser tolerance (m off
## the line and you are clear), lock_at (share of the aim after which the shot's line is fixed), ammo dropped.
const GUNS := {
	pistol = { name = "PISTOL", aim = [950.0, 1250.0], band = [4.5, 8.5], dmg = 16.0, max_range = 16.0, tol = 0.55, lock_at = 0.78, ammo = [2, 6] },
	shotgun = { name = "SHOTGUN", aim = [1100.0, 1350.0], band = [3.0, 5.5], dmg = 30.0, max_range = 9.5, tol = 1.05, lock_at = 0.72, ammo = [1, 2] },
}

## NOT in the prototype (Dec 7): goons that carry a melee weapon. It shows in their hand, scales their hits, and
## drops when they are parried, grabbed or killed (so you can take it). dmg / windup multiply the goon's numbers.
const ENEMY_MELEE := {
	knife = { dmg = 1.25, windup = 0.85, combo_add = 1, name = "KNIFE" },
	bat = { dmg = 1.45, windup = 1.15, combo_add = 0, name = "BAT" },
	katana = { dmg = 1.6, windup = 1.1, combo_add = 0, name = "KATANA" },
}

## Bullet heights by stance (prototype SHOT_H): head, body, legs.
const SHOT_H := [1.62, 1.2, 0.6]
## Weapon meshes (origin = main grip, blade / barrel along +Z; sockets SOCKET_NN_wpn_<id>_muzzle / _grip_off).
const SCENES := {
	pistol = "res://art/wpn/NN_wpn_pistol.glb", shotgun = "res://art/wpn/NN_wpn_shotgun.glb",
	knife = "res://art/wpn/NN_wpn_knife.glb", bat = "res://art/wpn/NN_wpn_bat.glb", katana = "res://art/wpn/NN_wpn_katana.glb",
}

static var _data_cache := {}


static func is_gun(id: String) -> bool:
	return WEAPONS.has(id) and WEAPONS[id].kind == "gun"


static func is_melee(id: String) -> bool:
	return WEAPONS.has(id) and WEAPONS[id].kind == "melee"


## Prototype pickMove(id, kind, chain): which move the button makes, by weapon, stance and chain count.
static func pick_move(id: String, kind: StringName, chain: int, stance: int) -> Dictionary:
	var M: Dictionary = MV[id]
	match id:
		"knife": return M.ender if chain >= 3 else (M.stab if kind == &"straight" else M.slash)
		"bat": return (M.slam if stance == 0 else M.poke) if kind == &"straight" else M.sweep
		"katana": return M.ender if chain >= 3 else (M.thrust if kind == &"straight" else M.slash)
	return {}


## The move as an AttackData (what Enemy.take_hit and Breakable.take_hit read); cached per move.
static func move_data(id: String, move: Dictionary) -> AttackData:
	var key := "%s:%s" % [id, move.get("anim", "")] + ("_%s" % move.name if move.has("name") else "") + str(move.dmg)
	if _data_cache.has(key):
		return _data_cache[key]
	var d := AttackData.new()
	d.id = StringName(key)
	d.windup_ms = move.wu
	d.active_ms = move.act
	d.recovery_ms = move.rec
	d.damage = move.dmg
	d.posture = move.post
	d.range_m = move.range
	d.arc_rad = move.arc
	d.max_targets = move.max
	_data_cache[key] = d
	return d


static func weapon_scene(id: String) -> PackedScene:
	return load(SCENES[id]) as PackedScene if SCENES.has(id) else null
