class_name PlayerCombat
extends Node
## The player's combat: stance flick, guard / parry, attacks, slip, posture and how enemy hits land.
## Straight port of game.js (player {}, stickMove, setStance, guardDown, isGuarding, tryAttack, beginAttack,
## actPhase, resolvePlayerHit, tryDodge, defenseCheck, impact, onParry / onBlock / onHit / onSlip, the posture
## and action parts of updatePlayer). Numbers are the prototype's; tune them here or in GameData's settings.
## Stims (Dec 5): prototype useStim / updateStims. Z X C V inject Shot / Patch / Rush / Iron; injecting takes 650 ms,
## blocks attacks and guard (you are open), and a slip cancels it and refunds the stim.
## Dec 7: weapons (prototype beginWeaponAttack / pickMove: bat, knife, katana movesets, durability, chains, SHANK,
## SLAM, IAI), guns (fireGun: the stance aims, head ×3), throwing a weapon, grab / throw / human shield (tryGrab,
## throwGrabbed, onShield) and the context action on F: FINISH · SWAP · THROW · GRAB (prototype contextAction).
##
## Godot notes: a plain Node under Player (like a Unity component). Time is Fight.now (ms, stops in hitstop).
## Signals = C# events / Unreal delegates: the arms, camera and HUD listen; this node never needs to know them.

signal stance_changed(stance: int)
signal attack_started(action: Dictionary)
signal parried(enemy, offset_ms: float)
signal died
signal stim_used(id: String)

## Prototype STIMS (name, colour, key). Effects in _finish_stim().
const STIMS := {
	shot = { name = "SHOT", desc = "+35 HP now", color = Color("#ff4d6d"), key = "Z" },
	patch = { name = "PATCH", desc = "+45 HP over 8s", color = Color("#7bd389"), key = "X" },
	rush = { name = "RUSH", desc = "wider parry & dodge 6s", color = Color("#4cc9f0"), key = "C" },
	iron = { name = "IRON", desc = "unbreakable guard 8s", color = Color("#ffd166"), key = "V" },
}
const STIM_IDS := ["shot", "patch", "rush", "iron"]
const STIM_INJECT_MS := 650.0

enum Stance { HIGH, MID, LOW }
enum Phase { NONE, WINDUP, ACTIVE, RECOVERY }
const GUARD_CONE_COS := -0.35   ## attacks from within ~110° of where you face can be guarded (Dec 7)
const MERCY_MS := 350.0          ## after a hit, no other wind-up lands sooner than this (Dec 7)
const COUNTER_WU := 45.0         ## ms wind-up of the counter punch after a parry (Dec 7, option B)
const HN := ["HIGH", "MID", "LOW"]

@export var straight: AttackData = preload("res://data/attacks/straight.tres")
@export var hook: AttackData = preload("res://data/attacks/hook.tres")
@export var finisher: AttackData = preload("res://data/attacks/finisher.tres")
## The FPPlayer (movement, yaw, mouse motion).
@export var player: FPPlayer

# ── prototype `player` fields ──
var hp := 100.0
var posture := 0.0
var stance := Stance.MID
var guard_held := false
var guard_press_t := -1e9
var prev_press_t := -1e9
var press_window := 150.0
## Current attack or {}: { kind, hand, height, t0, wu, act, rec, hit_done, target, lunge }
var action := {}
var buffer := {}
var flinch_until := 0.0
var broken_until := 0.0
var iframes_until := 0.0
## Current slip or {}: { t0, dur, dir (world Vector3), mr }
var dodge := {}
var dodge_cd := 0.0
var parry_chain := 0
var last_parry_t := -1e9
var deflect := {}              ## { hand, t0 } — the hand that flicks out on a parry
var block_jolt := 0.0
var last_straight := &"R"
var last_post_hit_t := -1e9
var last_evade_t := -1e9
var last_act_end := -1e9
var rush_until := 0.0
var iron_until := 0.0
var patch_until := 0.0
## Carried stims (the level sets the starting kit; prototype: 1 shot + 1 patch per level).
var stims := { shot = 0, patch = 0, rush = 0, iron = 0 }
## Injection in progress or {}: { id, t0 }
var stim := {}
var dead := false
var lock: Node3D = null        ## Q lock-on target (prototype guard.lock)
## Held weapon or {}: { id, ammo (guns), dur (melee hits left), next_shot }
var weapon := {}
var chain := 0                 ## weapon combo count (3rd hit = SHANK / IAI)
var grabbed = null             ## the Enemy held in front of you (human shield), or null
var throw_t := -1e9            ## when you last threw someone / something (arm pose)
var recoil_t := -1e9           ## last gunshot (arm kick)

# flick stick (prototype `guard` object)
var _stick_vy := 0.0
var _stick_last_t := -1e9      ## real ms
var _emx := 0.0
var _lock_fx := 0.0
@warning_ignore("unused_private_class_variable")
var _lock_switch_t := -1e9


func _ready() -> void:
	Fight.combat = self
	if player:
		player.look_input.connect(_on_look_input)


func now() -> float:
	return Fight.now


func _unhandled_input(event: InputEvent) -> void:
	if event.is_echo() or Fight.cinematic:
		return
	if event.is_action_pressed("guard"):
		guard_down()
	elif event.is_action_released("guard"):
		guard_held = false
	elif event.is_action_pressed("hook_left"):
		try_attack(&"hook", &"L")
	elif event.is_action_pressed("hook_right"):
		try_attack(&"hook", &"R")
	elif event.is_action_pressed("straight"):
		try_attack(&"straight", &"")
	elif event.is_action_pressed("slip"):
		try_dodge()
	elif event.is_action_pressed("lock_on"):
		lock_toggle()
	elif event.is_action_pressed("context"):
		context_action()
	elif event.is_action_pressed("stim_shot"):
		use_stim("shot")
	elif event.is_action_pressed("stim_patch"):
		use_stim("patch")
	elif event.is_action_pressed("stim_rush"):
		use_stim("rush")
	elif event.is_action_pressed("stim_iron"):
		use_stim("iron")


