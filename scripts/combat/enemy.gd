class_name Enemy
extends Node3D
## An opponent. Port of game.js createEnemy / buildHumanoid (PS2 box body), planAttack, startAttack, nextCombo,
## updateEnemy (boss / spar states), poseEnemy, hitEnemy, counterParry, breakEnemy, doFinisher.
## Body: goon types (defs with an "archetype") use the modelled goon kit (GoonBody); bosses and the sparring partner
## still use the prototype's box humanoid until they have models. The pose code is the same for both: arm targets in
## upper-body space, spine lean / twist, leg swing; on the kit it drives the skeleton (spine + thigh bones, TwoBoneIK3D
## arms).
## Ported: the boss / sparring path (stalk, adaptive guard, combos, feints, unblockables, recoil, stagger,
## broken, finisher, down / get up), goon death, blocker guards, armor, and (Dec 7) the horde: goons in a level walk
## in from a door ("enter"), circle you at 2.8-4.3 m ("approach") and only close in to attack while they hold an
## attack token from the HordeDirector (prototype director(): Sifu-style, 2 attackers at a time).
##
## Faces +Z (Vector3.MODEL_FRONT) like the prototype's humanoid. Movement is the prototype's own (no physics body):
## it slides along the arena's wall boxes (Fight.boxes).

const EH := [0.70, 0.33, -0.03]          ## attack heights in upper-body space: high, mid, low
const SURFACE := preload("res://shaders/ps2/ps2_surface.gdshader")
const BOSS_BODY := preload("res://scripts/chr/boss_body.gd")   # preloaded by path: works before the class cache updates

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
## Floor height under us (world y of global_position). 0 on flat levels; multi-storey levels (L06 roofs, stairs,
## the L07 stage) ask Fight.ground_at. y above is the body's offset from this floor (jumps, throws, falls).
var ground := 0.0
var level_id := ""                           ## set before adding: "usa_L03" etc. dresses goons in the level's look (GoonGen.generate_level)
var role := ""                               ## set before adding: a level_looks sub-pool ("bodyguards" in usa_L06)
var _over_ledge := false                     ## thrown over a rooftop parapet: no walls stop the body while it falls
var _sink := false                           ## thrown into the harbour: the body sinks instead of landing
var fall := 0.0
var walk := 0.0
var recover_dur := 0.0
var recoil_dur := 500.0
var stagger_dur := 300.0
var block_streak := 0
var inside := true
@warning_ignore("shadowed_global_identifier")
var seed := randf() * 10.0
var vy := 0.0
var spin := 0.0
var landed := true
## Horde (Dec 7, prototype director / approach): set by the level before adding. Goons with horde on use "approach"
## instead of "stalk" and only attack while they hold a token (HordeDirector hands them out).
var horde := false
var token := false
var token_t := 0.0
var ring_dist := randf_range(2.8, 4.3)       ## where a goon without a token waits (prototype ringDist)
var entry := Vector3.INF                     ## door "entry" point: walk here first (state "enter"), then fight
var gun := ""                                ## "pistol" / "shotgun" while holding one (gunner AI); "" = none
var gun_ammo := 0
var next_shot_t := 0.0
var aim := {}                                ## { h, sg, dur, lock_at, locked, origin, dir } while aiming
var melee := ""                              ## set before adding: a melee weapon in hand ("knife" / "bat" / "katana")
var bleed_until := 0.0                       ## knife bleed (prototype): 3 hp/s
var decap_next := false                      ## the killing blow takes the head (katana, headshot, close shotgun)
var forearm_next := ""                       ## ... or a forearm ("forearm.L")
var grab_t := 0.0
var last_hit_at := Vector3.ZERO      ## where the last hit landed (damage number spawn point)
var _num_hp := -1.0
var _num_acc := 0.0
var _num_t := 0.0
var thrown_hits := []
## Cutscenes (state "cs"): cs_pose(enemy, seconds) -> { lean, twist, uy, L, R (upper-body arm targets), legs, snap, ks }.
var cs_pose := Callable()
var cs_t0 := 0.0
var _cs_legs := -99.0
var _cs_knees := 0.0
var _splatted := false

var _vis: Node3D
var _upper: Node3D
var _leg_l: Node3D
var _leg_r: Node3D
var _arms := {}
var _mats: Array[ShaderMaterial] = []
## Kit body (goons): the model, its arm IK, and the build's rest data the pose code works from.
var body: GoonBody
var boss_body                                ## BossBody (scripts/chr/boss_body.gd) when the def has a "model"
var _sk: Skeleton3D                          ## the skeleton the pose drives (goon kit or boss model); null = box body
var _fly_done := {}                          ## boss items already knocked off (def.fly_off)
var _breaks := 0
var _hits_in := 0                            ## hits that got through (fly_off "hit")
var _finishers := 0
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
	if horde and not is_boss:
		set_state("enter" if entry != Vector3.INF else "approach")
		next_atk_t = Fight.now + randf_range(300.0, 1000.0)
	else:
		set_state("stalk")
		next_atk_t = Fight.now + 1500.0


## The state an enemy goes back to between attacks: bosses / the sparring partner stalk, horde goons approach.
func idle_state() -> String:
	return "approach" if horde and not is_boss else "stalk"


func has_gun() -> bool:
	return gun != ""


## Hand the attack token back (prototype release(e)).
func release() -> void:
	token = false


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
	if def.has("model"):
		_build_model()
		return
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
		if level_id != "":
			look = GoonGen.generate_level(def.archetype, randi() % 100000, level_id, role)
		else:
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
	_setup_kit_rig(body.skeleton)
	gun = String(def.get("gun", ""))
	if gun != "":
		gun_ammo = randi_range(WeaponDefs.GUNS[gun].ammo[0], WeaponDefs.GUNS[gun].ammo[1])
		next_shot_t = Fight.now + randf_range(900.0, 1800.0)
	elif melee != "" and WeaponDefs.ENEMY_MELEE.has(melee):
		var m: Dictionary = WeaponDefs.ENEMY_MELEE[melee]
		def = def.duplicate(true)
		def.dmg = float(def.dmg) * m.dmg
		def.windup = [float(def.windup[0]) * m.windup, float(def.windup[1]) * m.windup]
		if m.combo_add > 0:
			def.combo = (def.combo as Array).map(func(c): return mini(4, int(c) + m.combo_add))
		body.set_weapon(melee)


