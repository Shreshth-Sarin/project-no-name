@tool
class_name FPArmRig
extends SkeletonModifier3D
## First-person arm proportions = the prototype's arm rig (game.js buildArm / placeArm):
##   shoulders at (±0.21, -0.36, +0.06) in camera space, upper arm 0.42 m, forearm 0.42 m to the fist centre.
## The kit's real arms are shorter (0.31 + 0.28 m after the 0.93 body scale), so the prototype's punch targets
## (0.9-1.0 m out) would be out of reach. This modifier pins the shoulders to the ShoulderL / ShoulderR markers
## under ArmTargets and lengthens the two segments while the body is in first person. Third-person shots
## (PlayerBody.first_person = false) turn it off, so the body keeps its real proportions there.
## Must sit ABOVE ArmIK under Skeleton3D: it changes the arm before the IK solves it.

@export var shoulder_l: Node3D
@export var shoulder_r: Node3D
## Prototype segment lengths in metres (camera space). The forearm length is to the fist centre, as in the prototype.
@export var upper_len := 0.42
@export var fore_len := 0.42
## Fist centre past the wrist along the hand bone (+Y), measured on NN_chr_player_kit after the 0.93 scale.
const FIST_OFFSET := 0.054

const ARMS := [["upperarm.L", "forearm.L", "hand.L"], ["upperarm.R", "forearm.R", "hand.R"]]


## Segment length factors (new length / kit length) per side, for PlayerBody to stretch the arm meshes to match.
func stretch_factors(side_index: int) -> Vector2:
	var sk := get_skeleton()
	if sk == null:
		return Vector2.ONE
	var scale := sk.global_basis.get_scale().y
	var b: Array = ARMS[side_index]
	var up_rest := sk.get_bone_rest(sk.find_bone(b[1])).origin.length() * scale
	var fore_rest := sk.get_bone_rest(sk.find_bone(b[2])).origin.length() * scale
	return Vector2(upper_len / up_rest, (fore_len - FIST_OFFSET) / fore_rest)


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null:
		return
	var to_skel := sk.global_transform.affine_inverse()
	for i in 2:
		var marker := shoulder_l if i == 0 else shoulder_r
		if marker == null or not marker.is_inside_tree():
			continue
		var b: Array = ARMS[i]
		var up := sk.find_bone(b[0])
		var fore := sk.find_bone(b[1])
		var hand := sk.find_bone(b[2])
		var k := stretch_factors(i)
		# Lengthen the segments: move the child bones out along their rest offsets.
		sk.set_bone_pose_position(fore, sk.get_bone_rest(fore).origin * k.x)
		sk.set_bone_pose_position(hand, sk.get_bone_rest(hand).origin * k.y)
		# Pin the shoulder: keep the upper arm's global rotation, move its origin onto the marker.
		var g := sk.get_bone_global_pose(up)
		sk.set_bone_global_pose(up, Transform3D(g.basis, to_skel * marker.global_position))