# ───────────── stance (For Honor flick) ─────────────

## Prototype mousemove (flick mode): mostly-vertical motion moves a virtual stick; horizontal turns or switches lock.
func _on_look_input(rel: Vector2) -> void:
	if dead or player.free_look or Fight.cinematic or GameData.cfg_get("stance_mode") != "flick":
		return
	var mx := clampf(rel.x, -250.0, 250.0)
	var my := clampf(rel.y, -250.0, 250.0)
	_emx = _emx * 0.6 + absf(mx) * 0.4
	if lock and Fight.hittable(lock):
		_lock_fx += mx
	if absf(my) > 0.9 * _emx and my != 0.0:
		stick_move(my)


## Prototype stickMove(my): crossing ±0.5 on the stick changes stance instantly.
func stick_move(dy_px: float) -> void:
	_stick_vy = clampf(_stick_vy - dy_px / float(GameData.cfg_get("flick_px")), -1.3, 1.3)
	_stick_last_t = Fight.real_ms()
	set_stance(Stance.HIGH if _stick_vy > 0.5 else Stance.LOW if _stick_vy < -0.5 else Stance.MID, true)


## Prototype setStance(h, fromStick).
func set_stance(h: int, from_stick := false) -> void:
	h = clampi(h, Stance.HIGH, Stance.LOW)
	if not from_stick:
		_stick_vy = [1.0, 0.0, -1.0][h]
	if h == stance:
		return
	@warning_ignore("int_as_enum_without_cast")
	stance = h
	last_evade_t = now()
	Fight.play("stance", [h])
	stance_changed.emit(stance)


# ───────────── lock-on (Q) ─────────────

func lock_toggle() -> void:
	if lock:
		lock = null
		Fight.play("ui")
		return
	lock = Fight.find_target(7.0, 1.3)
	if lock == null:
		lock = Fight.nearest_enemy(5.0)
	if lock:
		Fight.play("ui")


# ───────────── guard / parry ─────────────

## Prototype guardDown(): press time, mash penalty, recovery cancel, late parries in the grace window.
func guard_down() -> void:
	var t := now()
	var gap := t - prev_press_t
	# mash penalty (prototype): a second press within 320 ms shrinks the window, but only when no attack is about to
	# land, so parrying two attackers back to back isn't punished (Dec 7)
	var due: Variant = _next_impact()
	var mashing: bool = gap < 320.0 and (due == null or due[1] - t > 450.0)
	press_window = float(GameData.cfg_get("parry_window")) * (0.35 if mashing else 1.0) * (1.6 if t < rush_until else 1.0)
	if due != null and due[1] - t < 450.0 and player and not Fight.cinematic and cos(Fight.ang_to(due[0])) < 0.5:
		player.yaw += Fight.ang_to(due[0]) * 0.75          # swing to face an attacker coming from the side
	prev_press_t = t
	guard_press_t = t
	guard_held = true
	if not action.is_empty() and GameData.cfg_get("parry_cancel") and act_phase()[0] == Phase.RECOVERY:
		action = {}
	Fight.play("guard")
	for i in range(Fight.pending.size() - 1, -1, -1):
		var pd: Dictionary = Fight.pending[i]
		var r := defense_check(pd.e, pd.a)
		if r.r == "parry":
			Fight.pending.remove_at(i)
			_on_parry(pd.e, pd.a, r.off)


## The enemy whose wind-up lands next: [enemy, impact time] or null.
func _next_impact():
	var best = null
	for e in Fight.enemies:
		if not is_instance_valid(e) or e.state != "windup" or e.atk.is_empty():
			continue
		var at: float = e.st + float(e.atk.windup)
		if best == null or at < best[1]:
			best = [e, at]
	return best


## Prototype isGuarding().
## Dec 7 (stun-lock fix): the prototype's "now >= flinch_until - 150" is gone, so the guard works the instant you're
## hit (flinch still stops attacks and slows you); a counter punch (action.counter) doesn't drop the guard either.
func is_guarding() -> bool:
	return guard_held and (action.is_empty() or action.get("counter", false)) and stim.is_empty() and now() >= broken_until \
			and dodge.is_empty() and not dead and grabbed == null


# ───────────── attacks ─────────────

## Prototype tryAttack(kind, hand).
func try_attack(kind: StringName, hand: StringName) -> void:
	if dead:
		return
	if grabbed:
		throw_grabbed()
		return
	if not stim.is_empty():
		return
	var t := now()
	if is_gun():
		if int(weapon.ammo) <= 0 and t >= float(weapon.next_shot):
			throw_weapon()
			return
		fire_gun()
		return
	if t < flinch_until or t < broken_until or not dodge.is_empty():
		buffer = { kind = kind, hand = hand, t = t }
		return
	if kind == &"straight" and hand == &"":
		hand = &"R" if last_straight == &"L" else &"L"
	var fin := Fight.find_target(3.0, 0.8, func(e): return e.state == "broken")
	if fin and not fin.is_boss and GameData.cfg_get("parry_kill") and not Fight.cinematic and is_instance_valid(player) \
			and (action.is_empty() or act_phase()[0] == Phase.RECOVERY):
		# Dec 7: finishing a goon plays the third-person kill (others hold still while it plays)
		action = {}
		var pk: Node = preload("res://scripts/combat/parry_kill.gd").new()
		add_child(pk)
		pk.start(self, fin, hand if hand != &"" else &"R")
		return
	if not action.is_empty():
		if act_phase()[0] == Phase.RECOVERY:
			begin_attack(&"finisher" if fin else kind, hand, fin, action.hand != hand)
		else:
			buffer = { kind = kind, hand = hand, t = t }
		return
	begin_attack(&"finisher" if fin else kind, hand, fin, false)