## Boss with its own model (def.model = res path without extension: <model>.glb + <model>.json, see BossBody).
## Same skeleton as the goon kit, so it is posed by the same code.
func _build_model() -> void:
	_vis = Node3D.new()
	_vis.rotation_order = EULER_ORDER_YXZ
	_vis.scale = Vector3.ONE * scale_f
	add_child(_vis)
	_upper = Node3D.new()
	_upper.position.y = 0.92
	_vis.add_child(_upper)
	boss_body = BOSS_BODY.new()
	_vis.add_child(boss_body)
	boss_body.setup(def.model)
	for m in boss_body.materials:
		_mats.append(m)
	_setup_kit_rig(boss_body.skeleton)


## Arm IK and the bone table for a model on the shared 17-bone rig (goon kit or boss model).
func _setup_kit_rig(sk: Skeleton3D) -> void:
	_sk = sk
	var kscale := GoonBody.BASE_SCALE
	var bi := {}
	for n in ["hips", "spine", "upperarm.L", "upperarm.R", "forearm.L", "hand.L", "thigh.L", "thigh.R", "shin.L", "shin.R"]:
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
func _pose_kit(lean: float, twist: float, uy: float, sw: float, legs := -99.0, knees := 0.0) -> void:
	var sk := _sk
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
		var swing := sw * side if legs < -98.0 else legs    # legs: both thighs forward (sitting)
		var leg_g := Transform3D(Basis.IDENTITY, th.origin) * Transform3D(Basis(Vector3.RIGHT, swing), Vector3.ZERO) \
				* Transform3D(Basis.IDENTITY, -th.origin) * th
		_set_pose(sk, bi["thigh." + key], hips_g.affine_inverse() * leg_g)
		var shin_b: int = bi.get("shin." + key, -1)
		if shin_b >= 0:                               # knees: bend the shin back down (sitting); 0 = rest
			var shin_rest: Transform3D = th.affine_inverse() * (g["shin." + key] as Transform3D)
			if absf(knees) > 0.001:
				var ax := (th.basis.inverse() * Vector3.RIGHT).normalized()
				shin_rest = Transform3D(Basis(ax, knees) * shin_rest.basis, shin_rest.origin)
			_set_pose(sk, shin_b, shin_rest)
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
	release()
	next_atk_t = Fight.now + (randf_range(450.0, 1300.0) if is_boss else randf_range(900.0, 1800.0))
	set_state(idle_state())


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
	_damage_numbers(now)
	if state == "dead":
		_update_dead(dt)
		_pose(dt)
		return
	if state == "cs":                                # a cutscene poses us (cs_pose)
		_pose(dt)
		return
	if Fight.cinematic and Fight.cine_target != null and Fight.cine_target != self and not (state in ["grabbed", "thrown"]):
		# a cutaway (parry kill / finisher) is playing: hold still, and push every timer on by the time that passes,
		# so no wind-up lands the instant the camera comes back (Dec 7, stun-lock fix)
		var ms := dt * 1000.0
		st += ms
		next_atk_t += ms
		next_shot_t += ms
		token_t += ms
		_pose(dt)
		return
	if state == "grabbed":
		_update_grabbed()
		_pose(dt)
		return
	if state == "thrown":
		_update_thrown(dt)
		_pose(dt)
		return
	if bleed_until > now:                            # knife bleed (prototype updateGore)
		hp -= 3.0 * dt
		if randf() < 0.15:
			Fight.burst(global_position + Vector3.UP * 1.1, Vector3.ZERO, 1, 0.3)
		if hp <= 0.0 and not is_boss:
			kill(Vector3(sin(yaw + PI), 0.0, cos(yaw + PI)), 2.0)
			return
	if not (state in ["broken", "dead"]) and now - last_post_t > 1500.0:
		var rate: float = def.regen * (0.35 + 0.65 * hp / hp_max) if is_boss else def.regen
		posture = maxf(0.0, posture - rate * dt * (1.3 if guarding else 1.0))
	inside = state != "enter"
	var gh := _gunner_handles()
	if gh:                                           # prototype gunnerThink: keeps its distance, aims, fires
		var r := _gunner_think(dist, u, dt)
		mv = r[0]
		turn = r[1]
	match "" if gh else state:
		"enter":
			var to_e := entry - global_position
			to_e.y = 0.0
			# Dec 14: give up the walk-in after 2.5 s (it takes ~1 s). A prop between the door and its entry point
			# (L06 DOOR_01's trash bags) held a goon in "enter" forever: unhittable, and the area never cleared.
			if to_e.length() < 0.7 or entry == Vector3.INF or now - st > 2500.0:
				set_state(idle_state())
			else:
				mv = to_e.normalized() * sp
		"approach":                                          # prototype updateEnemy 'approach' (horde goons)
			if def.get("guards", false):
				guarding = true
				if now > guard_swap_t:
					guard_h = Fight.combat.stance if (randf() < 0.5 and Fight.combat) else randi_range(0, 2)
					guard_swap_t = now + randf_range(1100.0, 2400.0)
			var want := 1.45 if token else ring_dist
			mv = u * clampf((dist - want) * 2.2, -1.0, 1.0) * sp
			if not token:
				if now > strafe_swap:
					strafe_dir = [-1, 1, 0].pick_random()
					strafe_swap = now + randf_range(900.0, 2200.0)
				mv += Vector3(-u.z, 0.0, u.x) * strafe_dir * sp * 0.4
			if token and dist < 1.95 and now > next_atk_t:
				plan_attack()
			elif token and now - token_t > 4500.0:
				release()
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
				release()
				next_atk_t = now + randf_range(300.0, 800.0)
				set_state(idle_state())
		"stagger":
			turn = 2.0
			if k > stagger_dur:
				set_state(idle_state())
		"broken":
			turn = 0.0
			if k > (3200.0 if is_boss else 2400.0):
				posture = posture_max * 0.5
				set_state(idle_state())
		"down":
			turn = 0.0
			if k > 1300.0:
				set_state("getup")
		"getup":
			turn = 0.0
			if k > 450.0:
				set_state(idle_state())
	if not (state in ["stalk", "approach"]) or has_gun():
		guarding = false
	var dy := Fight.wrap_angle(want_yaw - yaw)
	yaw += clampf(dy, -turn * dt, turn * dt)
	vel.x = Fight.damp(vel.x, mv.x, 10.0, dt)
	vel.z = Fight.damp(vel.z, mv.z, 10.0, dt)
	var pos := global_position + (vel + kv) * dt
	kv *= exp(-dt * 7.0)
	pos = Fight.collide(pos, 0.38 * scale_f, ground)
	global_position = _on_ground(pos, false)
	_pose(dt)


