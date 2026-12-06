class_name Enemy
extends Node3D
## An opponent. Port of game.js createEnemy / buildHumanoid (PS2 box body), planAttack, startAttack, nextCombo,
## updateEnemy (boss / spar states), poseEnemy, hitEnemy, counterParry, breakEnemy, doFinisher.
## Body: goon types (defs with an "archetype") use the modelled goon kit (GoonBody); bosses and the sparring partner
## still use the prototype's box humanoid until they have models. The pose code is the same for both: arm targets in
## upper-body space, spine lean / twist, leg swing; on the kit it drives the skeleton (spine + thigh bones, TwoBoneIK3D
## arms).
## Ported so far: the boss / sparring path (stalk, adaptive guard, combos, feints, unblockables, recoil, stagger,
## broken, finisher, down / get up), goon death, blocker guards, armor. Not yet: horde approach + attack tokens, guns
## (gunners hold their gun but punch), grab / throw.
##
## Faces +Z (Vector3.MODEL_FRONT) like the prototype's humanoid. Movement is the prototype's own (no physics body):
## it slides along the arena's wall boxes (Fight.boxes).

const EH := [0.70, 0.33, -0.03]          ## attack heights in upper-body space: high, mid, low
const SURFACE := preload("res://shaders/ps2/ps2_surface.gdshader")

var def: Dictionary
var is_boss := false
var scale_f := 1.0
var state := "stalk"
var st := 0.0
var hp := 1.0
var hp_max := 1.0
var posture := 0.0
var posture_max := 1.0
var marks := 1
## Current attack or {}: { height, dir (L/R/S), hand, unblockable, windup, active, recover, dmg, post, reach,
## feint_at, cancel, feinted, feint_flash, impact_t, wp, parried }
var atk := {}
var combo: Array = []
var next_atk_t := 0.0
var guarding := false
var guard_h := 1
var guard_swap_t := 0.0
var strafe_dir := 1
var strafe_swap := 0.0
var flash_t := -1e9
var hit_t := -1e9
var hit_dir := 0.0
var last_post_t := -1e9
var heights_seen := [0.0, 0.0, 0.0]
var phase_mul := 1.0
var dist := 99.0
var yaw := 0.0
var vel := Vector3.ZERO
var kv := Vector3.ZERO
var y := 0.0
var fall := 0.0
var walk := 0.0
var recover_dur := 0.0
var recoil_dur := 500.0
var stagger_dur := 300.0
var block_streak := 0
var inside := true
var seed := randf() * 10.0
var vy := 0.0
var spin := 0.0
var landed := true

var _vis: Node3D
var _upper: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _arms := {}
var _mats: Array[ShaderMaterial] = []
## Kit body (goons): the model, its arm IK, and the build's rest data the pose code works from.
var body: GoonBody
var look: Dictionary = {}                    ## set before adding to use a fixed look (else generated from a random seed)
var armor := []                              ## worn armor pieces: { id, hp, hp_max, heights, guard } (EnemyDefs.ARMOR)
var build_override := ""                     ## set before adding: force lean / standard / heavy (if the type's kit allows it)
var _ik: TwoBoneIK3D
var _kit := {}                               ## bone indices, rest globals, arm remap (see _build_kit)


## Call before adding to the tree.
func setup(d: Dictionary, boss: bool) -> void:
	def = d
	is_boss = boss
	scale_f = d.get("scale", 1.0)
	hp = d.hp
	hp_max = d.hp
	posture_max = d.posture
	marks = d.get("marks", 1)


func _ready() -> void:
	_build()
	Fight.enemies.append(self)
	set_state("stalk")
	next_atk_t = Fight.now + 1500.0


func _exit_tree() -> void:
	Fight.enemies.erase(self)


func set_state(s: String) -> void:
	state = s
	st = Fight.now


func add_posture(amount: float) -> void:
	posture += amount
	last_post_t = Fight.now


# ───────────── body (prototype buildHumanoid, PS2 box geometry) ─────────────

func _mat(hex: String) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SURFACE
	m.set_shader_parameter("albedo_color", Color(hex))
	_mats.append(m)
	return m


func _box(size: Vector3, m: Material, parent: Node3D, pos := Vector3.ZERO) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = size
	mi.mesh = bm
	mi.material_override = m
	mi.position = pos
	parent.add_child(mi)
	return mi