## Prototype beginAttack(kind, hand, target, fast): fast = chained off the other hand's recovery (×0.6 windup).
func begin_attack(kind: StringName, hand: StringName, target: Node3D, fast: bool) -> void:
	if is_melee() and kind != &"finisher":
		_begin_weapon_attack(kind, hand, fast)
		return
	var data: AttackData = straight if kind == &"straight" else hook if kind == &"hook" else finisher
	if kind == &"straight":
		last_straight = hand
	var tgt := target if target else Fight.find_target(3.4, 0.75)
	action = { kind = kind, hand = hand, height = stance, t0 = now(), wu = data.windup_ms * (0.6 if fast else 1.0),
			act = data.active_ms, rec = data.recovery_ms, hit_done = false, target = tgt, lunge = Vector3.ZERO, data = data }
	if tgt and player:
		var d := Fight.dist_to(tgt)
		if d > 1.45:
			var sp := minf(8.0, (d - 1.35) / ((action.wu + action.act) / 1000.0))
			var dir := tgt.global_position - player.global_position
			dir.y = 0.0
			action.lunge = dir.normalized() * sp
	if kind == &"finisher" and is_melee():                 # the finisher with a weapon in hand: stab / overhead
		action.anim = "stab" if weapon.id == "knife" else "overhead"
		action.q = 1
		action.weapon = weapon.id
	attack_started.emit(action)


## Prototype beginWeaponAttack(kind, hand, fast): the same three buttons, the weapon's moves.
func _begin_weapon_attack(kind: StringName, hand: StringName, fast: bool) -> void:
	var id: String = weapon.id
	var chained := not action.is_empty() or now() - last_act_end < 300.0
	chain = chain + 1 if chained else 1
	var M: Dictionary = WeaponDefs.pick_move(id, kind, chain, stance)
	if M == WeaponDefs.MV[id].get("ender", {}):
		chain = 0
	var q := 1 if kind == &"straight" else (-1 if hand == &"L" else 1)
	var tgt := Fight.find_target(float(M.range) + 0.8, 0.8)
	var data := WeaponDefs.move_data(id, M)
	action = { kind = &"hook" if M.get("heavy", false) else &"straight", hand = &"R", in_hand = hand, height = stance,
			t0 = now(), wu = float(M.wu) * (0.75 if fast else 1.0), act = float(M.act), rec = float(M.rec), hit_done = false,
			hit_idx = 0, target = tgt, lunge = Vector3.ZERO, data = data, move = M, weapon = id, q = q, anim = M.anim, wore = false }
	var fwd := Vector3(-sin(player.yaw), 0.0, -cos(player.yaw))
	if M.has("dash"):
		action.lunge = fwd * float(M.dash)
	elif tgt:
		var d := Fight.dist_to(tgt)
		var reach := float(M.range) - 0.8
		if d > reach:
			var sp := minf(8.0, (d - reach) / ((action.wu + action.act) / 1000.0))
			var dir := tgt.global_position - player.global_position
			dir.y = 0.0
			action.lunge = dir.normalized() * sp
	if M.has("name"):
		Fight.callout(M.name, "parry")
		if M.get("unblock", false):
			Fight.glitch(0.35)
			Fight.slowmo(0.55, 220.0)
	attack_started.emit(action)


## Prototype actPhase(a): [phase, progress 0..1].
func act_phase(a: Dictionary = action) -> Array:
	if a.is_empty():
		return [Phase.NONE, 1.0]
	var e := now() - float(a.t0)
	if e < a.wu:
		return [Phase.WINDUP, e / a.wu]
	if e < a.wu + a.act:
		return [Phase.ACTIVE, (e - a.wu) / a.act]
	if e < a.wu + a.act + a.rec:
		return [Phase.RECOVERY, (e - a.wu - a.act) / a.rec]
	return [Phase.NONE, 1.0]


## Prototype resolvePlayerHit(a): at the end of the windup, hit everything in the cone (closest first).
func _resolve_hit(a: Dictionary) -> void:
	var data: AttackData = a.data
	if a.has("move"):
		if a.get("hit_idx", 1) <= 1:
			Fight.play("swing", [a.move.get("sfx", a.weapon), a.move.get("heavy", false)])
	else:
		Fight.play("whoosh", [a.kind != &"straight"])
	if a.get("cine", false):
		return                       # a cinematic punch: ParryKill handles the impact
	if a.kind == &"finisher":
		var e = a.target
		if e and is_instance_valid(e) and e.state == "broken" and Fight.dist_to(e) < data.range_m + 0.6:
			e.do_finisher()
		return
	var c := []
	for e in Fight.enemies:
		if not Fight.hittable(e):
			continue
		var d := Fight.dist_to(e)
		if d <= data.range_m + 0.3 * e.scale_f and absf(Fight.ang_to(e)) <= data.arc_rad:
			c.append([d, e])
	c.sort_custom(func(x, y): return x[0] < y[0])
	for i in mini(c.size(), data.max_targets):
		c[i][1].take_hit(a, data)
	if a.has("move") and c.size() > 0 and not a.wore:      # a weapon wears once per swing that connects
		a.wore = true
		wear_weapon()
	# crates and other breakables take whatever targets are left
	var left := data.max_targets - mini(c.size(), data.max_targets)
	if left <= 0 or not player:
		return
	var b := []
	var fwd := Vector3(-sin(player.yaw), 0.0, -cos(player.yaw))
	for o in Fight.breakables:
		if not is_instance_valid(o) or o.broken:
			continue
		var to: Vector3 = o.global_position - player.global_position
		to.y = 0.0
		var d := to.length()
		if d <= data.range_m + o.radius and (d < 0.4 or fwd.angle_to(to) <= data.arc_rad):
			b.append([d, o])
	b.sort_custom(func(x, y): return x[0] < y[0])
	for i in mini(b.size(), left):
		b[i][1].take_hit(a, data)


