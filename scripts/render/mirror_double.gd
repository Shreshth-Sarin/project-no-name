class_name MirrorDouble
extends Node3D
## The player as the mirror sees them (Dec 7). In first person the player's own body is split for the eyes: the
## torso / legs / head are hidden (layer 2) and the arms are drawn as a viewmodel in front of the camera (layer 3).
## Neither looks right from outside, so the mirror draws this second copy of the player kit instead, on render layer
## 20, which only PlanarMirror's camera sees.
##
## Every frame it stands where the real body stands and copies the real skeleton's bone rotations after the IK has
## run (Skeleton3D.skeleton_updated), so guard, punches and the stance flick show in the mirror. The copy keeps the
## kit's own arm lengths (the first-person rig stretches the real arms). A simple leg swing from the head bob stands
## in for a walk cycle. Look and jewelry come from GameData like PlayerBody; call redress() after a change.

const KIT := "res://art/chr/NN_chr_player_v2_kit.glb"
const LAYER_BITS := 1 << (PlanarMirror.MIRROR_ONLY_LAYER - 1)

var player: FPPlayer
var body: PlayerBody                    ## this copy (PlayerBody in third-person mode)
var _src_body: Node3D
var _src_skel: Skeleton3D
var _skel: Skeleton3D
var _thigh := [-1, -1]
var _shin := [-1, -1]


func setup(p: FPPlayer) -> void:
	player = p
	_src_body = p.get_node_or_null("Body")
	if _src_body == null:
		push_error("MirrorDouble: player has no Body")
		return
	_src_skel = _src_body.find_child("Skeleton3D", true, false)
	var kit := (load(KIT) as PackedScene).instantiate()
	kit.set_script(PlayerBody)
	body = kit as PlayerBody
	body.first_person = false
	add_child(body)
	body.force_layers(LAYER_BITS)
	for mi: MeshInstance3D in body.find_children("*", "MeshInstance3D", true, false):
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_skel = body.find_child("Skeleton3D", true, false)
	for i in 2:
		var s := "L" if i == 0 else "R"
		_thigh[i] = _skel.find_bone("thigh." + s)
		_shin[i] = _skel.find_bone("shin." + s)
	if _src_skel:
		_src_skel.skeleton_updated.connect(_copy_pose)
	# the main camera must never draw the double
	if p.camera:
		p.camera.set_cull_mask_value(PlanarMirror.MIRROR_ONLY_LAYER, false)


func redress() -> void:
	if body:
		body.apply_look(GameData.save.get("look", {}))
		body.apply_jewelry(GameData.save.get("equip", {}))


func _process(_delta: float) -> void:
	if _src_body and is_instance_valid(_src_body):
		global_transform = _src_body.global_transform
		body.transform = Transform3D.IDENTITY


func _copy_pose() -> void:
	if _skel == null or not is_instance_valid(_src_skel):
		return
	var n := mini(_skel.get_bone_count(), _src_skel.get_bone_count())
	for i in n:
		_skel.set_bone_pose_rotation(i, _src_skel.get_bone_pose_rotation(i))
	for i in mini(2, n):                                  # root + hips: position too (crouch, dodge dip)
		_skel.set_bone_pose_position(i, _src_skel.get_bone_pose_position(i))
	# walk: swing the thighs with the head bob, bend the back knee a little
	var sw := sin(player.bob) * 0.5 * player.move_amt
	for i in 2:
		var sgn := 1.0 if i == 0 else -1.0
		if _thigh[i] >= 0:
			_skel.set_bone_pose_rotation(_thigh[i], _skel.get_bone_pose_rotation(_thigh[i]) * Quaternion(Vector3.RIGHT, sw * sgn))
		if _shin[i] >= 0:
			_skel.set_bone_pose_rotation(_shin[i], _skel.get_bone_pose_rotation(_shin[i]) * Quaternion(Vector3.RIGHT, -maxf(0.0, sw * sgn) * 0.8))