func _build() -> void:
	if def.has("archetype") and not is_boss:
		_build_kit()
		return
	_vis = Node3D.new()
	_vis.rotation_order = EULER_ORDER_YXZ
	_vis.scale = Vector3.ONE * scale_f
	add_child(_vis)
	var skin: String = EnemyDefs.SKINS.pick_random()
	var m_body := _mat(def.body)
	var m_limb := _mat(def.limb)
	var m_fist := _mat(def.fist)
	var m_head := _mat(skin)
	var m_acc := _mat(def.acc)
	for side: int in [1, -1]:
		var leg := Node3D.new()
		leg.position = Vector3(side * 0.12, 0.9, 0.0)
		_vis.add_child(leg)
		_box(Vector3(0.19, 0.9, 0.22), m_limb, leg, Vector3(0.0, -0.45, 0.0))
		if side > 0: _leg_l = leg
		else: _leg_r = leg
	_upper = Node3D.new()
	_upper.position.y = 0.92
	_vis.add_child(_upper)
	_box(Vector3(0.52, 0.62, 0.3), m_body, _upper, Vector3(0.0, 0.33, 0.0))
	_box(Vector3(0.27, 0.29, 0.27), m_head, _upper, Vector3(0.0, 0.8, 0.0))
	_box(Vector3(0.29, 0.07, 0.29), m_acc, _upper, Vector3(0.0, 0.86, 0.0))
	for key in ["L", "R"]:
		var side := 1.0 if key == "L" else -1.0
		_arms[key] = {
			side = side,
			u = _box(Vector3(0.14, 1.0, 0.14), m_limb, _upper),
			f = _box(Vector3(0.12, 1.0, 0.12), m_limb, _upper),
			fist = _box(Vector3(0.15, 0.15, 0.17), m_fist, _upper),
			sh = Vector3(side * 0.33, 0.56, 0.0), elbow = Vector3.ZERO, fp = Vector3.ZERO,
			cur = Vector3(side * 0.15, 0.62, 0.3), t = Vector3.ZERO,
			pole = Vector3(side * 0.8, -1.0, -0.5).normalized(),
		}


## Goon kit body. The prototype's arm poses are numbers around its box humanoid's shoulders (±0.33, 0.56 above the
## upper-body origin, arms 0.82 m); the kit's shoulders sit lower and its arms are shorter, so each target is
## re-expressed around the kit's shoulder and scaled by arm length (same pose shapes). Hit heights (EH) don't change.
func _build_kit() -> void:
	_vis = Node3D.new()
	_vis.rotation_order = EULER_ORDER_YXZ
	_vis.scale = Vector3.ONE * scale_f
	add_child(_vis)
	_upper = Node3D.new()
	_upper.position.y = 0.92
	_vis.add_child(_upper)
	body = GoonBody.new()
	_vis.add_child(body)
	if look.is_empty():
		look = GoonGen.generate(def.archetype, randi() % 100000)
	if build_override != "" and build_override in GoonGen.manifest().archetypes[def.archetype].builds:
		look.build = build_override
	# the build changes the numbers (health, speed, combos...): EnemyDefs.BUILDS
	def = EnemyDefs.with_build(def, look.get("build", "standard"))
	hp = def.hp
	hp_max = def.hp
	posture_max = def.posture
	for w in look.get("armor", []):
		if EnemyDefs.ARMOR.has(w.id):
			var ad: Dictionary = EnemyDefs.ARMOR[w.id]
			armor.append({ id = w.id, hp = ad.hp, hp_max = ad.hp, heights = ad.heights, guard = ad.get("guard", false) })
	body.apply_look(look)
	_mats.append(body.material)
	var sk := body.skeleton
	var kscale := GoonBody.BASE_SCALE
	var bi := {}
	for n in ["hips", "spine", "upperarm.L", "upperarm.R", "forearm.L", "hand.L", "thigh.L", "thigh.R"]:
		bi[n] = sk.find_bone(n)
	var g := {}
	for n in bi:
		g[n] = sk.get_bone_global_rest(bi[n])
	var arm_len: float = ((g["forearm.L"].origin - g["upperarm.L"].origin).length() + (g["hand.L"].origin - g["forearm.L"].origin).length()) * kscale + 0.05
	_kit = { bones = bi, rest = g, k = arm_len / 0.82 }
	_ik = TwoBoneIK3D.new()
	_ik.name = "ArmIK"
	sk.add_child(_ik)
	_ik.set("setting_count", 2)
	var i := 0
	for key in ["L", "R"]:
		var side := 1.0 if key == "L" else -1.0
		var sh_kit: Vector3 = g["upperarm." + key].origin * kscale - Vector3(0, 0.92, 0)
		var tgt := Marker3D.new()
		var pole := Marker3D.new()
		_upper.add_child(tgt)
		_upper.add_child(pole)
		var pole_dir := Vector3(side * 0.8, -1.0, -0.5).normalized()
		pole.position = sh_kit + pole_dir * 0.6
		_ik.set("settings/%d/root_bone_name" % i, "upperarm." + key)
		_ik.set("settings/%d/middle_bone_name" % i, "forearm." + key)
		_ik.set("settings/%d/end_bone_name" % i, "hand." + key)
		_ik.set("settings/%d/target_node" % i, _ik.get_path_to(tgt))
		_ik.set("settings/%d/pole_node" % i, _ik.get_path_to(pole))
		_arms[key] = {
			side = side, u = null, f = null, fist = null, target = tgt, sh_kit = sh_kit,
			sh = Vector3(side * 0.33, 0.56, 0.0), elbow = Vector3.ZERO, fp = Vector3.ZERO,
			cur = Vector3(side * 0.15, 0.62, 0.3), t = Vector3.ZERO,
			pole = pole_dir,
		}
		i += 1

