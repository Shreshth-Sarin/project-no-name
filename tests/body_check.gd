extends Node
# Player body check: loads main.tscn, reports outfit / layers / IK accuracy, saves a first-person screenshot
# (res://tests/_out/body_fp.png) and a third-person one from a test camera (body_tp.png), then quits.

func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	for i in 20:
		await get_tree().process_frame
	var player := main.find_child("Player", true, false) as Node3D
	var body := player.get_node("Body") as Node3D
	var sk := body.find_child("Skeleton3D", true, false) as Skeleton3D
	var shown := 0
	var fp := 0
	for mi in body.find_children("*", "MeshInstance3D", true, false):
		if mi.visible:
			shown += 1
			if mi.layers == 1: fp += 1
	print("BODYCHECK visible_meshes=%d fp_layer=%d body_layer=%d" % [shown, fp, shown - fp])
	for side in ["L", "R"]:
		var att := sk.get_node("hand_" + side) as Node3D
		var hand := att.global_transform
		var tgt := player.get_node("Head/Camera3D/ArmTargets/Hand" + side) as Node3D
		print("BODYCHECK hand.%s at %s target %s miss=%.3f m" % [side, hand.origin.snappedf(0.01), tgt.global_position.snappedf(0.01), hand.origin.distance_to(tgt.global_position)])
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	var img := get_viewport().get_texture().get_image()
	if img:
		img.save_png("res://tests/_out/body_fp.png")
	# third-person test shot: in front of the player, looking back at it, all layers on
	body.first_person = false
	var cam := Camera3D.new()
	player.get_parent().add_child(cam)
	var front := -player.global_basis.z
	cam.global_position = player.global_position + front * 2.2 + Vector3(0.6, 1.4, 0)
	cam.look_at(player.global_position + Vector3(0, 1.1, 0))
	cam.current = true
	for i in 10:
		await get_tree().process_frame
	img = get_viewport().get_texture().get_image()
	if img:
		img.save_png("res://tests/_out/body_tp.png")
	await get_tree().create_timer(2.0).timeout
	print("BODYCHECK_DONE")
	get_tree().quit()