# ───────────── stims (prototype useStim / updateStims) ─────────────

func use_stim(id: String) -> void:
	if not STIMS.has(id):
		id = "shot"
	if dead or Fight.cinematic or not stim.is_empty():
		return
	if int(stims.get(id, 0)) <= 0:
		Fight.readout("no %s stims" % STIMS[id].name, "warn")
		return
	if not action.is_empty():
		if act_phase()[0] != Phase.RECOVERY:
			return
		action = {}
	stims[id] -= 1
	stim = { id = id, t0 = now() }
	guard_held = false
	Fight.play("stim_prep")


func _finish_stim() -> void:
	var id: String = stim.id
	stim = {}
	var t := now()
	Fight.play("stim_hit")
	match id:
		"shot":
			hp = minf(100.0, hp + 35.0)
			var v := get_tree().get_first_node_in_group(&"ps2_view")
			if v:
				v.fx_blur(1.0)
			Fight.callout("SHOT", "parry")
		"patch":
			patch_until = t + 8000.0
			Fight.callout("PATCH", "parry")
		"rush":
			rush_until = t + 6000.0
			Fight.glitch(0.5)
			Fight.callout("RUSH", "parry")
		"iron":
			iron_until = t + 8000.0
			Fight.callout("IRON", "parry")
	Fight.stats["stims"] = int(Fight.stats.get("stims", 0)) + 1
	stim_used.emit(id)


## Picks up a stim from the floor (Loot).
func add_stim(id: String, n := 1) -> void:
	stims[id] = int(stims.get(id, 0)) + n


var _tint := Color.BLACK

## Rush paints the screen blue, Iron amber (prototype post shader tint).
func _update_tint(t: float) -> void:
	var want := Color("#2a8cff") if t < rush_until else (Color("#ffb000") if t < iron_until else Color.BLACK)
	if want == _tint:
		return
	_tint = want
	var v := get_tree().get_first_node_in_group(&"ps2_view")
	if v:
		v.set_tint(want)


func _exit_tree() -> void:
	if _tint != Color.BLACK:
		var v := get_tree().get_first_node_in_group(&"ps2_view")
		if v:
			v.set_tint(Color.BLACK)


# ───────────── slip (dodge) ─────────────

## Prototype tryDodge(): 190 ms slide, 200 ms i-frames, 520 ms cooldown; no direction = step back.
func try_dodge() -> void:
	var t := now()
	if dead or t < dodge_cd or t < broken_until or grabbed:
		return
	if not action.is_empty():
		if act_phase()[0] != Phase.RECOVERY:
			return
		action = {}
	var mv := Input.get_vector("move_left", "move_right", "move_back", "move_forward")   # x = right, y = forward
	var mf := mv.y
	var mr := mv.x
	if mf == 0.0 and mr == 0.0:
		mf = -1.0
	var l := Vector2(mf, mr).length()
	mf /= l
	mr /= l
	var fwd := Vector3(-sin(player.yaw), 0.0, -cos(player.yaw))
	var right := Vector3(cos(player.yaw), 0.0, -sin(player.yaw))
	dodge = { t0 = t, dur = 190.0, dir = fwd * mf + right * mr, mr = mr }
	iframes_until = t + 200.0 * (1.5 if t < rush_until else 1.0)
	dodge_cd = t + 520.0
	flinch_until = 0.0
	if not stim.is_empty():                 # slipping cancels the injection and gives the stim back
		stims[stim.id] += 1
		stim = {}
	last_evade_t = t
	Fight.play("dodge")
	Fight.roll -= mr * 0.06


# ───────────── per frame (prototype updatePlayer, combat parts) ─────────────

func _process(_delta: float) -> void:
	var dt := Fight.rdt * Fight.time_scale
	var t := now()
	if dead:
		return
	# flick stick snaps back to the centre of the current zone after 130 ms without motion
	if GameData.cfg_get("stance_mode") == "flick" and Fight.real_ms() - _stick_last_t > 130.0:
		_stick_vy = [1.0, 0.0, -1.0][stance]
	# posture regen
	if t >= broken_until and posture >= 100.0:
		posture = 45.0
	if t - last_post_hit_t > 1000.0 or t < iron_until:
		posture = maxf(0.0, posture - dt * (10.0 if is_guarding() else 22.0) * (3.0 if t < iron_until else 1.0))
	block_jolt = Fight.damp(block_jolt, 0.0, 12.0, dt)
	if not stim.is_empty() and t - stim.t0 >= STIM_INJECT_MS:
		_finish_stim()
	if t < patch_until:
		hp = minf(100.0, hp + 45.0 / 8.0 * dt)
	_update_tint(t)
	if not dodge.is_empty() and (t - dodge.t0) / dodge.dur >= 1.0:
		dodge = {}
	# grabbed goon got away / died
	if grabbed and (not is_instance_valid(grabbed) or grabbed.state != "grabbed"):
		grabbed = null
	# action progress
	if not action.is_empty():
		var a := action
		var ph: int = act_phase()[0]
		var hits: Array = a.get("move", {}).get("hits", [])
		if hits.size() > 0:                                  # SHANK: three stabs inside one active window
			while a.hit_idx < hits.size() and t - a.t0 >= a.wu + float(hits[a.hit_idx]) * a.act:
				a.hit_idx += 1
				_resolve_hit(a)
		elif not a.hit_done and t - a.t0 >= a.wu:
			a.hit_done = true
			_resolve_hit(a)
		if ph == Phase.WINDUP and a.target and Fight.hittable(a.target):
			player.yaw += Fight.ang_to(a.target) * minf(1.0, dt * 14.0) * 0.6      # aim assist
		if act_phase()[0] == Phase.NONE:
			action = {}
			last_act_end = t
	# input buffer (260 ms)
	if not buffer.is_empty():
		if t - buffer.t > 260.0:
			buffer = {}
		elif action.is_empty() and t >= flinch_until and t >= broken_until and dodge.is_empty():
			var b := buffer
			buffer = {}
			try_attack(b.kind, b.hand)
	# lock-on upkeep and switching
	if lock and (not Fight.hittable(lock) or Fight.dist_to(lock) > 9.0):
		lock = Fight.nearest_enemy(6.0)
		_lock_fx = 0.0
	if lock:
		_lock_fx *= exp(-dt * 9.0)
	if deflect and t - deflect.t0 > 230.0:
		deflect = {}


