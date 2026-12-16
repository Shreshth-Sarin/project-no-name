class_name FPArms
extends Node
## First-person arm animation for the v2 player kit (Dec 10). The arm motion is AUTHORED: the kit's .glb holds the
## prototype's arm motion (game.js updateArms / trajectory / weaponPose) baked to bone rotations as fp_* clips:
## fists, every weapon, guard, parry, block, flinch, grab / throw, stim, finishers; one clip per stance height.
## This node picks the clip and the time in it from PlayerCombat every frame and writes the arm, finger, forearm-twist
## and weapon-pivot bones. It replaces the old code path (fist targets -> ArmIK -> HandAim); nothing is solved here.
##
##   - Attacks follow the action's own clock: the clip is read by phase (wind-up / active / recovery), so a fast
##     chained punch or a slowed weapon swing still lands on the clip's hit frame.
##   - Poses that are held (idle, guard, weapon idle...) are eased to (rate 30 /s, the prototype's arm lerp); the
##     attacking arm snaps to its clip. A stance flick is the same ease between the _hi / _mid / _lo clips.
##   - A parry flicks one arm with the fp_parry clip on top of whatever the other arm does.
##   - Small whole-arm moves stay procedural, on ArmTargets: breathing and walk bob, mouse sway, slip dip, block jolt.
##   - FPArmRig (added here, under the skeleton) pins the shoulders, lengthens the arms to the prototype's 0.42 +
##     0.42 m and turns them with the camera.
##   - The weapon hangs from the kit's grip socket (melee: grip.R, on the weapon.R pivot bone the clips key so the
##     blade points where the prototype's did; guns: grip_gun.R). The stim sits in the left grip while injecting.
## The clips never key the body, so the same arms show in third-person cutaways (the rig is off there).

@export var combat: PlayerCombat
@export var player: FPPlayer
## ArmTargets: child of the camera; holds the ShoulderL / ShoulderR markers and carries the whole-arm sway.
@export var arm_group: Node3D

const HN := ["hi", "mid", "lo"]
const EASE_RATE := 30.0
## Fist clips without phase data in the manifest: [wind-up, active, recovery] seconds (prototype ATK).
const ATK := { &"straight": [0.075, 0.070, 0.200], &"hook": [0.150, 0.095, 0.280], &"finisher": [0.210, 0.120, 0.380] }
## Weapon move -> clip name part, by the move's anim.
const MOVE_CLIP := {
	"knife": { "stab": "stab", "slash": "slash", "shank": "shank" },
	"bat": { "sweep": "sweep", "stab": "poke", "overhead": "slam" },
	"katana": { "slash": "slash", "stab": "thrust", "iai": "iai" },
}

var body: PlayerBody
var skeleton: Skeleton3D
var rig: FPArmRig
var _anims: AnimationPlayer
var _clips := {}                 ## name -> { anim, t0, len, tracks: [[bone, track, side]] }
var _info := {}                  ## manifest anim_clips
var _cur := {}                   ## bone index -> Quaternion (what is on the skeleton now)
var _held: Node3D
var _held_id := ""
var _held_fp := true
var _syringe: Node3D
var _had_grab := false
var _throw_grab := false
var _dead_t := -1.0
var _missing := {}


func _ready() -> void:
	if player == null:
		player = get_parent() as FPPlayer
	body = player.get_node_or_null("Body") as PlayerBody if player else null
	if body == null:
		push_error("FPArms: the player has no Body (PlayerBody)")
		return
	skeleton = body.find_child("Skeleton3D", true, false) as Skeleton3D
	_anims = body.find_child("AnimationPlayer", true, false) as AnimationPlayer
	if skeleton and arm_group:
		rig = FPArmRig.new()
		rig.name = "FPArmRig"
		rig.shoulder_l = arm_group.get_node_or_null("ShoulderL")
		rig.shoulder_r = arm_group.get_node_or_null("ShoulderR")
		rig.arm_space = arm_group
		rig.body_space = player
		skeleton.add_child(rig)
		rig.active = body.first_person


# ───────────── clips ─────────────

func _clip(clip_name: String) -> Dictionary:
	if _clips.has(clip_name):
		return _clips[clip_name]
	var out := {}
	var anim: Animation = _anims.get_animation(clip_name) if _anims and _anims.has_animation(clip_name) else null
	if anim == null:
		if not _missing.has(clip_name):
			_missing[clip_name] = true
			push_warning("FPArms: no clip '%s' in the player kit" % clip_name)
		_clips[clip_name] = out
		return out
	var tracks := []
	var t0 := 0.0
	for t in anim.get_track_count():
		if anim.track_get_type(t) != Animation.TYPE_ROTATION_3D or anim.track_get_key_count(t) == 0:
			continue
		var path := anim.track_get_path(t)
		if path.get_subname_count() == 0:
			continue
		var bone_name := String(path.get_subname(0))
		var b := skeleton.find_bone(bone_name)
		if b < 0:
			continue
		if tracks.is_empty():
			t0 = anim.track_get_key_time(t, 0)       # the export keeps Blender's first frame (1 / 60 s) as the start
		tracks.append([b, t, -1 if bone_name.ends_with(".L") else (1 if bone_name.ends_with(".R") else 0)])
	out = { anim = anim, t0 = t0, len = maxf(0.0, anim.length - t0), tracks = tracks }
	_clips[clip_name] = out
	return out