## Drive the kit skeleton from the prototype pose values (called by _pose).
func _pose_kit(lean: float, twist: float, uy: float, sw: float) -> void:
	var sk := body.skeleton
	var bi: Dictionary = _kit.bones
	var g: Dictionary = _kit.rest
	var dy := (uy - 0.92) / GoonBody.BASE_SCALE
	var hips_g: Transform3D = g.hips
	# spine: lean + twist about its head, upper body lowered by dy (broken slump)
	var h: Vector3 = g.spine.origin
	var spine_g := Transform3D(Basis.IDENTITY, h + Vector3(0, dy, 0)) * Transform3D(Basis.from_euler(Vector3(lean, twist, 0.0)), Vector3.ZERO) \
			* Transform3D(Basis.IDENTITY, -h) * (g.spine as Transform3D)
	_set_pose(sk, bi.spine, hips_g.affine_inverse() * spine_g)
	for key in ["L", "R"]:
		var side := 1.0 if key == "L" else -1.0
		var th: Transform3D = g["thigh." + key]
		var leg_g := Transform3D(Basis.IDENTITY, th.origin) * Transform3D(Basis(Vector3.RIGHT, sw * side), Vector3.ZERO) \
				* Transform3D(Basis.IDENTITY, -th.origin) * th
		_set_pose(sk, bi["thigh." + key], hips_g.affine_inverse() * leg_g)
		var A: Dictionary = _arms[key]
		var kit_sh: Vector3 = A.sh_kit
		(A.target as Marker3D).position = kit_sh + ((A.cur as Vector3) - (A.sh as Vector3)) * float(_kit.k)


static func _set_pose(sk: Skeleton3D, b: int, local: Transform3D) -> void:
	sk.set_bone_pose_position(b, local.origin)
	sk.set_bone_pose_rotation(b, local.basis.get_rotation_quaternion())


## Damage looks: bruises as health drops (light ≤ 50 %, heavy ≤ 20 %), blood once hurt, dead face on a corpse.
func _update_damage_look() -> void:
	if body == null:
		return
	if state == "dead":
		body.set_damage(body.look.face.bruise, "heavy", "dead")
		return
	var k := hp / hp_max
	body.set_damage("heavy" if k <= 0.2 else ("light" if k <= 0.5 else "none"), "light" if k < 1.0 else "none",
			"hurt" if k <= 0.2 else "angry")


# ───────────── attacks (prototype planAttack / startAttack / nextCombo) ─────────────

func plan_attack() -> void:
	var n: int = mini(def.get("combo_max", 1), [1, 1, 2, 2, 2, 3, 3, 4, 5].pick_random()) if is_boss \
			else def.get("combo", [1]).pick_random()
	combo = []
	for i in n:
		combo.append({ height = randi_range(0, 2), dir = _pick_dir(),
				unblockable = i == n - 1 and randf() < def.get("unblock", 0.0),
				feint = i == 0 and randf() < def.get("feint", 0.0) })
	start_attack(combo.pop_front(), 1.0)


## Attack direction: equal (prototype) unless the build weights it (lean = mostly straights, heavy = mostly hooks).
func _pick_dir() -> String:
	var w: Dictionary = def.get("dir", {})
	if w.is_empty():
		return ["L", "R", "S"].pick_random()
	var r := randf() * (float(w.L) + float(w.R) + float(w.S))
	if r < float(w.L):
		return "L"
	return "R" if r < float(w.L) + float(w.R) else "S"


func start_attack(spec: Dictionary, mul: float) -> void:
	var ub: bool = spec.unblockable
	var w: float = randf_range(def.windup[0], def.windup[1]) * mul / float(GameData.cfg_get("enemy_speed")) * phase_mul * (1.25 if ub else 1.0)
	var hand: String = (("L" if randf() < 0.6 else "R") if spec.dir == "S" else spec.dir)
	atk = { height = 1 if ub else spec.height, dir = "S" if ub else spec.dir, hand = hand, unblockable = ub,
			windup = w, active = def.active, recover = def.recover * (1.4 if ub else 1.0),
			dmg = def.dmg * (1.6 if ub else 1.0), post = def.post, reach = def.reach * scale_f,
			feint_at = 0.5 if spec.feint else 0.0, cancel = spec.feint and randf() < 0.4, feinted = false,
			feint_flash = -1e9, impact_t = 0.0, wp = Vector3.ZERO, parried = false }
	guarding = false
	set_state("windup")
	if ub:
		Fight.play("tell_red", [Fight.pan_for(self)])
	else:
		Fight.play("tell", [atk.height, Fight.pan_for(self)])