# ───────────── the player hits us (prototype hitEnemy / counterParry / breakEnemy / doFinisher) ─────────────

func take_hit(a: Dictionary, data: AttackData) -> void:
	var now := Fight.now
	if state == "broken":
		do_finisher()
		return
	var busy := state in ["windup", "strike", "recoil", "stagger", "down", "getup", "recover"]
	var M: Dictionary = a.get("move", {})
	var wid: String = a.get("weapon", "")
	var W: Dictionary = WeaponDefs.WEAPONS.get(wid, {})
	var hp_at := marker_world(Vector3(0.0, EH[a.height] + 0.92, 0.0))
	last_hit_at = hp_at
	if guarding and not busy and guard_h == a.height and M.get("gbreak", false):      # bat SLAM smashes a guard
		add_posture(data.posture)
		guarding = false
		flash_t = now
		Fight.play("weapon_hit", ["bat", Fight.pan_for(self)])
		Fight.hitstop(80.0)
		Fight.shake(0.35)
		Fight.sparks(hp_at, Color("#d8cdb3"), 10, 3.0)
		Fight.impact(hp_at, (global_position - Fight.player.global_position).normalized(), "blunt")
		Fight.combo_add("GUARD SMASH")
		Fight.callout("GUARD SMASHED", "parry")
		if not is_boss:
			Fight.drop_pending(self)
			combo = []
			atk = {}
			release()
			set_state("stagger")
			stagger_dur = 650.0
		if posture >= posture_max:
			break_enemy()
		return
	if guarding and not busy and guard_h == a.height and not M.get("unblock", false):
		var br: Variant = _armor_piece(-1)               # bracers: soak the blocked posture until they break
		add_posture(data.posture * 0.6 * (0.5 if br != null else 1.0))
		if br != null:
			br.hp -= data.damage
			if br.hp <= 0.0:
				_break_armor(br)
		Fight.play("clang" if wid in ["knife", "katana"] else "block", [Fight.pan_for(self)])
		Fight.hitstop(35.0)
		Fight.shake(0.1)
		Fight.sparks(hp_at, Color("#d8cdb3"), 5, 2.0)
		Fight.impact(hp_at, (Fight.player.global_position - global_position).normalized(), "block")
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
	var bleed: bool = W.get("bleed", false)
	var punish := rec or (bleed and state in ["stagger", "down"])
	var dmg := data.damage * ((2.0 if bleed else 1.5) if punish else 1.0) * (0.6 if state == "down" and not bleed else 1.0)
	if punish and bleed and not is_boss:
		Fight.callout("SHANKED", "parry")
	if bleed:
		bleed_until = now + 4000.0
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
	if M.has("knock") or W.has("knock"):
		kv += kd.normalized() * float(M.get("knock", W.get("knock", 0.0))) * float(def.get("knock", 1.0))
	Fight.burst(hp_at, kd.normalized(), 10 if wid != "" else 4, 3.0 if wid != "" else 2.0)
	Fight.sparks(hp_at, Color("#f2ead8"), 6, 3.0)
	var fx := "block" if armored else ("blade" if wid in ["knife", "katana"] else ("blunt" if wid == "bat" else ("heavy" if a.kind == &"hook" or rec else "light")))
	Fight.impact(hp_at, kd.normalized(), fx)
	Fight.combo_add("KILL" if hp <= 0.0 else "HIT")
	var shrug: bool = def.get("shrug", false) and a.kind == &"straight" and not rec
	if not (def.get("armor", false) or is_boss or armored or shrug) and state in ["windup", "stalk", "approach", "recover", "aim", "gun_recover"]:
		if state == "windup":
			Fight.readout("INTERRUPTED", "good")
		combo = []
		atk = {}
		aim = {}
		release()
		Fight.drop_pending(self)
		set_state("stagger")
		stagger_dur = 380.0 if a.kind == &"hook" else 260.0
	if wid != "":
		Fight.play("weapon_hit", [M.get("sfx", wid), Fight.pan_for(self)])
	else:
		Fight.play("hit", [a.kind == &"hook", Fight.pan_for(self)])
	Fight.hitstop(110.0 if M.get("unblock", false) else (62.0 if a.kind == &"hook" else 42.0))
	Fight.shake(0.2 if a.kind == &"hook" else 0.12)
	Fight.fov_kick += 1.2 if a.kind == &"hook" else 0.6
	if not armored:
		_hits_in += 1
		_fly_off_check("hit")
	_fly_off_check("hp")
	if hp <= 0.0:
		hp = 0.0
		if is_boss:
			break_enemy()
		else:
			if M.get("unblock", false) and W.get("decap", false):
				decap_next = true                    # katana IAI takes the head
			elif bleed and randf() < 0.35:
				forearm_next = "forearm.L" if randf() < 0.5 else "forearm.R"
			kill(kd.normalized(), 9.0 if M.has("knock") else (7.0 if a.kind == &"hook" else 5.0))   # prototype killEnemy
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


## The player parried our attack (prototype onParry, enemy half). A parried gunner / armed goon loses the weapon.
func on_parried(a: Dictionary) -> void:
	if has_gun() or melee != "":
		disarm(true)
	if posture >= posture_max:
		break_enemy()
		return
	if is_boss and combo.size() > 0:
		a.parried = true
		set_state("recover")
		recover_dur = 230.0
	else:
		combo = []
		release()
		set_state("recoil")
		recoil_dur = 420.0 if is_boss else 560.0


