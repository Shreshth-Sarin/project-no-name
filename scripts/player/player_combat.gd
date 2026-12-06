class_name PlayerCombat
extends Node
## The player's combat: stance flick, guard / parry, attacks, slip, posture and how enemy hits land.
## Straight port of game.js (player {}, stickMove, setStance, guardDown, isGuarding, tryAttack, beginAttack,
## actPhase, resolvePlayerHit, tryDodge, defenseCheck, impact, onParry / onBlock / onHit / onSlip, the posture
## and action parts of updatePlayer). Numbers are the prototype's; tune them here or in GameData's settings.
## Stims (Dec 5): prototype useStim / updateStims. Z X C V inject Shot / Patch / Rush / Iron; injecting takes 650 ms,
## blocks attacks and guard (you are open), and a slip cancels it and refunds the stim.
## Not ported yet: weapons, guns, grab / throw (they come with their own systems).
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

# flick stick (prototype `guard` object)
var _stick_vy := 0.0
var _stick_last_t := -1e9      ## real ms
var _emx := 0.0
var _lock_fx := 0.0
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
	press_window = float(GameData.cfg_get("parry_window")) * (0.35 if gap < 320.0 else 1.0) * (1.6 if t < rush_until else 1.0)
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


## Prototype isGuarding().
func is_guarding() -> bool:
	return guard_held and action.is_empty() and stim.is_empty() and now() >= broken_until and dodge.is_empty() \
			and not dead and now() >= flinch_until - 150.0


# ───────────── attacks ─────────────

## Prototype tryAttack(kind, hand).
func try_attack(kind: StringName, hand: StringName) -> void:
	if dead or not stim.is_empty():
		return
	var t := now()
	if t < flinch_until or t < broken_until or not dodge.is_empty():
		buffer = { kind = kind, hand = hand, t = t }
		return
	if kind == &"straight" and hand == &"":
		hand = &"R" if last_straight == &"L" else &"L"
	var fin := Fight.find_target(3.0, 0.8, func(e): return e.state == "broken")
	if not action.is_empty():
		if act_phase()[0] == Phase.RECOVERY:
			begin_attack(&"finisher" if fin else kind, hand, fin, action.hand != hand)
		else:
			buffer = { kind = kind, hand = hand, t = t }
		return
	begin_attack(&"finisher" if fin else kind, hand, fin, false)


## Prototype beginAttack(kind, hand, target, fast): fast = chained off the other hand's recovery (×0.6 windup).
func begin_attack(kind: StringName, hand: StringName, target: Node3D, fast: bool) -> void:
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
	Fight.play("stimPrep")


func _finish_stim() -> void:
	var id: String = stim.id
	stim = {}
	var t := now()
	Fight.play("stimHit")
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
	if dead or t < dodge_cd or t < broken_until:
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
	# action progress
	if not action.is_empty():
		var a := action
		var ph: int = act_phase()[0]
		if not a.hit_done and t - a.t0 >= a.wu:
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
	if is_guarding(): m *= 0.6
	if t < flinch_until: m *= 0.3
	if t < broken_until: m *= 0.4
	return m


# ───────────── enemy attacks land (prototype impact / defenseCheck / on*) ─────────────

## Prototype defenseCheck(e, a).
func defense_check(e, a: Dictionary) -> Dictionary:
	var facing := cos(Fight.ang_to(e)) > 0.3
	var t := now()
	if a.unblockable: return { r = "hit", why = "unblockable — slip it with Shift" }
	if not facing: return { r = "hit", why = "from outside your view" }
	if t < broken_until: return { r = "hit", why = "guard broken" }
	if not action.is_empty(): return { r = "hit", why = "caught mid-swing" }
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
		_: _on_hit(e, a, r)


func _on_parry(e, a: Dictionary, off: float) -> void:
	var t := now()
	var chain := parry_chain + 1 if t - last_parry_t < 1600.0 else 1
	parry_chain = chain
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
			return
		var pk: Node = preload("res://scripts/combat/parry_kill.gd").new()
		add_child(pk)
		pk.start(self, e, &"L" if side_hand == &"R" else &"R")
		return
	e.on_parried(a)


func _on_block(e, a: Dictionary, early: float) -> void:
	posture += a.post
	last_post_hit_t = now()
	block_jolt = 1.0
	Fight.play("block", [Fight.pan_for(e)])
	Fight.hitstop(38.0)
	Fight.shake(0.12)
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
	Fight.hurt = 1.0
	Fight.shake(0.8 if a.unblockable else 0.55)
	Fight.hitstop(110.0 if a.unblockable else 70.0)
	Fight.pitch_kick += 0.05
	Fight.roll += randf_range(-0.07, 0.07)
	Fight.play("hurt")
	Fight.readout("HIT · %s" % r.why, "bad")
	if hp <= 0.0:
		dead = true
		died.emit()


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