## Current lunge velocity (prototype: added to movement during windup + active).
func lunge_velocity() -> Vector3:
	if action.is_empty() or now() - action.t0 >= action.wu + action.act:
		return Vector3.ZERO
	return action.lunge


## Current slip velocity (prototype: 11 m/s × (1 - k²)).
func dodge_velocity() -> Vector3:
	if dodge.is_empty():
		return Vector3.ZERO
	var k: float = (now() - dodge.t0) / dodge.dur
	return Vector3.ZERO if k >= 1.0 else dodge.dir * 11.0 * (1.0 - k * k)


## Movement speed multiplier (prototype updatePlayer).
func speed_mult() -> float:
	var t := now()
	var m := 1.0
	if not action.is_empty(): m *= 0.45
	if grabbed: m *= 0.7
	if is_guarding(): m *= 0.6
	if t < flinch_until: m *= 0.3
	if t < broken_until: m *= 0.4
	return m


# ───────────── enemy attacks land (prototype impact / defenseCheck / on*) ─────────────

## Prototype defenseCheck(e, a).
func defense_check(e, a: Dictionary) -> Dictionary:
	var facing := cos(Fight.ang_to(e)) > GUARD_CONE_COS    # Dec 7: ~110° each side (prototype 0.3 ≈ 73°)
	var t := now()
	if grabbed and is_instance_valid(grabbed) and cos(Fight.ang_to(e)) > 0.55: return { r = "shield" }
	if a.unblockable: return { r = "hit", why = "unblockable — slip it with Shift" }
	if not facing: return { r = "hit", why = "from outside your view" }
	if t < broken_until: return { r = "hit", why = "guard broken" }
	if not action.is_empty() and not action.get("counter", false): return { r = "hit", why = "caught mid-swing" }
	if not guard_held: return { r = "hit", why = "no guard", no_guard = true }
	if stance != a.height: return { r = "hit", why = "wrong height (you %s, it %s)" % [HN[stance], HN[a.height]], wrong = true }
	if not is_guarding(): return { r = "hit", why = "still recovering" }
	var early: float = a.impact_t - guard_press_t      # ms the press came before impact (negative = late)
	if early <= press_window and early >= -float(GameData.cfg_get("parry_grace")):
		return { r = "parry", off = -early }
	return { r = "block", early = early }


## Prototype impact(e, a): called by the enemy at the end of its windup.
func impact(e, a: Dictionary) -> void:
	if dead:
		return
	if e.dist > a.reach + 0.15:
		a.result = "whiff"
		return
	if now() < iframes_until:
		_on_slip(e, a)
		return
	var r := defense_check(e, a)
	if r.r == "parry":
		_on_parry(e, a, r.off)
		return
	if r.r == "shield":
		grabbed.shield_hit(a.dmg, e)
		return
	Fight.pending.append({ e = e, a = a, at = a.impact_t + float(GameData.cfg_get("parry_grace")) })


## Prototype updatePending branch: the grace window has passed, settle the hit.
func resolve_pending(e, a: Dictionary) -> void:
	if now() < iframes_until:
		_on_slip(e, a)
		return
	var r := defense_check(e, a)
	match r.r:
		"parry": _on_parry(e, a, r.off)
		"block": _on_block(e, a, r.early)
		"shield": grabbed.shield_hit(a.dmg, e)
		_: _on_hit(e, a, r)