## The player slipped our unblockable (prototype onSlip, enemy half).
func on_slipped() -> void:
	add_posture(20.0)
	combo = []
	release()
	set_state("recoil")
	recoil_dur = 600.0
	if posture >= posture_max:
		break_enemy()


func break_enemy() -> void:
	Fight.drop_pending(self)
	release()
	combo = []
	atk = {}
	guarding = false
	posture = posture_max
	set_state("broken")
	_breaks += 1
	_fly_off_check("break")
	Fight.play("broken", [Fight.pan_for(self)])
	Fight.hitstop(90.0)
	Fight.shake(0.25)
	Fight.callout("POSTURE BROKEN" if is_boss else "OPEN", "parry")
	if is_boss:
		Fight.readout("FINISH HIM · punch now", "good")


func do_finisher() -> void:
	Fight.combo_add("FINISHER")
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
	_finishers += 1
	_fly_off_check("finisher")
	Fight.burst(global_position + Vector3.UP * 1.5, kd, 26, 5.0)
	if Fight.gore:
		Fight.gore.floor_splat(global_position.x + kd.x * 0.8, global_position.z + kd.z * 0.8, 1.1)
	if Fight.dist_to(self) < 2.6:
		Fight.screen_splat.emit(0.45)
	var pw: Dictionary = Fight.combat.weapon if Fight.combat else {}
	if not is_boss and WeaponDefs.WEAPONS.get(pw.get("id", ""), {}).get("decap", false):
		decap_next = true                            # katana finisher takes the head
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


## Boss items that get knocked off during the fight (def.fly_off, EnemyDefs.BOSSES). Each entry:
##   { item = "face/visor", on = "hp" | "break" | "finisher", at = health share of the current mark (hp) or a count }
## "hp" fires on the hit that takes him to that share or lower, "break" on the nth posture break, "finisher" on the
## nth finisher. The piece flies off as a RigidBody3D (BossBody.knock_off) and the body under it shows.
func _fly_off_check(kind: String) -> void:
	if boss_body == null:
		return
	for ev: Dictionary in def.get("fly_off", []):
		if ev.on != kind or _fly_done.has(ev.item) or not boss_body.wears(ev.item):
			continue
		var due := false
		match kind:
			"hp": due = hp / hp_max <= float(ev.at)
			"hit": due = _hits_in >= int(ev.at)
			"break": due = _breaks >= int(ev.at)
			"finisher": due = _finishers >= int(ev.at)
		if not due:
			continue
		_fly_done[ev.item] = true
		var away := global_position - (Fight.player.global_position if Fight.player else global_position + Vector3.BACK)
		away.y = 0.0
		away = away.normalized()
		var side := away.cross(Vector3.UP) * (hit_dir if hit_dir != 0.0 else randf_range(-1.0, 1.0))
		boss_body.knock_off(ev.item, away * randf_range(2.5, 4.0) + side * 2.0 + Vector3.UP * randf_range(2.5, 4.0))
		Fight.readout("%s · KNOCKED OFF" % boss_body.item_name(ev.item).to_upper(), "good")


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
	release()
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
	aim = {}
	if Fight.combat and Fight.combat.grabbed == self:
		Fight.combat.grabbed = null
	if not is_boss:
		Fight.stats["kills"] = int(Fight.stats.get("kills", 0)) + 1
	Fight.enemy_killed.emit(self, Vector3(dir.x, 0.0, dir.z))      # Loot listens: cash, stims and dropped weapons
	_update_damage_look()
	if gore_part == "" and decap_next:
		gore_part = "head"
	elif gore_part == "" and forearm_next != "":
		gore_part = forearm_next
	if gore_part != "" and body and GameData.cfg_get("gore"):
		body.dismember(gore_part, Vector3(dir.x, 0.0, dir.z).normalized() * force * 0.5 + Vector3.UP * 3.0)
		Fight.play("gore", [Fight.pan_for(self)])
		if gore_part == "head":
			Fight.play("gore", [Fight.pan_for(self)])
			Fight.callout("HEAD OFF", "big")
			if Fight.dist_to(self) < 3.0:
				Fight.screen_splat.emit(0.6)


## Prototype updateDead(): fly, spin, land, slide; a fast body hitting a wall stops dead.
func _update_dead(dt: float) -> void:
	var pos := global_position + kv * dt
	if landed and y > 0.05 and not _sink:          # slid off an edge: fall again
		landed = false
	if _over_ledge:                                  # over a parapet: falls past the roof edge, out of sight (L06)
		if not landed:
			y += vy * dt
			vy -= 25.0 * dt
			yaw += spin * dt
			if y < -7.0:
				visible = false
				landed = true
				Fight.play("thud", [])
		global_position = Vector3(pos.x, ground, pos.z)
		return
	if not landed:
		y += vy * dt
		vy -= 25.0 * dt
		yaw += spin * dt
		if _sink and y <= -0.9:                  # the harbour: gone under
			visible = false
			landed = true
		elif y <= 0.0 and not _sink:
			y = 0.0
			vy = 0.0
			landed = true
			Fight.play("hit", [true, Fight.pan_for(self)])
			if Fight.gore:
				Fight.gore.floor_splat(global_position.x, global_position.z, 1.3 if is_boss else 0.9)
				Fight.gore.pool(global_position.x, global_position.z, 1.6 if is_boss else 1.1)
	else:
		kv *= exp(-dt * 5.0)
	var pushed := pos if _over_ledge else Fight.collide(pos, 0.4, ground)
	if pushed.distance_to(pos) > 0.0001 and kv.length() > 4.0:
		var n := pushed - pos
		n.y = 0.0
		if Fight.gore and n.length() > 0.0001:
			Fight.gore.wall_splat(Vector3(pushed.x, ground + 0.9, pushed.z) - n.normalized() * 0.42, n.normalized(), 0.8)
		kv *= 0.2
	global_position = _on_ground(pushed, true)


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
	if _pose_gunner(L, R):
		ks = 12.0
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
		"down", "getup", "dead", "thrown":
			L.t = Vector3(0.45, 0.3, 0.05)
			R.t = Vector3(-0.45, 0.3, 0.05)
		"grabbed":
			L.t = Vector3(0.4, 0.5 + sin(now * 0.03) * 0.15, 0.15)
			R.t = Vector3(-0.4, 0.5 + sin(now * 0.03 + 2.0) * 0.15, 0.15)
			lean = -0.12
			ks = 20.0
		"cs":
			if cs_pose.is_valid():
				var o: Dictionary = cs_pose.call(self, (now - cs_t0) / 1000.0)
				lean = o.get("lean", lean)
				twist = o.get("twist", twist)
				uy = o.get("uy", uy)
				ks = o.get("ks", ks)
				snap_h = o.get("snap", snap_h)
				if o.has("L"): L.t = o.L
				if o.has("R"): R.t = o.R
				_cs_legs = o.get("legs", -99.0)
				_cs_knees = o.get("knees", 0.0)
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
		if _sk:
			continue                             # kit: _pose_kit places the IK targets
		_solve_ik(A)
		_set_seg(A.u, A.sh, A.elbow)
		_set_seg(A.f, A.elbow, A.fp)
		A.fist.position = A.fp
		A.fist.basis = (A.f as Node3D).basis.orthonormalized()
	var spd := Vector2(vel.x, vel.z).length()
	walk += dt * spd * 3.2
	var sw := sin(walk) * 0.55 * minf(1.0, spd / 2.0)
	if _sk:
		_pose_kit(_upper.rotation.x, _upper.rotation.y, _upper.position.y, sw, _cs_legs if state == "cs" else -99.0,
				_cs_knees if state == "cs" else 0.0)
	else:
		_leg_l.rotation.x = sw
		_leg_r.rotation.x = -sw
	var fall_t := 1.0 if state in ["down", "dead", "thrown"] else (1.0 - clampf(k / 450.0, 0.0, 1.0) if state == "getup" else 0.0)
	fall = Fight.damp(fall, fall_t, 20.0 if state == "thrown" else 9.0, dt)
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