func next_combo() -> void:
	if combo.size() > 0 and not (state in ["dead", "broken"]):
		start_attack(combo.pop_front(), 0.72)
		return
	atk = {}
	combo = []
	next_atk_t = Fight.now + (randf_range(450.0, 1300.0) if is_boss else randf_range(900.0, 1800.0))
	set_state("stalk")


# ───────────── per frame (prototype updateEnemy, boss / spar path) ─────────────

func _process(delta: float) -> void:
	var dt := delta
	var now := Fight.now
	var p := Fight.player
	if p == null:
		return
	var to_p := p.global_position - global_position
	to_p.y = 0.0
	dist = maxf(to_p.length(), 0.001)
	var u := to_p / dist
	var want_yaw := atan2(to_p.x, to_p.z)
	var mv := Vector3.ZERO
	var turn := 8.0
	var sp: float = def.speed
	var k := now - st
	if state == "dead":
		_update_dead(dt)
		_pose(dt)
		return
	if not (state in ["broken", "dead"]) and now - last_post_t > 1500.0:
		var rate: float = def.regen * (0.35 + 0.65 * hp / hp_max) if is_boss else def.regen
		posture = maxf(0.0, posture - rate * dt * (1.3 if guarding else 1.0))
	match state:
		"stalk":
			guarding = is_boss or def.get("guards", false)    # prototype: goons only guard if their type does
			if not is_boss and guarding and now > guard_swap_t:   # prototype blocker: half the time your stance
				guard_h = Fight.combat.stance if (randf() < 0.5 and Fight.combat) else randi_range(0, 2)
				guard_swap_t = now + randf_range(1100.0, 2400.0)
			if is_boss and now > guard_swap_t:
				var tot: float = heights_seen[0] + heights_seen[1] + heights_seen[2]
				if tot > 0.5 and randf() < def.get("guard_adapt", 0.0):
					guard_h = heights_seen.find(heights_seen.max())
				else:
					guard_h = randi_range(0, 2)
				heights_seen = heights_seen.map(func(v): return v * 0.6)
				guard_swap_t = now + randf_range(900.0, 2000.0)
			mv = u * clampf((dist - 2.0) * 2.0, -1.0, 1.0) * sp * 0.85
			if now > strafe_swap:
				strafe_dir = [-1, 1, 1, -1, 0].pick_random()
				strafe_swap = now + randf_range(700.0, 1600.0)
			mv += Vector3(-u.z, 0.0, u.x) * strafe_dir * 1.1
			if now > next_atk_t and dist < 2.7:
				plan_attack()
		"windup":
			var a := atk
			var pr: float = k / a.windup
			turn = 5.0 if pr < 0.7 else 1.2
			if dist > 1.4:
				mv = u * minf(sp * 0.7, (dist - 1.35) * 3.0)
			if a.feint_at > 0.0 and not a.feinted and pr >= a.feint_at:
				a.feinted = true
				if a.cancel:
					Fight.play("feint", [Fight.pan_for(self)])
					atk = {}
					combo = []
					set_state("recover")
					recover_dur = 240.0
					next_atk_t = now + (150.0 if is_boss else randf_range(120.0, 300.0))
				else:
					a.height = ([0, 1, 2].filter(func(h): return h != a.height)).pick_random()
					a.windup += 200.0
					a.feint_flash = now
					Fight.play("feint", [Fight.pan_for(self)])
					Fight.play("tell", [a.height, Fight.pan_for(self)])
			if state == "windup" and now >= st + a.windup:
				a.impact_t = st + a.windup
				a.wp = _arms[a.hand].cur
				set_state("strike")
				if Fight.combat:
					Fight.combat.impact(self, a)
		"strike":
			if k >= atk.get("active", 90.0):
				set_state("recover")
				recover_dur = atk.get("recover", 400.0)
		"recover":
			turn = 3.0
			if k >= recover_dur:
				next_combo()
		"recoil":
			turn = 1.0
			if k > recoil_dur:
				atk = {}
				next_atk_t = now + randf_range(300.0, 800.0)
				set_state("stalk")
		"stagger":
			turn = 2.0
			if k > stagger_dur:
				set_state("stalk")
		"broken":
			turn = 0.0
			if k > (3200.0 if is_boss else 2400.0):
				posture = posture_max * 0.5
				set_state("stalk")
		"down":
			turn = 0.0
			if k > 1300.0:
				set_state("getup")
		"getup":
			turn = 0.0
			if k > 450.0:
				set_state("stalk")
	if state != "stalk":
		guarding = false
	var dy := Fight.wrap_angle(want_yaw - yaw)
	yaw += clampf(dy, -turn * dt, turn * dt)
	vel.x = Fight.damp(vel.x, mv.x, 10.0, dt)
	vel.z = Fight.damp(vel.z, mv.z, 10.0, dt)
	var pos := global_position + (vel + kv) * dt
	kv *= exp(-dt * 7.0)
	pos = Fight.collide(pos, 0.38 * scale_f)
	global_position = Vector3(pos.x, 0.0, pos.z)
	_pose(dt)