## Bone rotations of a clip at t seconds into it. side: 0 = both arms, -1 / 1 = that arm only.
func _sample(clip_name: String, t: float, into: Dictionary, side := 0) -> void:
	var c := _clip(clip_name)
	if c.is_empty():
		return
	var anim: Animation = c.anim
	var at: float = c.t0 + clampf(t, 0.0, c.len)
	@warning_ignore("shadowed_variable_base_class")
	for tr in c.tracks:
		if side == 0 or tr[2] == side:
			into[tr[0]] = anim.rotation_track_interpolate(tr[1], at)


## Seconds into an attack clip for the action's phase: the clip's own wind-up / active / recovery spans are read at
## the action's progress through each phase, whatever the action's real durations are.
func _action_time(a: Dictionary, clip_name: String) -> float:
	if _info.is_empty():
		_info = body.manifest.get("anim_clips", {})
	var info: Dictionary = _info.get(clip_name, {})
	var spans: Array = [info.windup, info.active, info.recover] if info.has("windup") else ATK.get(a.kind, ATK[&"straight"])
	var pk: Array = combat.act_phase(a)
	var k := clampf(float(pk[1]), 0.0, 1.0)
	match int(pk[0]):
		PlayerCombat.Phase.WINDUP: return float(spans[0]) * k
		PlayerCombat.Phase.ACTIVE: return float(spans[0]) + float(spans[1]) * k
		PlayerCombat.Phase.RECOVERY: return float(spans[0]) + float(spans[1]) + float(spans[2]) * k
	return float(spans[0]) + float(spans[1]) + float(spans[2])


## The clip for an attack, and which arms it drives hard: [name, snap_left, snap_right].
func _action_clip(a: Dictionary) -> Array:
	var h: String = HN[clampi(int(a.get("height", combat.stance)), 0, 2)]
	var wid: String = a.get("weapon", "")
	if wid != "" and MOVE_CLIP.has(wid) and a.get("anim", "") != "":
		var two: bool = WeaponDefs.MV[wid].get("two", false)
		if a.kind == &"finisher" or not a.has("move"):
			return ["fp_%s_finisher" % wid, two, true]
		var part: String = MOVE_CLIP[wid].get(a.anim, "")
		if part in ["slash", "sweep"]:
			part += "_L" if int(a.get("q", 1)) < 0 else "_R"
		if part == "slam":
			h = "hi"
		return ["fp_%s_%s_%s" % [wid, part, h], two, true]
	var hand := "L" if a.get("hand", &"R") == &"L" else "R"
	if a.kind == &"finisher":
		return ["fp_finisher_%s" % hand, hand == "L", hand == "R"]
	return ["fp_%s_%s_%s" % [a.kind, hand, h], hand == "L", hand == "R"]


## What the arms should be doing right now: [clip, seconds into it, snap_left, snap_right].
func _pick(now: float) -> Array:
	var h: String = HN[combat.stance]
	var a := combat.action
	if combat.dead:
		if _dead_t < 0.0:
			_dead_t = now
		return ["fp_dead", (now - _dead_t) / 1000.0, true, true]
	_dead_t = -1.0
	if now - combat.throw_t < 320.0:
		return ["fp_throw" if _throw_grab else "fp_weapon_throw", (now - combat.throw_t) / 1000.0, true, true]
	if combat.grabbed != null:
		return ["fp_grab_hold", 0.0, false, false]
	if not combat.stim.is_empty():
		return ["fp_stim", (now - float(combat.stim.t0)) / 1000.0, false, false]
	if not a.is_empty():
		var ac := _action_clip(a)
		return [ac[0], _action_time(a, ac[0]), ac[1], ac[2]]
	if combat.is_gun():
		var gid: String = combat.weapon.id
		if now - combat.recoil_t < 140.0:
			return ["fp_%s_fire_%s" % [gid, h], (now - combat.recoil_t) / 1000.0, true, true]
		return ["fp_%s_idle_%s" % [gid, h], 0.0, false, false]
	if combat.is_melee():
		return ["fp_%s_%s_%s" % [combat.weapon.id, "guard" if combat.is_guarding() else "idle", h], 0.0, false, false]
	if now < combat.broken_until:
		return ["fp_guard_broken_%s" % h, 0.0, false, false]
	if now < combat.flinch_until:
		return ["fp_flinch_%s" % h, 0.3 - (combat.flinch_until - now) / 1000.0, true, true]
	return ["fp_%s_%s" % ["guard" if combat.is_guarding() else "idle", h], 0.0, false, false]