func _on_parry(e, a: Dictionary, off: float) -> void:
	var t := now()
	@warning_ignore("shadowed_variable")
	var chain := parry_chain + 1 if t - last_parry_t < 1600.0 else 1
	parry_chain = chain
	Fight.combo_add("PARRY")
	last_parry_t = t
	posture = maxf(0.0, posture - 6.0)
	e.add_posture((a.post + 8.0 if e.is_boss else e.def.parry_post) * (1.25 if chain >= 3 else 1.0))
	Fight.stats.parries += 1
	Fight.stats.offsets.append(off)
	Fight.play("parry", [chain, Fight.pan_for(e)])
	Fight.hitstop(115.0 if chain >= 3 else 85.0)
	Fight.shake(0.22)
	Fight.fov_kick -= 3.5
	Fight.flash = 0.5
	var cp := Fight.contact_point(a.height)
	Fight.sparks(cp, Color("#ffe14d"), 14, 4.5, 6.0)          # prototype onParry sparks (yellow + white)
	Fight.sparks(cp, Color.WHITE, 6, 3.0, 6.0)
	Fight.parry_fx(cp, chain >= 3)
	Fight.roll += 0.05 if a.dir == "L" else -0.05 if a.dir == "R" else 0.0
	var side_hand := &"R" if a.dir == "L" else &"L" if a.dir == "R" else (&"R" if a.hand == "L" else &"L")
	deflect = { hand = side_hand, t0 = t }
	if chain >= 3:
		Fight.slowmo(0.35, 380.0)
	Fight.callout("PARRY ×%d" % chain if chain >= 2 else "PARRY", "parry")
	Fight.readout("PARRY · %s" % Fight.fmt_off(off), "good")
	parried.emit(e, off)
	if GameData.cfg_get("parry_kill") and not e.is_boss and not Fight.cinematic and is_instance_valid(player):
		# Not in the prototype: parrying a goon kills it, in a third-person slow-motion shot.
		# Bosses keep the prototype parry (posture damage + recoil), so their fights stay posture → break → finish.
		# Armored goons: the parry knocks armor off instead (GameData "armor_parry") and they take the normal parry.
		var off_names: Array = e.parry_armor(a.height) if e.has_method("parry_armor") else []
		if off_names.size() > 0:
			Fight.shake(0.35)
			Fight.slowmo(0.4, 260.0)
			Fight.callout("ARMOR OFF", "parry")
			var how := ""
			match String(GameData.cfg_get("armor_parry")):
				"height":
					how = "parry a %s attack to finish" % HN[a.height] if not e.armored_at(a.height) else ""
				_:
					var left: int = e.pieces_left()
					how = "next parry finishes" if left == 0 else "%d piece%s left" % [left, "" if left == 1 else "s"]
			Fight.readout("PARRY · %s OFF%s" % [" + ".join(off_names), (" · " + how) if how != "" else ""], "good")
			e.on_parried(a)
			_counter(e, &"L" if side_hand == &"R" else &"R")
			return
	# Dec 7, option B: the parry no longer cuts away every time. You throw a fast first-person counter punch at the
	# attacker (guard stays live, so you can parry the next one). The third-person kill only plays when this goon is
	# the last one standing (nobody else to keep you busy).
	var hand := &"L" if side_hand == &"R" else &"R"
	if GameData.cfg_get("parry_kill") and not e.is_boss and not Fight.cinematic and is_instance_valid(player) \
			and _last_standing(e):
		var pk: Node = preload("res://scripts/combat/parry_kill.gd").new()
		add_child(pk)
		pk.start(self, e, hand)
		return
	e.on_parried(a)
	_counter(e, hand)


## The counter punch after a parry (Dec 7): a hook (fists) or the weapon's move, 45 ms wind-up, short recovery, aimed
## at the parried enemy, who is reeling (recoil), so it lands as a punish (×1.5). Guns: no counter.
func _counter(e, hand: StringName) -> void:
	if dead or is_gun() or not is_instance_valid(e) or e.state == "dead" or Fight.cinematic:
		return
	action = {}
	buffer = {}
	if e.state == "broken":
		begin_attack(&"finisher", hand, e, true)
	else:
		begin_attack(&"hook", hand, e, true)
	if action.is_empty():
		return
	action.counter = true
	action.wu = COUNTER_WU
	action.rec = minf(float(action.rec), 170.0)


## True when e is the only enemy still up and nobody else is coming in this wave.
func _last_standing(e) -> bool:
	if Fight.spawns_left > 0:
		return false
	for o in Fight.enemies:
		if is_instance_valid(o) and o != e and not (o.state in ["dead", "cs"]):
			return false
	return true


func _on_block(e, a: Dictionary, early: float) -> void:
	posture += a.post * (1.35 if weapon.get("id", "") == "knife" else 1.0)     # knife: weak guard
	last_post_hit_t = now()
	block_jolt = 1.0
	Fight.play("block", [Fight.pan_for(e)])
	Fight.hitstop(38.0)
	Fight.shake(0.12)
	var cp := Fight.contact_point(a.height)
	Fight.sparks(cp, Color("#d8cdb3"), 5, 2.5)               # prototype onBlock sparks
	Fight.impact(cp, (cp - e.global_position).normalized(), "block")
	Fight.stats.blocks += 1
	Fight.stats.early.append(early)
	var win := "window %dms%s" % [roundi(press_window), ", mash penalty" if press_window < float(GameData.cfg_get("parry_window")) else ""]
	Fight.readout("BLOCK · pressed %dms before impact (%s)" % [roundi(early), win] if early >= 0.0 else "BLOCK · pressed %dms after impact (too late to parry)" % roundi(-early), "warn")
	if now() < iron_until:
		posture = minf(posture, 95.0)
	if posture >= 100.0:
		broken_until = now() + 1000.0
		posture = 100.0
		Fight.play("broken")
		Fight.callout("GUARD BROKEN", "bad")
		Fight.shake(0.4)
		Fight.hitstop(80.0)


func _on_hit(e, a: Dictionary, r: Dictionary) -> void:
	Fight.stats.hits += 1
	if r.get("wrong", false): Fight.stats.wrong_height += 1
	if r.get("no_guard", false): Fight.stats.no_guard += 1
	if Fight.mode != "practice":
		hp -= a.dmg
	posture = minf(100.0, posture + a.post * 0.4)
	last_post_hit_t = now()
	flinch_until = now() + 300.0
	action = {}
	buffer = {}
	parry_chain = 0
	Fight.combo_break()
	_mercy(e)
	Fight.hurt = 1.0
	Fight.shake(0.8 if a.unblockable else 0.55)
	Fight.hitstop(110.0 if a.unblockable else 70.0)
	Fight.pitch_kick += 0.05
	Fight.roll += randf_range(-0.07, 0.07)
	Fight.play("hurt")
	Fight.readout("HIT · %s" % r.why, "bad")
	if hp <= 0.0:
		_die()