# ───────────── the player hits us (prototype hitEnemy / counterParry / breakEnemy / doFinisher) ─────────────

func take_hit(a: Dictionary, data: AttackData) -> void:
	var now := Fight.now
	if state == "broken":
		do_finisher()
		return
	var busy := state in ["windup", "strike", "recoil", "stagger", "down", "getup", "recover"]
	if guarding and not busy and guard_h == a.height:
		var br: Variant = _armor_piece(-1)               # bracers: soak the blocked posture until they break
		add_posture(data.posture * 0.6 * (0.5 if br != null else 1.0))
		if br != null:
			br.hp -= data.damage
			if br.hp <= 0.0:
				_break_armor(br)
		Fight.play("block", [Fight.pan_for(self)])
		Fight.hitstop(35.0)
		Fight.shake(0.1)
		if not Fight.combat.action.is_empty():
			Fight.combat.action.rec += 110.0
		Fight.readout("BLOCKED · their guard is %s — hit another height" % PlayerCombat.HN[guard_h], "warn")
		if is_boss:
			block_streak += 1
			if randf() < 0.2 + 0.15 * block_streak:
				_counter_parry()
				return
		if posture >= posture_max:
			break_enemy()
		return
	block_streak = 0
	var rec := state == "recoil"
	var dmg := data.damage * (1.5 if rec else 1.0) * (0.6 if state == "down" else 1.0)
	# armor pieces at the hit height take the hit first; the goon only gets hurt once that height is bare
	var piece: Variant = _armor_piece(a.height)
	var armored := false
	if piece != null:
		piece.hp -= dmg
		dmg = 0.0
		if piece.hp <= 0.0:
			_break_armor(piece)                  # the breaking hit lands its stagger
		else:
			armored = true
			Fight.readout("ARMOR · %s %d%%%s" % [_armor_name(piece.id), roundi(100.0 * piece.hp / piece.hp_max), _open_heights()], "warn")
	hp -= dmg
	add_posture(data.posture * (1.6 if rec else 1.0) * (0.5 if armored else 1.0))
	flash_t = now
	hit_t = now
	hit_dir = (-1.0 if a.hand == &"L" else 1.0) if a.kind == &"hook" else 0.0
	if is_boss:
		heights_seen[a.height] += 1.0
	var kd := global_position - Fight.player.global_position
	kd.y = 0.0
	kv += kd.normalized() * (2.2 if a.kind == &"hook" else 1.3) * float(def.get("knock", 1.0))
	var shrug: bool = def.get("shrug", false) and a.kind == &"straight" and not rec
	if not (def.get("armor", false) or is_boss or armored or shrug) and state in ["windup", "stalk", "recover"]:
		if state == "windup":
			Fight.readout("INTERRUPTED", "good")
		combo = []
		atk = {}
		Fight.drop_pending(self)
		set_state("stagger")
		stagger_dur = 380.0 if a.kind == &"hook" else 260.0
	Fight.play("hit", [a.kind == &"hook", Fight.pan_for(self)])
	Fight.hitstop(62.0 if a.kind == &"hook" else 42.0)
	Fight.shake(0.2 if a.kind == &"hook" else 0.12)
	Fight.fov_kick += 1.2 if a.kind == &"hook" else 0.6
	if hp <= 0.0:
		hp = 0.0
		if is_boss:
			break_enemy()
		else:
			kill(kd.normalized(), 7.0 if a.kind == &"hook" else 5.0)   # prototype killEnemy
		return
	_update_damage_look()
	if posture >= posture_max:
		break_enemy()


func _counter_parry() -> void:
	Fight.combat.countered()
	Fight.play("parry", [1, Fight.pan_for(self)])
	block_streak = 0
	combo = []
	start_attack({ height = randi_range(0, 2), dir = ["L", "R", "S"].pick_random(), unblockable = false, feint = false }, 0.6)


## The player parried our attack (prototype onParry, enemy half).
func on_parried(a: Dictionary) -> void:
	if posture >= posture_max:
		break_enemy()
		return
	if is_boss and combo.size() > 0:
		a.parried = true
		set_state("recover")
		recover_dur = 230.0
	else:
		combo = []
		set_state("recoil")
		recoil_dur = 420.0 if is_boss else 560.0


## The player slipped our unblockable (prototype onSlip, enemy half).
func on_slipped() -> void:
	add_posture(20.0)
	combo = []
	set_state("recoil")
	recoil_dur = 600.0
	if posture >= posture_max:
		break_enemy()