func _process(delta: float) -> void:
	if combat == null or skeleton == null:
		return
	var now := Fight.now
	var rdt := Fight.rdt
	# a throw: was it a grabbed enemy or the weapon in hand?
	if combat.grabbed != null:
		_had_grab = true
	else:
		if _had_grab and now - combat.throw_t < 100.0:
			_throw_grab = true
		_had_grab = false
		if now - combat.throw_t >= 320.0:
			_throw_grab = false
	var pick := _pick(now)
	var target := {}
	_sample(pick[0], pick[1], target)
	var snap := { -1: pick[2], 1: pick[3], 0: false }
	# parry: the deflecting arm flicks out, on top of the rest
	if not combat.deflect.is_empty():
		var hand := "L" if combat.deflect.hand == &"L" else "R"
		var side := -1 if hand == "L" else 1
		var k: float = (now - float(combat.deflect.t0)) / 230.0
		var busy: bool = not combat.action.is_empty() and snap[side]
		if k < 1.0 and not busy and combat.weapon.is_empty():
			_sample("fp_parry_%s_%s" % [hand, HN[combat.stance]], k * 0.23, target, side)
			snap[side] = true
	var amt := 1.0 - exp(-delta * EASE_RATE)
	var c := _clip(pick[0])
	var sides := {}
	if not c.is_empty():
		@warning_ignore("shadowed_variable_base_class")
		for tr in c.tracks:
			sides[tr[0]] = tr[2]
	for b in target:
		var q: Quaternion = target[b]
		if _cur.has(b) and not snap[sides.get(b, 0)]:
			q = (_cur[b] as Quaternion).slerp(q, amt)
		_cur[b] = q
		skeleton.set_bone_pose_rotation(b, q)
	_update_held()
	_show_syringe(not combat.stim.is_empty())
	# whole-arm moves (prototype updateArms / updateCamera): mouse sway, breathing, walk bob, slip dip, block jolt, FOV kick
	if arm_group and player:
		arm_group.rotation.y = Fight.damp(arm_group.rotation.y, clampf(-player.look_vx * 0.0012, -0.07, 0.07), 14.0, rdt)
		arm_group.rotation.x = Fight.damp(arm_group.rotation.x, clampf(-player.look_vy * 0.0012, -0.05, 0.05), 14.0, rdt)
		var bob := player.bob
		var mv := player.move_amt
		var jolt := combat.block_jolt if combat.block_jolt > 0.01 else 0.0
		var dip := Fight.damp(_dip, -0.04 if not combat.dodge.is_empty() else 0.0, 12.0, rdt)
		_dip = dip
		arm_group.position = Vector3(
				cos(bob) * 0.008 * mv,
				dip + sin(now * 0.0021) * 0.006 + sin(bob * 2.0) * 0.01 * mv - jolt * 0.02,
				Fight.fov_kick * -0.004 + jolt * 0.07)


var _dip := 0.0


# ───────────── things in the hands ─────────────

## The weapon in hand: built when the weapon changes, child of the kit's grip socket so it follows the hand.
func _update_held() -> void:
	var id: String = combat.weapon.get("id", "")
	if id != _held_id:
		_held_id = id
		if _held:
			_held.queue_free()
			_held = null
		var ps := WeaponDefs.weapon_scene(id) if id != "" else null
		var sock := body.socket("grip_gun.R" if WeaponDefs.is_gun(id) else "grip.R") if ps else null
		if ps and sock:
			_held = ps.instantiate()
			sock.add_child(_held)
			var s := body.global_basis.get_scale().y
			_held.scale = Vector3.ONE / maxf(s, 0.001)             # the body is scaled 0.93; weapons stay real size
			_held_fp = not body.first_person                    # force the flags below
	if _held == null:
		return
	_held.visible = combat.grabbed == null and combat.stim.is_empty()
	if _held_fp != body.first_person:
		_held_fp = body.first_person
		_view_flags(_held, _held_fp)


## First person: drawn like the arms (no clipping into walls, no wobble) and left out of mirrors. Third person: a
## normal world mesh.
func _view_flags(n: Node, fp: bool) -> void:
	if fp:
		preload("res://scripts/render/ps2_vm.gd").adopt(n)   # Dec 14: viewmodel-capable materials (ps2_vm.gd)
	for mi: MeshInstance3D in n.find_children("*", "MeshInstance3D", true, false):
		mi.set_instance_shader_parameter(&"ps2_viewmodel", 1.0 if fp else 0.0)
		mi.layers = PlayerBody.VIEWMODEL_LAYER if fp else PlayerBody.WORLD_LAYER
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## The stim in the left hand while injecting (prototype arms.syringe).
func _show_syringe(on: bool) -> void:
	if on and _syringe == null:
		var sock := body.socket("grip.L")
		var ps := load("res://art/itm/NN_itm_stim_%s.glb" % ("shot" if combat.stim.id == "patch" else combat.stim.id)) as PackedScene
		if ps and sock:
			_syringe = ps.instantiate() as Node3D
			_syringe.scale = Vector3.ONE * 0.8 / maxf(body.global_basis.get_scale().y, 0.001)
			_syringe.rotation = Vector3(PI, 0.0, 0.0)            # needle out of the little-finger side, toward the other arm
			sock.add_child(_syringe)
			_view_flags(_syringe, body.first_person)
	elif not on and _syringe:
		_syringe.queue_free()
		_syringe = null
