class_name FPArmRig
extends SkeletonModifier3D
## First-person arm rig for the v2 player kit (Dec 10). Runs after FPArms has posed the arm bones from the clips.
## The clips (fp_*) store arm DIRECTIONS in body space, baked with the prototype's arm (game.js buildArm / placeArm):
##   shoulders at (±0.21, -0.36, +0.06) in camera space, upper arm 0.42 m, forearm 0.42 m to the fist centre.
## This modifier makes the kit's real arms match that while the body is in first person:
##   1. Length. The kit's arms are shorter (0.31 + 0.27 m after the 0.93 body scale). The skin hangs on leaf bones
##      (upperarm_def, forearm_def and the four forearm twist bones), so the arm is lengthened without shear:
##      the two _def bones are scaled along the bone, and the forearm, twist bones and hand are slid out to match.
##   2. Shoulders are pinned to the ShoulderL / ShoulderR markers under ArmTargets.
##   3. Camera. The whole arm is turned by the rotation of ArmTargets relative to the player (camera pitch, roll and
##      the arm sway), so the arms follow the view the way the prototype's arm camera did.
## Third-person shots (PlayerBody.first_person = false) switch it off: real proportions, body-space arms.
## Changes made here last one frame (Skeleton3D restores the pose before the next update).

@export var shoulder_l: Node3D
@export var shoulder_r: Node3D
## ArmTargets (child of the camera): the clips' arm directions are turned with it.
@export var arm_space: Node3D
## The player root (yaw only): the frame the clips were baked in.
@export var body_space: Node3D
## Prototype segment lengths in metres (camera space). The forearm length is to the fist centre, as in the prototype.
@export var upper_len := 0.42
@export var fore_len := 0.42
## Fist centre past the wrist along the hand bone (+Y), on the v2 kit after the 0.93 scale (grip socket at 0.058 m).
const FIST_OFFSET := 0.054
## Where each forearm twist bone's ring sits along the forearm (0 = elbow, 1 = wrist): it slides out by that share.
const TWIST_RINGS := { "forearm_twist1": 0.42, "forearm_twist2": 0.58, "forearm_twist3": 0.75, "forearm_twist": 1.0 }

var _ids := []          ## per side: bone indices


func _cache(sk: Skeleton3D) -> void:
	_ids.clear()
	for s in ["L", "R"]:
		var d := { up = sk.find_bone("upperarm." + s), fore = sk.find_bone("forearm." + s), hand = sk.find_bone("hand." + s),
				up_def = sk.find_bone("upperarm_def." + s), fore_def = sk.find_bone("forearm_def." + s), tw = [] }
		for n in TWIST_RINGS:
			d.tw.append([sk.find_bone("%s.%s" % [n, s]), TWIST_RINGS[n]])
		_ids.append(d)


## Segment length factors (new length / kit length) per side.
func stretch_factors(side_index: int) -> Vector2:
	var sk := get_skeleton()
	if sk == null:
		return Vector2.ONE
	if _ids.is_empty():
		_cache(sk)
	var s := sk.global_basis.get_scale().y
	var d: Dictionary = _ids[side_index]
	var up_rest := sk.get_bone_rest(d.fore).origin.length() * s
	var fore_rest := sk.get_bone_rest(d.hand).origin.length() * s
	return Vector2(upper_len / up_rest, (fore_len - FIST_OFFSET) / fore_rest)


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	if _ids.is_empty():
		_cache(sk)
	var to_skel := sk.global_transform.affine_inverse()
	var turn := Basis.IDENTITY                      # skeleton space: body-space directions -> camera-space directions
	if arm_space and body_space and arm_space.is_inside_tree():
		var s_rot := sk.global_basis.orthonormalized()
		turn = s_rot.inverse() * arm_space.global_basis.orthonormalized() * body_space.global_basis.orthonormalized().inverse() * s_rot
	for i in 2:
		var marker := shoulder_l if i == 0 else shoulder_r
		if marker == null or not marker.is_inside_tree():
			continue
		var d: Dictionary = _ids[i]
		var k := stretch_factors(i)
		var fore_len_rest := sk.get_bone_rest(d.hand).origin.y
		if d.up_def >= 0:
			sk.set_bone_pose_scale(d.up_def, Vector3(1.0, k.x, 1.0))
		if d.fore_def >= 0:
			sk.set_bone_pose_scale(d.fore_def, Vector3(1.0, k.y, 1.0))
		sk.set_bone_pose_position(d.fore, sk.get_bone_rest(d.fore).origin * k.x)
		sk.set_bone_pose_position(d.hand, sk.get_bone_rest(d.hand).origin * k.y)
		for t in d.tw:
			if t[0] >= 0:
				sk.set_bone_pose_position(t[0], sk.get_bone_rest(t[0]).origin + Vector3(0.0, (k.y - 1.0) * float(t[1]) * fore_len_rest, 0.0))
		# Pin the shoulder and turn the arm with the camera.
		var g := sk.get_bone_global_pose(d.up)
		sk.set_bone_global_pose(d.up, Transform3D(turn * g.basis, to_skel * marker.global_position))
