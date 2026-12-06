class_name FPArms
extends Node
## First-person arm animation. Straight port of game.js updateArms(), basePos() and trajectory() for fists:
## stance / guard poses, breathing and walk sway, punch paths (straight, hook, finisher), the parry deflect flick,
## block jolt, flinch, guard-broken droop, and the whole-arm sway with mouse motion.
## It moves the fist targets (camera space, exactly the prototype's arm-camera numbers); ArmIK bends the arms to
## them, FPArmRig gives the arms the prototype's proportions, HandAim turns the fists.
##
## One addition to the prototype: the kit's hands are bigger than the prototype's box fists, and in guard they sit at
## an angle (forearms come in from the shoulders), so at the prototype's guard spacing (fist centres 13-16 cm apart)
## the meshes overlap by up to 4 cm. The fists are kept at least MIN_FIST_GAP apart (centre to centre), which leaves
## 7-17 mm between the meshes in every guard height (measured, tests/combat_check). The punching hand keeps its path.

@export var combat: PlayerCombat
@export var player: FPPlayer
@export var hand_l: Node3D
@export var hand_r: Node3D
@export var hand_aim: HandAim
## ArmTargets: the whole arm group (prototype arms.group): it sways with mouse motion and dips on a slip.
@export var arm_group: Node3D

## Prototype STANCE_POS / GUARD_POS (right hand; the left mirrors x). Index = stance: high, mid, low.
const STANCE_POS := [Vector3(0.135, -0.055, -0.42), Vector3(0.16, -0.15, -0.46), Vector3(0.18, -0.25, -0.48)]
const GUARD_POS := [Vector3(0.064, -0.045, -0.34), Vector3(0.07, -0.13, -0.36), Vector3(0.078, -0.235, -0.38)]
## Fist centre to fist centre, minimum (m). 0.2 = 7-17 mm clear between the kit's hand meshes in guard.
const MIN_FIST_GAP := 0.2
## Fist centre past the wrist (FPArmRig.FIST_OFFSET): ArmIK targets the wrist, the prototype's numbers are fist centres.
const FIST_OFFSET := 0.054

var _cur := { -1: Vector3.ZERO, 1: Vector3.ZERO }    ## fist centres, camera space (prototype A.cur)
var _roll := { -1: 0.35, 1: -0.35 }
var _syringe: Node3D                                 ## stim held in the left hand while injecting (prototype arms.syringe)


func _ready() -> void:
	for side: int in [-1, 1]:
		_cur[side] = base_pos(side, PlayerCombat.Stance.MID, false)


## Prototype basePos(s, h, guard).
static func base_pos(side: int, stance: int, guard: bool) -> Vector3:
	var b: Vector3 = (GUARD_POS if guard else STANCE_POS)[stance]
	return Vector3(b.x * side, b.y, b.z)


func _process(delta: float) -> void:
	if combat == null:
		return
	var dt := delta
	var rdt := Fight.rdt
	var now := Fight.now
	var g := combat.is_guarding()
	var a := combat.action
	var bob := player.bob if player else 0.0
	var move_amt := player.move_amt if player else 0.0
	var snapped := { -1: false, 1: false }
	for side: int in [1, -1]:
		var hk := &"L" if side < 0 else &"R"
		var target := base_pos(side, combat.stance, g)
		var roll := side * (-1.25 if g else -0.35)
		var snap := false
		target.y += sin(now * 0.0021 + (0.0 if side > 0 else 1.3)) * 0.006 + sin(bob * 2.0) * 0.01 * move_amt
		target.x += cos(now * 0.0017) * 0.004 * side + cos(bob) * 0.008 * move_amt
		if not a.is_empty() and a.hand == hk:
			var tr := _trajectory(a, side)
			target = tr[0]
			roll = tr[1]
			snap = true
		elif not a.is_empty():
			target = base_pos(side, combat.stance, true)
			roll = side * -1.1
		if not combat.stim.is_empty():                # prototype stim pose: left hand brings the needle to the right forearm
			target = Vector3(0.05, -0.2, -0.34) if side < 0 else Vector3(0.13, -0.27, -0.45)
			roll = -0.9 if side < 0 else -1.4
		if not combat.deflect.is_empty() and combat.deflect.hand == hk:
			var k: float = (now - combat.deflect.t0) / 230.0
			if k < 1.0:
				var e := _ease_out_cubic(k / 0.3) if k < 0.3 else 1.0 - _ease_in_out_sine((k - 0.3) / 0.7)
				target += Vector3(side * 0.2 * e, 0.05 * e, -0.12 * e)
				roll += side * -0.8 * e
		if combat.block_jolt > 0.01:
			target.z += combat.block_jolt * 0.07
			target.y -= combat.block_jolt * 0.02
		if now < combat.flinch_until:
			var k: float = (combat.flinch_until - now) / 300.0
			target += Vector3(side * 0.06 * k, -0.08 * k, 0.05 * k)
		if now < combat.broken_until:
			target += Vector3(side * 0.08, -0.12, 0.0)
			roll = side * 0.3
		if combat.dead:
			target.y -= 0.35
		_cur[side] = target if snap else (_cur[side] as Vector3).lerp(target, 1.0 - exp(-dt * 30.0))
		_roll[side] = roll if snap else Fight.damp(_roll[side], roll, 25.0, dt)
		snapped[side] = snap
	_keep_fists_apart(snapped)
	_show_syringe(not combat.stim.is_empty())
	for side: int in [-1, 1]:
		var marker := hand_l if side < 0 else hand_r
		if marker:
			marker.position = _to_wrist(side, _cur[side])
		if hand_aim:
			hand_aim.set_roll(side, _roll[side])
	# whole-arm sway with the mouse, dip on a slip, push on FOV kick (prototype updateArms / updateCamera)
	if arm_group and player:
		arm_group.rotation.y = Fight.damp(arm_group.rotation.y, clampf(-player.look_vx * 0.0012, -0.07, 0.07), 14.0, rdt)
		arm_group.rotation.x = Fight.damp(arm_group.rotation.x, clampf(-player.look_vy * 0.0012, -0.05, 0.05), 14.0, rdt)
		arm_group.position.y = Fight.damp(arm_group.position.y, -0.04 if not combat.dodge.is_empty() else 0.0, 12.0, rdt)
		arm_group.position.z = Fight.fov_kick * -0.004