func break_enemy() -> void:
	Fight.drop_pending(self)
	combo = []
	atk = {}
	guarding = false
	posture = posture_max
	set_state("broken")
	Fight.play("broken", [Fight.pan_for(self)])
	Fight.hitstop(90.0)
	Fight.shake(0.25)
	Fight.callout("POSTURE BROKEN" if is_boss else "OPEN", "parry")
	if is_boss:
		Fight.readout("FINISH HIM · punch now", "good")


func do_finisher() -> void:
	var kd := global_position - Fight.player.global_position
	kd.y = 0.0
	kd = kd.normalized()
	Fight.hitstop(150.0)
	Fight.slowmo(0.25, 650.0)
	Fight.shake(0.75)
	Fight.fov_kick += 7.0
	Fight.flash = 0.75
	Fight.glitch(0.9)
	Fight.play("finisher")
	Fight.stats.finishers += 1
	if not is_boss:
		kill(kd, 12.0)
		Fight.callout("LIGHTS OUT", "big")
		return
	var practice: bool = def.get("practice", false)
	if not practice:
		marks -= 1
		if marks <= 0:                       # prototype bossDefeated(): the last mark puts the boss down for good
			kill(kd, 10.0)
			Fight.slowmo(0.22, 1500.0)
			Fight.callout("THE BLOCK KNOWS YOUR NAME", "big")
			return
	hp = hp_max
	posture = 0.0
	phase_mul *= 0.9
	kv += kd * 5.0
	set_state("down")
	Fight.callout("LIGHTS OUT" if practice else "REMEMBER THE NAME", "big")


## Prototype killEnemy(e, dir, force): the enemy is knocked out and flies (force 12 = finisher). It stays down.
## gore_part: "head" / "forearm.L" / "forearm.R" comes off (kit goons, gore setting on). The brief's triggers are
## weapon kills (katana finisher and IAI decapitate; heavy katana / knife kills can take a forearm), which arrive with
## the weapon port; until then nothing passes a part.
# ───────────── armor pieces (EnemyDefs.ARMOR) ─────────────

## The intact piece covering a height (0-2), or the intact bracers (-1). First worn takes the hits.
func _armor_piece(h: int):
	for p in armor:
		if p.hp > 0.0 and ((h < 0 and p.guard) or (h >= 0 and h in p.heights)):
			return p
	return null


func _break_armor(p: Dictionary, quiet := false) -> void:
	p.hp = 0.0
	var kd := global_position - Fight.player.global_position
	kd.y = 0.0
	if body:
		body.break_armor(p.id, kd.normalized() * 3.5 + Vector3.UP * 2.5)
	if quiet:
		return
	Fight.play("block", [Fight.pan_for(self)])
	Fight.hitstop(60.0)
	Fight.shake(0.25)
	Fight.readout("ARMOR BROKEN · %s%s" % [_armor_name(p.id), _open_heights()], "good")


## True if intact armor covers height h (0-2). Bracers don't count (they guard, they don't cover a height).
func armored_at(h: int) -> bool:
	return _armor_piece(h) != null


## Intact pieces that cover a height (bracers not counted).
func pieces_left() -> int:
	var n := 0
	for p in armor:
		if p.hp > 0.0 and not p.guard:
			n += 1
	return n


## A parry on this goon (not in the prototype; GameData "armor_parry"). Returns the names of the pieces the parry
## knocked off, or [] if the goon has no armor in the way and the parry should kill.
##   height — the riposte lands where you guarded: every piece at the parried attack's height comes off.
##            A parry at a bare height kills, so a riot goon dies on the first parry of an attack at an opened height.
##   all    — the first parry strips every piece (bracers too); the next one kills.
##   piece  — each parry knocks off one piece (the one at the attack's height first); kills once no armor is left.
func parry_armor(h: int) -> Array:
	var mode: String = GameData.cfg_get("armor_parry")
	var hit := []
	if mode == "height":
		var p: Variant = _armor_piece(h)
		while p != null:
			hit.append(p)
			p.hp = 0.0
			p = _armor_piece(h)
	else:
		for p in armor:
			if p.hp > 0.0 and (mode == "all" or not p.guard):
				hit.append(p)
		if mode == "piece" and hit.size() > 0:
			var first: Variant = _armor_piece(h)
			hit = [first if first != null else hit[0]]
	var names := []
	for p in hit:
		_break_armor(p, true)
		names.append(_armor_name(p.id))
	return names


static func _armor_name(id: String) -> String:
	return id.replace("_", " ").to_upper()


## " · go HIGH / LOW" — the heights with no intact armor (empty if none are bare).
func _open_heights() -> String:
	var open := []
	for hh in 3:
		if _armor_piece(hh) == null:
			open.append(PlayerCombat.HN[hh])
	return " · go %s" % " / ".join(open) if open.size() > 0 and open.size() < 3 else ""