# ───────────── guns (prototype gunnerThink / startAim / fireAt / disarm) ─────────────

func _gunner_handles() -> bool:
	return has_gun() and state in ["approach", "stalk", "aim", "gun_recover"]


## Returns [move vector, turn rate].
func _gunner_think(d: float, u: Vector3, _dt: float) -> Array:
	var g: Dictionary = WeaponDefs.GUNS[gun]
	var now := Fight.now
	var k := now - st
	var mv := Vector3.ZERO
	var turn := 6.0
	match state:
		"approach", "stalk":
			var sp: float = float(def.speed) * 0.8
			var s := -1.0 if d < g.band[0] else (1.0 if d > g.band[1] else 0.0)
			mv = u * s * sp
			if now > strafe_swap:
				strafe_dir = [-1, 1, 0].pick_random()
				strafe_swap = now + randf_range(900.0, 2000.0)
			mv += Vector3(-u.z, 0.0, u.x) * strafe_dir * 1.1
			if d < 1.9 and now > next_atk_t and not def.get("practice", false):
				plan_attack()                        # too close: punches like a goon
				return [Vector3.ZERO, 8.0]
			if now > next_shot_t and d < g.max_range and Fight.aimers() < Fight.max_guns and Fight.combat and not Fight.combat.dead:
				_start_aim()
		"aim":
			var p: float = k / aim.dur
			turn = 7.0 if p < aim.lock_at else 0.0
			if p >= aim.lock_at and not aim.locked:
				aim.locked = true
				aim.origin = muzzle_world()
				var tgt: Vector3 = Fight.player.global_position + Vector3.UP * float(WeaponDefs.SHOT_H[aim.h])
				aim.dir = (tgt - aim.origin).normalized()
				Fight.play("lock", [Fight.pan_for(self)])
			if k >= aim.dur:
				_fire_at()
		"gun_recover":
			if k > 520.0:
				set_state(idle_state())
				next_shot_t = now + randf_range(1500.0, 2700.0) / float(GameData.cfg_get("enemy_speed"))
	return [mv, turn]


## Picks the shot's height (you are more likely to be shot where you are not guarding: a low stance draws head shots
## you can duck by staying low) and starts the laser.
func _start_aim() -> void:
	var g: Dictionary = WeaponDefs.GUNS[gun]
	var sg := gun == "shotgun"
	var stc: int = Fight.combat.stance if Fight.combat else 1
	var w: Array = [0.15, 0.45, 0.4] if stc == 2 else ([0.4, 0.45, 0.15] if stc == 0 else [0.34, 0.33, 0.33])
	var r := randf()
	var h := 0
	while h < 2 and r > float(w[h]):
		r -= float(w[h])
		h += 1
	if sg:
		h = 1
	aim = { h = h, sg = sg, dur = randf_range(g.aim[0], g.aim[1]) / float(GameData.cfg_get("enemy_speed")), lock_at = g.lock_at,
			locked = false, origin = Vector3.ZERO, dir = Vector3.ZERO }
	set_state("aim")
	guarding = false
	Fight.play("tell", [h, Fight.pan_for(self)])
	Fight.play("laser", [aim.dur / 1000.0, Fight.pan_for(self)])


