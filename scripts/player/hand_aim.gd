@tool
class_name HandAim
extends SkeletonModifier3D
## Turns both hand bones so the fists face forward with the knuckles out, after ArmIK has placed them.
## Port of game.js placeArm(): aim = lerp(forearm direction, FIST_FWD, 0.55), then roll the fist around the aim.
## Must sit BELOW ArmIK under Skeleton3D: modifiers run top to bottom, so this one sees the IK result.
## Works in the editor too (@tool), so you see the fists while moving HandL / HandR.
##
## Rig facts it relies on (NN_chr_player_kit): hand bone +Y runs along the fingers, +Z is the back of the hand.

## The first-person camera: aim and roll are worked out in its space, like the prototype's arm camera.
@export var camera: Node3D
## 0 = fist follows the forearm, 1 = fist points straight at FIST_FWD. Prototype: 0.55.
@export_range(0.0, 1.0, 0.01) var forward_blend := 0.55
## Roll around the aim axis in radians, per hand. FPArms sets these every frame (prototype A.roll):
## idle side × -0.35, guard side × -1.25, punches up to side × -1.55.
@export var roll_left := 0.35
@export var roll_right := -0.35

## Prototype FIST_FWD: forward and a little up, in camera space (x right, y up, -z forward).
const FIST_FWD := Vector3(0.0, 0.2425356, -0.9701425)   # (0, 0.25, -1) normalized
const HANDS := [["forearm.L", "hand.L"], ["forearm.R", "hand.R"]]

var _aim := [FIST_FWD, FIST_FWD]       # last aim per hand (camera space), for FPArms' wrist targets


## Last fist aim for a side (-1 left, +1 right), camera space.
func aim_cam(side: int) -> Vector3:
	return _aim[0 if side < 0 else 1]


func set_roll(side: int, roll: float) -> void:
	if side < 0:
		roll_left = roll
	else:
		roll_right = roll


func _process_modification() -> void:
	var sk := get_skeleton()
	if sk == null or camera == null or not camera.is_inside_tree():
		return
	# skeleton space -> camera space (rotation only; the body is scaled 0.93 and turned 180°)
	var to_cam := camera.global_basis.orthonormalized().inverse() * sk.global_basis.orthonormalized()
	var from_cam := to_cam.inverse()
	for i in 2:
		var fore := sk.find_bone(HANDS[i][0])
		var hand := sk.find_bone(HANDS[i][1])
		if fore < 0 or hand < 0:
			continue
		var hand_pose := sk.get_bone_global_pose(hand)
		var dir := (to_cam * (hand_pose.origin - sk.get_bone_global_pose(fore).origin)).normalized()
		var aim := dir.lerp(FIST_FWD, forward_blend).normalized()
		_aim[i] = aim
		var roll := roll_left if i == 0 else roll_right
		# Prototype: q = fromUnitVectors(-Z, aim) * axisAngle(-Z, roll); the fist's "up" is the back of the hand.
		var q_aim := Quaternion(Vector3.FORWARD, aim)
		var back := q_aim * (Quaternion(Vector3.FORWARD, roll) * Vector3.UP)
		back = (back - aim * back.dot(aim)).normalized()
		var b := Basis(aim.cross(back), aim, back)          # x, y = fingers, z = back of hand
		sk.set_bone_global_pose(hand, Transform3D(from_cam * b, hand_pose.origin))