## Armor left over all pieces (0-1), for the HUD tag; -1 if the goon wears none.
func armor_frac() -> float:
	var t := 0.0
	var m := 0.0
	for p in armor:
		t += p.hp
		m += p.hp_max
	return t / m if m > 0.0 else -1.0


func kill(dir: Vector3, force: float, gore_part := "") -> void:
	if state == "dead":
		return
	Fight.drop_pending(self)
	combo = []
	atk = {}
	guarding = false
	hp = 0.0
	set_state("dead")
	landed = false
	kv = Vector3(dir.x, 0.0, dir.z) * force
	vel = Vector3.ZERO
	vy = force * 0.45 + 1.0
	y = maxf(y, 0.01)
	spin = randf_range(-5.0, 5.0)
	flash_t = Fight.now
	Fight.play("crash", [0.3])
	Fight.enemy_killed.emit(self, Vector3(dir.x, 0.0, dir.z))      # Loot listens: cash and stim drops
	_update_damage_look()
	if gore_part != "" and body:
		body.dismember(gore_part, Vector3(dir.x, 0.0, dir.z).normalized() * force * 0.5 + Vector3.UP * 3.0)


## Prototype updateDead(): fly, spin, land, slide; a fast body hitting a wall stops dead.
func _update_dead(dt: float) -> void:
	var pos := global_position + kv * dt
	if not landed:
		y += vy * dt
		vy -= 25.0 * dt
		yaw += spin * dt
		if y <= 0.0:
			y = 0.0
			vy = 0.0
			landed = true
			Fight.play("hit", [true, Fight.pan_for(self)])
	else:
		kv *= exp(-dt * 5.0)
	var pushed := Fight.collide(pos, 0.4)
	if pushed.distance_to(pos) > 0.0001 and kv.length() > 4.0:
		kv *= 0.2
	global_position = Vector3(pushed.x, 0.0, pushed.z)


# ───────────── pose (prototype poseEnemy) ─────────────

