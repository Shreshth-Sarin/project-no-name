class_name EnemyDefs
extends RefCounted
## Enemy definitions, copied from game.js (ETYPES, SPAR). Same numbers, snake_case keys.
## windup is [min, max] ms; dmg / post = damage and posture per hit; parry_post = posture they take when parried;
## regen = posture recovered per second; reach in metres; scale = body size.

const SPAR := {
	name = "Sparring partner", sub = "NO DAMAGE · PRACTICE YOUR READS", hp = 120.0, posture = 80.0, marks = 999,
	windup = [650.0, 900.0], active = 95.0, recover = 480.0, dmg = 0.0, post = 16.0, parry_post = 26.0, regen = 10.0,
	speed = 2.6, combo_max = 2, feint = 0.15, unblock = 0.1, guard_adapt = 0.35, reach = 2.1, scale = 1.0,
	body = "#f4a261", limb = "#1c1a1f", fist = "#f2ead8", head = "#1c1a1f", acc = "#f2ead8", practice = true,
}

const GOON := {
	name = "Goon", hp = 28.0, posture = 32.0, speed = 3.2, windup = [640.0, 840.0], active = 90.0, recover = 430.0,
	dmg = 10.0, post = 14.0, parry_post = 26.0, regen = 10.0, reach = 2.0, scale = 1.0, combo = [1, 1, 1, 2],
	guards = false, armor = false, unblock = 0.0, body = "#f2ead8", limb = "#1c1a1f", fist = "#1c1a1f",
	head = "#1c1a1f", acc = "#e63946",
}

const SKINS := ["#e0ac69", "#c68642", "#8d5524", "#f1c27d", "#6b4226"]