## Prototype fireAt(e): the shot either misses (out of range, you stepped out of the laser, slipped, ducked a head
## shot, hopped a leg shot) or hits. A dodge within 330 ms of the shot is a slow-mo "perfect" dodge.
func _fire_at() -> void:
	var g: Dictionary = WeaponDefs.GUNS[gun]
	var pc = Fight.combat
	var o: Vector3 = aim.origin if aim.locked else muzzle_world()
	var P: Vector3 = Fight.player.global_position + Vector3.UP * float(WeaponDefs.SHOT_H[aim.h])
	var dir: Vector3 = aim.dir if aim.locked else (P - o).normalized()
	var t: float = maxf(0.0, (P - o).dot(dir))
	var off: float = P.distance_to(o + dir * t)
	@warning_ignore("shadowed_variable")
	var dist: float = o.distance_to(P)
	var tol: float = g.tol * (0.7 if Fight.now < pc.rush_until else 1.0)
	var how := ""
	if pc.dead: how = "dead"
	elif dist > g.max_range + 2.0: how = "range"
	elif off > tol: how = "stepped out"
	elif Fight.now < pc.iframes_until: how = "slip"
	elif not aim.sg and aim.h == 0 and pc.stance == 2: how = "duck"
	elif not aim.sg and aim.h == 2 and pc.stance == 0: how = "hop"
	var perfect: bool = how != "" and how != "dead" and how != "range" and Fight.now - pc.last_evade_t < 330.0
	var sg: bool = aim.sg
	var h: int = aim.h
	set_state("gun_recover")
	aim = {}
	gun_ammo -= 1
	Fight.play("gun", [sg, Fight.pan_for(self)])
	Fight.glitch(0.15)
	Fight.sparks(o, Color("#ffe08a"), 6, 3.0, 2.0)
	var end := o + dir * 22.0 if how != "" else P
	Fight.tracer.emit(o, end)
	if sg:
		for i in 5:
			Fight.tracer.emit(o, end + Vector3(randf_range(-1.2, 1.2), randf_range(-0.6, 0.6), randf_range(-1.2, 1.2)))
	if how == "dead" or how == "range":
		return
	if how != "":
		Fight.stats["dodges"] = int(Fight.stats.get("dodges", 0)) + 1
		Fight.play("whiz", [Fight.pan_for(self)])
		if perfect:
			Fight.slowmo(0.35, 450.0)
			Fight.callout("PERFECT DODGE", "parry")
		Fight.readout("DODGED · %s%s" % [how, " · perfect timing" if perfect else ""], "good")
		return
	var why: String = "shotgun · SLIP (Shift) or get out of the spread" if sg else ["head shot · flick LOW to duck it",
			"body shot · SLIP (Shift) or step out of the laser", "leg shot · flick HIGH to hop it"][h]
	var dmg: float = 0.0 if def.get("practice", false) else float(g.dmg) * (clampf(1.4 - dist / 8.0, 0.3, 1.2) if sg else 1.0)
	pc.take_bullet(dmg, why, sg)
	if gun_ammo <= 0:                                # out of rounds: drops the gun and fights with fists
		gun = ""
		if body:
			body.set_weapon("")


## World position of the held gun's muzzle (falls back to the right hand).
func muzzle_world() -> Vector3:
	if body and body.weapon:
		var m := body.weapon.find_child("*muzzle*", true, false) as Node3D
		if m:
			return m.global_position
		return body.weapon.global_position
	return marker_world(Vector3(-0.2, 0.62, 0.5))


## Lose the weapon in hand (parry, grab). to_player: a parry hands a dropped gun straight to empty hands.
func disarm(to_player: bool) -> void:
	var id := gun if has_gun() else melee
	if id == "":
		return
	var ammo := gun_ammo
	gun = ""
	melee = ""
	aim = {}
	if body:
		body.set_weapon("")
	var pc = Fight.combat
	if to_player and pc and pc.weapon.is_empty():
		pc.equip_weapon(id, ammo if WeaponDefs.is_gun(id) else -1, -1)
	else:
		Fight.weapon_dropped.emit(id, global_position + Vector3.UP * 1.0, ammo)
	Fight.callout("DISARMED", "parry")


## A bullet from the player (prototype gunHitEnemy): h = stance height (head ×3, body ×1, legs ×0.7, bosses ×0.45).
func take_gunshot(dmg: float, h: int, shotgun: bool, d: float) -> void:
	if state == "broken":
		do_finisher()
		return
	var kd := global_position - Fight.player.global_position
	kd.y = 0.0
	kd = kd.normalized()
	var m: float = [3.0, 1.0, 0.7][h] * (0.45 if is_boss else 1.0)
	hp -= dmg * m
	add_posture(dmg * (0.5 if is_boss else 0.8))
	flash_t = Fight.now
	hit_t = Fight.now
	Fight.burst(Vector3(global_position.x, WeaponDefs.SHOT_H[h] * scale_f, global_position.z), kd, 20 if h == 0 else 12, 5.5 if shotgun else 3.5)
	Fight.impact(Vector3(global_position.x, float(WeaponDefs.SHOT_H[h]) * scale_f, global_position.z), kd, "heavy" if shotgun else "light")
	Fight.combo_add("SHOT")
	kv += kd * (6.0 if shotgun else 2.0)
	Fight.play("hit", [true, Fight.pan_for(self)])
	Fight.play("gore", [Fight.pan_for(self)])
	_fly_off_check("hp")
	if not is_boss and not (def.get("armor", false) and not shotgun) and Fight.hittable(self):
		Fight.drop_pending(self)
		combo = []
		atk = {}
		aim = {}
		release()
		set_state("down" if (h == 2 or shotgun) else "stagger")
		stagger_dur = 380.0
	if h == 0 and not is_boss:
		Fight.callout("HEADSHOT")
	if hp <= 0.0:
		if is_boss:
			hp = 0.0
			break_enemy()
		else:
			decap_next = (h == 0 and randf() < 0.5) or (shotgun and d < 3.4 and randf() < 0.65)
			kill(kd, 11.0 if shotgun else 6.0)
			if shotgun and d < 3.0:
				Fight.screen_splat.emit(0.6)
		return
	_update_damage_look()
	if posture >= posture_max:
		break_enemy()


# ───────────── grab / throw (prototype tryGrab / updateGrabbed / throwGrabbed / updateThrown / wallSplatHit) ─────────────

func can_be_grabbed() -> bool:
	return not is_boss and (def.get("grabbable", true) or state == "broken") and Fight.hittable(self)


func grab_by_player() -> void:
	Fight.drop_pending(self)
	combo = []
	atk = {}
	aim = {}
	release()
	guarding = false
	if has_gun() or melee != "":
		disarm(false)
	set_state("grabbed")
	grab_t = Fight.now


## Held in front of the player, low enough to see over (prototype: 1.05 m ahead, 0.32 m down). Breaks free after 3.5 s.
func _update_grabbed() -> void:
	var p := Fight.player
	var f := Vector3(-sin(p.yaw), 0.0, -cos(p.yaw))
	ground = p.global_position.y
	global_position = Vector3(p.global_position.x + f.x * 1.05, ground, p.global_position.z + f.z * 1.05)
	yaw = atan2(f.x, f.z)
	y = -0.32
	inside = true
	if Fight.now - grab_t > 3500.0:
		y = 0.0
		set_state("stagger")
		stagger_dur = 250.0
		kv = f * 3.0
		if Fight.combat:
			Fight.combat.grabbed = null
			Fight.combat.flinch_until = Fight.now + 250.0
		Fight.callout("BROKE FREE", "bad")