func _pose(dt: float) -> void:
	var now := Fight.now
	var k := now - st
	var L: Dictionary = _arms.L
	var R: Dictionary = _arms.R
	var lean := 0.0
	var twist := 0.0
	var uy := 0.92
	var ks := 14.0
	var snap_h := ""
	var bob := sin(now * 0.007 + seed) * 0.015
	L.t = Vector3(0.15, 0.62 + bob, 0.3)
	R.t = Vector3(-0.15, 0.62 + bob, 0.3)
	if guarding:
		var gy: float = EH[guard_h] + 0.03
		L.t = Vector3(0.1, gy, 0.36)
		R.t = Vector3(-0.1, gy, 0.36)
	var a := atk
	if not a.is_empty() and state in ["windup", "strike"]:
		var s := 1.0 if a.hand == "L" else -1.0
		var hh: Dictionary = _arms[a.hand]
		var yh: float = EH[a.height]
		if state == "windup":
			var p := clampf(k / a.windup, 0.0, 1.0)
			var pe := _ease_out_cubic(clampf(p / 0.6, 0.0, 1.0))
			ks = 9.0
			if a.unblockable:
				L.t = Vector3(0.55, 0.78, -0.12)
				R.t = Vector3(-0.55, 0.78, -0.12)
				lean = -0.22 * pe
			elif a.dir == "S":
				hh.t = Vector3(s * 0.2, yh + 0.05, -0.14)
				twist = -s * 0.25 * pe
				lean = -0.05 * pe
			else:
				hh.t = Vector3(s * 0.55, yh + 0.03, -0.04)
				twist = -s * 0.5 * pe
			if p > 0.6:
				hh.t.x += sin(now * 0.08) * 0.01
		else:
			var p := clampf(k / a.active, 0.0, 1.0)
			var pe := _ease_out_cubic(p)
			if a.unblockable:
				L.t = Vector3(lerpf(0.55, 0.08, pe), 0.62, lerpf(-0.12, 0.8, pe))
				R.t = Vector3(lerpf(-0.55, -0.08, pe), 0.62, lerpf(-0.12, 0.8, pe))
				snap_h = "both"
				lean = 0.2 * pe
			else:
				if a.dir == "S":
					hh.t = (a.wp as Vector3).lerp(Vector3(s * 0.04, yh, 0.88), pe)
				else:
					hh.t = _bezier(a.wp, Vector3(s * 0.62, yh, 0.82), Vector3(-s * 0.12, yh, 0.68), pe)
					twist = s * 0.35 * pe
				snap_h = a.hand
				lean = 0.15 * pe
	match state:
		"recover":
			ks = 7.0
			lean = 0.06
			if not a.is_empty() and a.parried:
				var s := 1.0 if a.hand == "L" else -1.0
				_arms[a.hand].t = Vector3(s * 0.42, 0.9, 0.0)
				lean = -0.2
		"recoil":
			var p := clampf(k / recoil_dur, 0.0, 1.0)
			lean = -0.35 * (1.0 - p)
			if p < 0.6:
				L.t = Vector3(0.42, 0.9, 0.0)
				R.t = Vector3(-0.42, 0.9, 0.0)
			ks = 16.0
		"stagger":
			var p := clampf(k / stagger_dur, 0.0, 1.0)
			lean = -0.22 * (1.0 - p)
			L.t.y -= 0.15
			R.t.y -= 0.15
		"broken":
			lean = 0.38
			uy = 0.84
			twist = sin(now * 0.004) * 0.18
			L.t = Vector3(0.22, 0.08, 0.14)
			R.t = Vector3(-0.22, 0.08, 0.14)
			ks = 6.0
		"down", "getup", "dead":
			L.t = Vector3(0.45, 0.3, 0.05)
			R.t = Vector3(-0.45, 0.3, 0.05)
	if now - hit_t < 220.0:
		var q := 1.0 - (now - hit_t) / 220.0
		lean -= 0.25 * q
		twist += hit_dir * 0.3 * q
	_upper.rotation.x = Fight.damp(_upper.rotation.x, lean, 18.0, dt)
	_upper.rotation.y = Fight.damp(_upper.rotation.y, twist, 18.0, dt)
	_upper.position.y = Fight.damp(_upper.position.y, uy, 10.0, dt)
	for key in ["L", "R"]:
		var A: Dictionary = _arms[key]
		if snap_h == key or snap_h == "both":
			A.cur = A.t
		else:
			A.cur = (A.cur as Vector3).lerp(A.t, 1.0 - exp(-dt * ks))
		if body:
			continue                             # kit: _pose_kit places the IK targets
		_solve_ik(A)
		_set_seg(A.u, A.sh, A.elbow)
		_set_seg(A.f, A.elbow, A.fp)
		A.fist.position = A.fp
		A.fist.basis = (A.f as Node3D).basis.orthonormalized()
	var spd := Vector2(vel.x, vel.z).length()
	walk += dt * spd * 3.2
	var sw := sin(walk) * 0.55 * minf(1.0, spd / 2.0)
	if body:
		_pose_kit(_upper.rotation.x, _upper.rotation.y, _upper.position.y, sw)
	else:
		_leg_l.rotation.x = sw
		_leg_r.rotation.x = -sw
	var fall_t := 1.0 if state in ["down", "dead"] else (1.0 - clampf(k / 450.0, 0.0, 1.0) if state == "getup" else 0.0)
	fall = Fight.damp(fall, fall_t, 9.0, dt)
	_vis.rotation = Vector3(-fall * PI / 2.0, yaw, 0.0)
	_vis.position.y = y + fall * 0.15
	var fl := 0.9 if now - flash_t < 70.0 else (0.25 + 0.2 * sin(now * 0.02) if state == "broken" else 0.0)
	var flash := Color(fl, fl * 0.4 if state == "broken" else fl, 0.0 if state == "broken" else fl)
	for m in _mats:
		m.set_shader_parameter("emission_color", flash)


## Prototype solveIK(sh, target, l1, l2, pole): two-bone arm in upper-body space (upper 0.4, fore 0.42).
func _solve_ik(A: Dictionary) -> void:
	var l1 := 0.4
	var l2 := 0.42
	var sh: Vector3 = A.sh
	var d: Vector3 = A.cur - sh
	var dist_ := d.length()
	var dc := clampf(dist_, 0.05, l1 + l2 - 0.002)
	d = d / (dist_ if dist_ > 0.0 else 1.0)
	var ca := clampf((l1 * l1 + dc * dc - l2 * l2) / (2.0 * l1 * dc), -1.0, 1.0)
	var ang := acos(ca)
	var pole: Vector3 = A.pole
	var pp := (pole - d * pole.dot(d)).normalized()
	A.elbow = sh + d * cos(ang) * l1 + pp * sin(ang) * l1
	A.fp = sh + d * dc


## Prototype setSeg(mesh, a, b): a unit-length box stretched between two points.
func _set_seg(mesh: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var d := b - a
	var l := maxf(d.length(), 0.001)
	mesh.position = a + d * 0.5
	mesh.basis = Basis(Quaternion(Vector3.UP, d / l)) * Basis.from_scale(Vector3(1.0, l, 1.0))


## Indicator position for the HUD: where the attack marker / guard bar sits (prototype updateIndicators).
func marker_world(local: Vector3) -> Vector3:
	return _vis.global_transform * local


static func _ease_out_cubic(t: float) -> float:
	return 1.0 - pow(1.0 - t, 3.0)


static func _bezier(p0: Vector3, p1: Vector3, p2: Vector3, t: float) -> Vector3:
	var u := 1.0 - t
	return p0 * (u * u) + p1 * (2.0 * u * t) + p2 * (t * t)
