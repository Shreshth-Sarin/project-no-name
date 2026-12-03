extends Node
# Arms check: loads main.tscn, adds HandAim / PlayerCombat / FPArms to the player by code if the scene doesn't have
# them yet, then shoots first-person screenshots: mid idle, high guard, low idle, right hook windup.
# Prints how well each fist points along its aim. Saves res://tests/_out/arms_*.png, then quits.

var player: Node3D
var cam: Camera3D
var sk: Skeleton3D

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	player = main.find_child("Player", true, false)
	cam = player.get_node("Head/Camera3D")
	sk = player.find_child("Skeleton3D", true, false)
	var aim := sk.get_node_or_null("HandAim")
	if aim == null:
		aim = load("res://scripts/player/hand_aim.gd").new()
		aim.name = "HandAim"
		aim.camera = cam
		sk.add_child(aim)          # added last = runs after ArmIK
	var combat := player.get_node_or_null("PlayerCombat")
	if combat == null:
		combat = load("res://scripts/player/player_combat.gd").new()
		combat.name = "PlayerCombat"
		combat.player = player
		player.add_child(combat)
	var arms := player.get_node_or_null("FPArms")
	if arms == null:
		arms = load("res://scripts/player/fp_arms.gd").new()
		arms.name = "FPArms"
		arms.combat = combat
		arms.hand_l = cam.get_node("ArmTargets/HandL")
		arms.hand_r = cam.get_node("ArmTargets/HandR")
		arms.hand_aim = aim
		player.add_child(arms)
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	await _shot("mid_idle")
	combat.set_stance(0)
	combat.guard_held = true
	await _shot("high_guard")
	combat.guard_held = false
	combat.set_stance(2)
	await _shot("low_idle")
	await get_tree().create_timer(2.0).timeout
	print("ARMSCHECK_DONE")
	get_tree().quit()


func _shot(tag: String) -> void:
	for i in 30:
		await get_tree().process_frame
	for side in ["L", "R"]:
		var hand := sk.get_node("hand_" + side) as Node3D
		var fore := sk.get_node("forearm_" + side) as Node3D
		var fingers := (cam.global_basis.inverse() * hand.global_basis.y).normalized()
		var back := (cam.global_basis.inverse() * hand.global_basis.z).normalized()
		print("ARMSCHECK %s %s wrist_cam=%s fingers_cam=%s back_cam=%s" % [tag, side, (cam.global_transform.affine_inverse() * hand.global_position).snappedf(0.01), fingers.snappedf(0.01), back.snappedf(0.01)])
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("res://tests/_out/arms_%s.png" % tag)