## The player's human shield takes a hit meant for the player (prototype onShield).
func shield_hit(dmg: float, from: Node3D) -> void:
	hp -= dmg * 2.0
	flash_t = Fight.now
	Fight.play("hit", [true, 0.0])
	Fight.hitstop(55.0)
	Fight.shake(0.25)
	Fight.callout("HUMAN SHIELD")
	Fight.burst(global_position + Vector3.UP * 1.2, (global_position - from.global_position).normalized(), 8, 3.0)
	if hp <= 0.0:
		if Fight.combat:
			Fight.combat.grabbed = null
		y = 0.0
		var f := Vector3(-sin(Fight.player.yaw), 0.0, -cos(Fight.player.yaw))
		kill(f, 3.0)


func throw_by_player(dir: Vector3) -> void:
	set_state("thrown")
	vel = Vector3.ZERO
	kv = dir * 15.0
	vy = 3.4
	y = 0.3
	spin = randf_range(4.0, 8.0) * [-1.0, 1.0].pick_random()
	thrown_hits = []
	_splatted = false


func _update_thrown(dt: float) -> void:
	var pos := global_position + kv * dt
	y += vy * dt
	vy -= 18.0 * dt
	yaw += spin * dt
	var speed := Vector2(kv.x, kv.z).length()
	# bowling: a thrown goon knocks down the goons it hits (prototype "STRIKE!")
	for o in Fight.enemies:
		if o == self or not is_instance_valid(o) or o in thrown_hits or not Fight.hittable(o) or o.state == "down":
			continue
		var dd := Vector2(o.global_position.x - pos.x, o.global_position.z - pos.z).length()
		if dd < 0.95 * o.scale_f:
			thrown_hits.append(o)
			o.hp -= 14.0
			o.add_posture(28.0)
			o.flash_t = Fight.now
			o.kv += Vector3(kv.x, 0.0, kv.z) * 0.4
			if not o.is_boss and not o.def.get("armor", false):
				o.combo = []
				o.atk = {}
				o.aim = {}
				o.release()
				Fight.drop_pending(o)
				o.set_state("down")
			Fight.play("hit", [true, Fight.pan_for(o)])
			Fight.hitstop(50.0)
			Fight.shake(0.25)
			Fight.callout("STRIKE!")
			Fight.sparks(o.global_position + Vector3.UP * 1.1, Color("#f2ead8"), 8, 4.0)
			Fight.impact(o.global_position + Vector3.UP * 1.2, Vector3(kv.x, 0.0, kv.z).normalized(), "heavy")
			Fight.combo_add("STRIKE")
			if o.hp <= 0.0 and not o.is_boss:
				o.kill(Vector3(kv.x, 0.0, kv.z).normalized(), 6.0)
			elif o.posture >= o.posture_max:
				o.break_enemy()
			kv *= 0.6
	# environment kills (the fan): checked before walls, the fan sits in one
	for hz in Fight.hazards:
		if hz.get("off", false):
			continue
		if (hz.aabb as AABB).grow(0.5).has_point(Vector3(pos.x, ground + 1.2, pos.z)):   # 0.5: before the 0.45 wall push
			_hazard_kill(hz, pos)
			return
	# crates / glass / boards break when a body goes through them
	for b in Fight.breakables:
		if is_instance_valid(b) and not b.broken and Vector2(b.global_position.x - pos.x, b.global_position.z - pos.z).length() < b.radius + 0.35:
			b.smash(Vector3(kv.x, 0.0, kv.z).normalized())
			kv *= 0.7
	var pushed := Fight.collide(pos, 0.45, ground)
	if pushed.distance_to(pos) > 0.0001 and speed > 5.0 and not _splatted:
		var n := pushed - pos
		n.y = 0.0
		global_position = _on_ground(pushed, true)
		_wall_splat(n.normalized() if n.length() > 0.0001 else -Vector3(kv.x, 0.0, kv.z).normalized())
		return
	global_position = _on_ground(pushed, true)
	if y <= 0.0:
		y = 0.0
		vy = 0.0
		kv *= exp(-dt * 6.0)
		if speed < 1.2:
			if hp <= 0.0:
				kill(Vector3.ZERO, 0.0)
			else:
				set_state("down")
	inside = true


## Prototype wallSplatHit(e, n): 45 damage, splat on the wall, the body drops.
func _wall_splat(n: Vector3) -> void:
	_splatted = true
	hp -= 45.0
	Fight.hitstop(110.0)
	Fight.shake(0.6)
	Fight.fov_kick += 2.0
	Fight.play("splat", [Fight.pan_for(self)])
	Fight.play("crash", [0.33])
	if Fight.gore:
		Fight.gore.wall_splat(global_position - n * 0.45 + Vector3.UP * randf_range(1.1, 1.6), n, 1.0)
		Fight.gore.floor_splat(global_position.x, global_position.z, 0.7)
	Fight.burst(global_position + Vector3.UP * 1.2, n, 14, 5.0)
	Fight.impact(global_position - n * 0.35 + Vector3.UP * 1.3, n, "heavy")
	Fight.combo_add("WALL SPLAT")
	Fight.callout("WALL SPLAT")
	Fight.stats["splats"] = int(Fight.stats.get("splats", 0)) + 1
	kv = n * 1.5
	vy = 0.0
	y = maxf(y, 0.0)
	if hp <= 0.0:
		kill(n, 1.5)
	else:
		set_state("down")