## Dec 7 (stun-lock fix): after you're hit, every other wind-up is pushed back so none lands within MERCY_MS (and
## they land at least 150 ms apart), and hits from others already in flight are cancelled. Sifu does the same.
func _mercy(hitter) -> void:
	var t := now()
	var outs := []
	for o in Fight.enemies:
		if is_instance_valid(o) and o != hitter and o.state == "windup" and not o.atk.is_empty():
			outs.append(o)
	outs.sort_custom(func(a, b): return a.st + a.atk.windup < b.st + b.atk.windup)
	for i in outs.size():
		var o = outs[i]
		var at: float = o.st + float(o.atk.windup)
		var want := t + MERCY_MS + i * 150.0
		if at < want:
			o.st += want - at
	for pd in Fight.pending:
		if pd.e != hitter:
			pd["void"] = true


func _die() -> void:
	if dead:
		return
	dead = true
	hp = 0.0
	if grabbed and is_instance_valid(grabbed):
		grabbed.y = 0.0
		grabbed.set_state("stagger")
	grabbed = null
	died.emit()


## A bullet hit (prototype fireAt, hit branch).
func take_bullet(dmg: float, why: String, shotgun: bool) -> void:
	Fight.stats["bullet_hits"] = int(Fight.stats.get("bullet_hits", 0)) + 1
	if Fight.mode != "practice":
		hp -= dmg
	flinch_until = now() + 320.0
	Fight.combo_break()
	action = {}
	buffer = {}
	last_post_hit_t = now()
	Fight.hurt = 1.0
	Fight.shake(0.8 if shotgun else 0.55)
	Fight.hitstop(80.0)
	Fight.glitch(0.7)
	Fight.play("hurt")
	Fight.screen_splat.emit(0.7 if shotgun else 0.35)
	Fight.readout("SHOT · %s" % why, "bad")
	if hp <= 0.0:
		_die()


## Hurt by the level (Dec 11): the L05 train, the L03 car, a live fence. Like a bullet hit without the gun stats.
func take_env_hit(dmg: float, why: String, push := Vector3.ZERO) -> void:
	if dead:
		return
	if Fight.mode != "practice":
		hp -= dmg
	flinch_until = now() + 450.0
	Fight.combo_break()
	action = {}
	buffer = {}
	last_post_hit_t = now()
	Fight.hurt = 1.0
	Fight.shake(0.9)
	Fight.hitstop(90.0)
	Fight.glitch(0.8)
	Fight.play("hurt")
	Fight.screen_splat.emit(0.4)
	Fight.readout(why, "bad")
	if player and push != Vector3.ZERO:
		player.global_position += push
	if hp <= 0.0:
		_die()


func _on_slip(e, a: Dictionary) -> void:
	Fight.stats.slips += 1
	if a.unblockable:
		Fight.callout("SLIP", "parry")
		Fight.slowmo(0.45, 260.0)
		Fight.play("whoosh", [true])
		e.on_slipped()
		Fight.readout("SLIP · unblockable dodged — punish!", "good")
	else:
		Fight.readout("dodged")


## Prototype counterParry(e): a boss parries your punch into its guard.
func countered() -> void:
	action = {}
	buffer = {}
	flinch_until = now() + 380.0
	posture = minf(100.0, posture + 18.0)
	last_post_hit_t = now()
	Fight.hitstop(70.0)
	Fight.shake(0.3)
	Fight.callout("COUNTERED", "bad")
	Fight.readout("COUNTERED · stop hitting their guard", "bad")



# ───────────── weapons (prototype equipWeapon / wearWeapon / fireGun / throwWeapon) ─────────────

func is_gun() -> bool:
	return not weapon.is_empty() and WeaponDefs.is_gun(weapon.id)


func is_melee() -> bool:
	return not weapon.is_empty() and WeaponDefs.is_melee(weapon.id)


## ammo / dur: -1 = full.
func equip_weapon(id: String, ammo := -1, dur := -1) -> void:
	var W: Dictionary = WeaponDefs.WEAPONS[id]
	weapon = { id = id, ammo = (ammo if ammo >= 0 else int(W.get("ammo", 0))), dur = (dur if dur >= 0 else int(W.get("dur", 0))), next_shot = 0.0 }
	chain = 0
	Fight.play("pickup")
	Fight.callout(W.name)
	if W.kind == "gun":
		Fight.readout("%s · %d rounds · your stance aims: HIGH head ×3, MID body, LOW legs · F throws it" % [W.name, weapon.ammo], "good")
	else:
		Fight.readout("%s · breaks after %d hits" % [WeaponDefs.MOVE_HELP[id], weapon.dur], "good")
	Fight.weapon_changed.emit(id)


func drop_weapon_to_floor() -> void:
	if weapon.is_empty():
		return
	var f := Vector3(-sin(player.yaw), 0.0, -cos(player.yaw))
	Fight.weapon_dropped.emit(weapon.id, player.global_position + Vector3.UP * 0.6 + f * 0.3,
			int(weapon.ammo) if is_gun() else int(weapon.dur))
	weapon = {}
	Fight.weapon_changed.emit("")


func wear_weapon() -> void:
	if not is_melee():
		return
	weapon.dur -= 1
	if weapon.dur <= 0:
		Fight.callout("%s BROKE" % WeaponDefs.WEAPONS[weapon.id].name, "bad")
		Fight.play("weapon_break")
		weapon = {}
		Fight.weapon_changed.emit("")