func _show_syringe(on: bool) -> void:
	if on and _syringe == null and hand_l:
		var ps := load("res://art/itm/NN_itm_stim_%s.glb" % ("shot" if combat.stim.id == "patch" else combat.stim.id)) as PackedScene
		if ps:
			_syringe = ps.instantiate() as Node3D
			_syringe.scale = Vector3.ONE * 0.8
			_syringe.position = Vector3(0.02, 0.02, -0.09)
			_syringe.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
			hand_l.add_child(_syringe)
	elif not on and _syringe:
		_syringe.queue_free()
		_syringe = null


## Prototype trajectory(a, s, out) → [fist target, roll].
func _trajectory(a: Dictionary, s: int) -> Array:
	var pk: Array = combat.act_phase(a)
	var ph: int = pk[0]
	var k: float = pk[1]
	var y: float = STANCE_POS[a.height].y
	var base := base_pos(s, combat.stance, false)
	var kc := minf(k, 1.0)
	if a.kind == &"straight":
		var ch := Vector3(s * 0.14, y - 0.01, -0.36)
		var ext := Vector3(s * 0.025, y + 0.045, -0.9)
		match ph:
			PlayerCombat.Phase.WINDUP: return [base.lerp(ch, _ease_out_cubic(k)), s * -0.5]
			PlayerCombat.Phase.ACTIVE: return [ch.lerp(ext, _ease_out_expo(k)), lerpf(s * -0.5, s * -1.55, k)]
			_: return [ext.lerp(base, _ease_in_out_sine(kc)), lerpf(s * -1.55, s * -0.35, kc)]
	elif a.kind == &"hook":
		var w := Vector3(s * 0.42, y + 0.03, -0.34)
		var c := Vector3(s * 0.46, y + 0.02, -0.98)
		var e := Vector3(-s * 0.14, y, -0.6)
		match ph:
			PlayerCombat.Phase.WINDUP: return [base.lerp(w, _ease_out_cubic(k)), s * -1.2]
			PlayerCombat.Phase.ACTIVE: return [_bezier(w, c, e, _ease_out_cubic(k)), s * -1.55]
			_: return [e.lerp(base, _ease_in_out_sine(kc)), lerpf(s * -1.55, s * -0.35, kc)]
	else:   # finisher
		var w := Vector3(s * 0.3, 0.03, -0.2)
		var e := Vector3(s * 0.02, y + 0.02, -0.92)
		match ph:
			PlayerCombat.Phase.WINDUP: return [base.lerp(w, _ease_out_cubic(k)), s * -0.4]
			PlayerCombat.Phase.ACTIVE: return [w.lerp(e, _ease_out_expo(k)), s * -1.5]
			_: return [e.lerp(base, _ease_in_out_sine(kc)), s * -0.35]


## Fists closer than MIN_FIST_GAP are pushed apart sideways. A punching hand (snapped) keeps its path.
func _keep_fists_apart(snapped: Dictionary) -> void:
	var l: Vector3 = _cur[-1]
	var r: Vector3 = _cur[1]
	var dist := l.distance_to(r)
	if dist >= MIN_FIST_GAP:
		return
	var push := Vector3.RIGHT * (MIN_FIST_GAP - dist)
	if snapped[1] and not snapped[-1]:
		_cur[-1] = l - push
	elif snapped[-1] and not snapped[1]:
		_cur[1] = r + push
	else:
		_cur[-1] = l - push * 0.5
		_cur[1] = r + push * 0.5


## Fist centre → wrist target, along the fist's aim (from HandAim, last frame).
func _to_wrist(side: int, fist: Vector3) -> Vector3:
	var aim := hand_aim.aim_cam(side) if hand_aim else HandAim.FIST_FWD
	return fist - aim * FIST_OFFSET


static func _ease_out_cubic(t: float) -> float:
	return 1.0 - pow(1.0 - clampf(t, 0.0, 1.0), 3.0)


static func _ease_out_expo(t: float) -> float:
	return 1.0 if t >= 1.0 else 1.0 - pow(2.0, -10.0 * t)


static func _ease_in_out_sine(t: float) -> float:
	return -(cos(PI * t) - 1.0) / 2.0


static func _bezier(p0: Vector3, p1: Vector3, p2: Vector3, t: float) -> Vector3:
	var u := 1.0 - t
	return p0 * (u * u) + p1 * (2.0 * u * t) + p2 * (t * t)