## Thrown into a hazard. Instant kill. By kind (Fight.hazards[].kind, level_alley / level_hazards):
##   fan*          the head goes (L01, L03 booth fans)
##   water         splash, the body sinks (L02 harbour)
##   ledge*        over the parapet, a long fall to the street (L06)
##   elec*         a shower of sparks, the body drops smoking (L06 fences)
##   train / car   hit at speed: the body flies (L05 el train, L03 alley car)
func _hazard_kill(hz: Dictionary, at: Vector3) -> void:
	var kind := String(hz.get("kind", "fan"))
	if not kind.begins_with("fan"):
		_hazard_kill_other(hz, kind, at)
		return
	global_position = Vector3(at.x, ground, at.z)
	Fight.hitstop(140.0)
	Fight.shake(0.9)
	Fight.flash = 0.35
	Fight.play("metal")
	Fight.play("splat", [Fight.pan_for(self)])
	Fight.play("gore", [Fight.pan_for(self)])
	var c: Vector3 = (hz.aabb as AABB).get_center()
	var out := Vector3(global_position.x - c.x, 0.0, global_position.z - c.z).normalized()
	if out.length() < 0.5:
		out = -Vector3(kv.x, 0.0, kv.z).normalized()
	Fight.burst(Vector3(c.x, ground + 1.3, c.z), out, 40, 6.0)
	if Fight.gore:
		Fight.gore.wall_splat(Vector3(c.x, ground + 1.4, c.z), out, 1.4)
		Fight.gore.floor_splat(global_position.x, global_position.z, 1.2)
	Fight.callout(String(hz.get("callout", "FAN'D")), "big")
	Fight.stats["env_kills"] = int(Fight.stats.get("env_kills", 0)) + 1
	decap_next = true
	hp = 0.0
	kill(out, 3.0)


func _hazard_kill_other(hz: Dictionary, kind: String, at: Vector3) -> void:
	var c: Vector3 = (hz.aabb as AABB).get_center()
	var dir := Vector3(kv.x, 0.0, kv.z).normalized()
	if dir.length() < 0.5:
		dir = Vector3(at.x - c.x, 0.0, at.z - c.z).normalized()
	global_position = Vector3(at.x, ground, at.z)
	Fight.hitstop(120.0)
	Fight.shake(0.7)
	Fight.stats["env_kills"] = int(Fight.stats.get("env_kills", 0)) + 1
	Fight.callout(String(hz.get("callout", "OUT")), "big")
	hp = 0.0
	if kind == "water":
		Fight.play("splash", [Fight.pan_for(self)])
		Fight.burst(Vector3(at.x, ground + 0.2, at.z), Vector3.UP, 30, 4.0)
		kill(dir, 2.0)
		_sink = true
		vy = 2.5
	elif kind.begins_with("ledge"):
		Fight.play("crash", [0.3])
		var out: Vector3 = hz.get("out", dir)
		_over_ledge = true
		kill(out, 5.0)
		vy = 5.5
		Fight.readout("OVER THE EDGE", "good")
	elif kind.begins_with("elec"):
		Fight.flash = 0.5
		Fight.play("metal")
		Fight.sparks(Vector3(at.x, ground + 1.2, at.z), Color("#7fe8ff"), 30, 6.0)
		Fight.glitch(0.5)
		kill(-dir, 2.0)
	else:                                            # train / car: thrown into traffic
		var hv: Vector3 = hz.get("vel", dir * 20.0)
		Fight.play("splat", [Fight.pan_for(self)])
		Fight.play("crash", [0.4])
		Fight.burst(Vector3(at.x, ground + 1.2, at.z), hv.normalized(), 40, 7.0)
		if Fight.gore:
			Fight.gore.floor_splat(at.x, at.z, 1.3)
		kill(hv.normalized() + dir * 0.3, minf(16.0, hv.length() * 0.6))
	if hz.has("on_kill") and (hz.on_kill as Callable).is_valid():
		(hz.on_kill as Callable).call(self)


## Keep us on the floor under pos (Fight.ground_at). airborne: a fall keeps the body where it is in the air (y goes
## up by the drop and gravity brings it down), so a body thrown off a roof falls the whole way.
func _on_ground(pos: Vector3, airborne: bool) -> Vector3:
	var ref := ground
	if airborne and y > 0.0:
		ref = ground + minf(y, 0.6)
	var g := Fight.ground_at(pos.x, pos.z, ref)
	if absf(g - ground) > 0.0005:
		if airborne:
			y += ground - g
		ground = g
	return Vector3(pos.x, ground, pos.z)



## Gunner arms: the gun hand points at you (prototype poseGunner). Returns true when it drives the arms.
func _pose_gunner(L: Dictionary, R: Dictionary) -> bool:
	if not has_gun() or not (state in ["approach", "stalk", "aim", "gun_recover", "stagger"]):
		return false
	var A: Dictionary = _arms.R
	if state in ["aim", "gun_recover"]:
		var h: int = aim.get("h", 1)
		var tyl: float = [0.70, 0.33, -0.32][h]
		var gt := Vector3(0.0, tyl, maxf(2.0, dist / scale_f))
		var gd := (gt - (A.sh as Vector3)).normalized()
		R.t = (A.sh as Vector3) + gd * 0.78
		if state == "gun_recover" and Fight.now - st < 160.0:
			var q := 1.0 - (Fight.now - st) / 160.0
			R.t += Vector3(0.0, 0.12 * q, -0.05 * q)
		if gun == "shotgun":
			L.t = (R.t as Vector3) + gd * 0.2 + Vector3(0.12, -0.04, 0.0)
		else:
			L.t = Vector3(0.2, 0.42, 0.25)
	else:
		R.t = Vector3(-0.22, 0.2, 0.28)
		L.t = Vector3(0.18, 0.5, 0.25)
	return true


## Floating damage numbers (Dec 7): watches our health, so every source (punches, weapons, bullets, throws, bleed)
## shows. Instant hits pop at once; bleed ticks add up and pop every 0.5 s.
func _damage_numbers(now: float) -> void:
	if _num_hp < 0.0:
		_num_hp = hp
		return
	var d := _num_hp - hp
	_num_hp = hp
	if d > 0.0:
		_num_acc += d
	if _num_acc <= 0.0:
		return
	var instant := d >= 1.0
	if instant or now - _num_t > 500.0 or state == "dead":
		var at := last_hit_at if last_hit_at != Vector3.ZERO and now - hit_t < 200.0 else global_position + Vector3.UP * 1.5 * scale_f
		var style := "kill" if hp <= 0.0 else ("big" if _num_acc >= 20.0 else "")
		if _num_acc >= 0.5:
			Fight.damage_shown.emit(at, _num_acc, style)
		_num_acc = 0.0
		_num_t = now