## Prototype fireGun(): pistol = one target in a narrow cone, shotgun = everyone in a wide one (falloff with range).
## The stance picks the height: HIGH = head (×3), MID = body, LOW = legs (knocks down).
func fire_gun() -> void:
	var W: Dictionary = WeaponDefs.WEAPONS[weapon.id]
	var t := now()
	if t < float(weapon.next_shot) or not stim.is_empty() or t < flinch_until or t < broken_until:
		return
	if int(weapon.ammo) <= 0:
		Fight.play("click")
		Fight.readout("EMPTY · attack again to throw it", "warn")
		weapon.next_shot = t + 250.0
		return
	weapon.ammo -= 1
	weapon.next_shot = t + float(W.rate)
	recoil_t = t
	var sg: bool = weapon.id == "shotgun"
	Fight.play("gun", [sg, 0.0])
	Fight.shake(0.38 if sg else 0.16)
	Fight.fov_kick += 2.2 if sg else 0.8
	Fight.glitch(0.45 if sg else 0.18)
	Fight.hitstop(45.0 if sg else 18.0)
	Fight.stats["shots_fired"] = int(Fight.stats.get("shots_fired", 0)) + 1
	var h := stance
	var cam: Camera3D = player.camera
	var mz := cam.global_transform * Vector3(0.11, -0.1, -0.55)
	var f := Vector3(-sin(player.yaw), 0.0, -cos(player.yaw))
	if not sg:
		var tg = Fight.find_target(float(W.range), float(W.cone))
		if tg:
			Fight.tracer.emit(mz, Vector3(tg.global_position.x, WeaponDefs.SHOT_H[h] * tg.scale_f, tg.global_position.z))
			tg.take_gunshot(float(W.dmg), h, false, Fight.dist_to(tg))
		else:
			Fight.tracer.emit(mz, player.global_position + f * 20.0 + Vector3.UP * (1.5 + sin(player.pitch) * 20.0))
	else:
		for e in Fight.enemies.duplicate():
			if not Fight.hittable(e):
				continue
			var d := Fight.dist_to(e)
			if d <= float(W.range) and absf(Fight.ang_to(e)) <= float(W.cone):
				var fall := clampf(1.25 - d / 8.0, 0.25, 1.2)
				Fight.tracer.emit(mz, Vector3(e.global_position.x, WeaponDefs.SHOT_H[h], e.global_position.z))
				e.take_gunshot(float(W.dmg) * float(W.pellets) * 0.5 * fall, h, true, d)
		for i in 6:
			var a := randf_range(-float(W.cone), float(W.cone))
			var dir := Vector3(-sin(player.yaw + a), 0.0, -cos(player.yaw + a))
			Fight.tracer.emit(mz, player.global_position + dir * 9.0 + Vector3.UP * (1.3 + randf_range(-0.5, 0.5)))
	if int(weapon.ammo) == 0:
		Fight.readout("EMPTY · attack again to throw it", "warn")
		weapon.next_shot = t + 350.0


## Prototype throwWeapon(): it spins out of your hand and BONKs the first enemy in its path.
func throw_weapon() -> void:
	if weapon.is_empty():
		return
	var f := Vector3(-sin(player.yaw), 0.0, -cos(player.yaw))
	var tw: Node3D = preload("res://scripts/combat/thrown_weapon.gd").new()
	player.get_parent().add_child(tw)
	tw.setup(weapon.id, player.global_position + f * 0.6 + Vector3.UP * 1.35, f)
	weapon = {}
	throw_t = now()
	Fight.play("throw")
	Fight.shake(0.12)
	Fight.weapon_changed.emit("")


# ───────────── grab / throw / context (prototype tryGrab / throwGrabbed / contextInfo / contextAction) ─────────────

func _loot() -> Node:
	return player.get_parent().get_node_or_null("Loot") if player else null


## What F does right now: ["THROW" | "FINISH" | "SWAP" | "GRAB", priority 0 (nothing to grab) / 1 / 2 (finish)].
func context_info() -> Array:
	if grabbed:
		return ["THROW", 1]
	if Fight.find_target(3.0, 0.8, func(e): return e.state == "broken"):
		return ["FINISH", 2]
	var lt := _loot()
	if not weapon.is_empty() and lt and not lt.near_weapon(player.global_position).is_empty():
		return ["SWAP", 1]
	if not weapon.is_empty():
		return ["THROW", 1]
	if Fight.find_target(2.3, 0.6, func(e): return e.can_be_grabbed()):
		return ["GRAB", 1]
	return ["GRAB", 0]


func context_action() -> void:
	if dead or Fight.cinematic:
		return
	var k: String = context_info()[0]
	match k:
		"FINISH":
			try_attack(&"straight", &"")
		"SWAP":
			var lt := _loot()
			var it: Dictionary = lt.near_weapon(player.global_position)
			var nid: String = it.id
			var amt: int = it.amount
			lt.take(it)
			drop_weapon_to_floor()
			equip_weapon(nid, amt if WeaponDefs.is_gun(nid) else -1, amt if WeaponDefs.is_melee(nid) else -1)
		"THROW":
			if grabbed:
				throw_grabbed()
			else:
				throw_weapon()
		_:
			try_grab()


func try_grab() -> void:
	if dead or not action.is_empty() or not stim.is_empty() or now() < flinch_until or now() < broken_until:
		return
	var e = Fight.find_target(2.3, 0.6, func(o): return o.can_be_grabbed())
	if e == null:
		var boss_near := false
		for o in Fight.enemies:
			if is_instance_valid(o) and o.is_boss and Fight.hittable(o) and Fight.dist_to(o) < 2.5:
				boss_near = true
		Fight.readout("can't grab the boss" if boss_near else "nothing to grab", "warn")
		return
	e.grab_by_player()
	grabbed = e
	guard_held = false
	Fight.play("grab")
	Fight.hitstop(40.0)
	Fight.shake(0.15)
	Fight.callout("GRABBED")


func throw_grabbed() -> void:
	var e = grabbed
	if e == null or not is_instance_valid(e):
		grabbed = null
		return
	grabbed = null
	throw_t = now()
	var f := Vector3(-sin(player.yaw), 0.0, -cos(player.yaw))
	e.throw_by_player(f)
	Fight.play("throw")
	Fight.hitstop(30.0)
	Fight.shake(0.2)
	Fight.stats["throws"] = int(Fight.stats.get("throws", 0)) + 1
