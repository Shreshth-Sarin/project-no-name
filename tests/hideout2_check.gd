extends Node
# Hideout check 2 (Dec 7): mirror reflection + body double, shop portrait try-on, street door pop-up.
const OUT := "res://tests/_out/hideout2/"

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")

func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	GameData.save["equip"] = {}
	GameData.save["owned"] = {}
	GameData.save["cash"] = 6000
	main.go_hideout()
	await _wait(1.5)
	var h = main.content
	var p: FPPlayer = h.get_node("Player")
	print("H2 mirror=%s double=%s size=%s normal=%s right=%s" % [h.mirror != null, h.double != null, h.mirror.size, h.mirror.normal, h.mirror.right])
	var stand: Node3D = h.get_node("NN_env_hideout").find_child("MIRROR_stand", true, false)
	p.global_position = stand.global_position + Vector3(-0.6, 0, 0.25)
	p.set_facing(-PI / 2.0)        # look at +X: the mirror
	await _wait(1.0)
	print("H2 mirror active=%s cam=%s" % [h.mirror.active, h.mirror._cam.global_position])
	var sk: Skeleton3D = h.double.body.find_child("Skeleton3D", true, false)
	var hb := sk.find_bone("hand.R")
	print("H2 double hand.R global %s rest %s" % [sk.global_transform * sk.get_bone_global_pose(hb).origin, sk.global_transform * sk.get_bone_global_rest(hb).origin])
	await _shot("1_mirror")
	# stance flick + punch so the double moves
	var c: PlayerCombat = p.get_node("PlayerCombat")
	c.try_attack("hook", "R")
	await _wait(0.12)
	await _shot("2_mirror_punch")
	# buy and wear a chain + shades: mirror shows them
	h._menu.open("jewelry")
	h._menu._buy(h._menu.JEWELRY[1])
	h._menu.open("jewelry")
	h._menu._buy(h._menu.JEWELRY[9])
	h._menu.close()
	await _wait(0.8)
	await _shot("3_mirror_jewelry")
	# shop: pick an item → try-on on the portrait
	h._menu.open("jewelry")
	await _wait(0.5)
	await _shot("4_shop_open")
	h._menu._select(h._menu.JEWELRY[4])   # iced-out watch: not owned
	await _wait(0.8)
	await _shot("5_shop_tryon_watch")
	h._menu._select(h._menu.JEWELRY[12])  # cap
	await _wait(0.8)
	print("H2 shot=%s k=%.2f campos=%s fps=%d" % [h._menu._shot, h._menu._shot_k, h._menu._pcam.position, Engine.get_frames_per_second()])
	await _shot("6_shop_tryon_cap")
	print("H2 tryon equip_saved=%s sel=%s" % [GameData.save.equip, h._menu._sel.get("id", "")])
	h._menu._cancel()
	await _wait(0.5)
	await _shot("7_shop_cancel")
	h._menu.close()
	# door
	p.global_position = Vector3(0, 0, 0.9)
	p.set_facing(0.0)
	await _wait(0.6)
	print("H2 door prompt='%s'" % h._prompt.text)
	h._open_door()
	await _wait(0.4)
	await _shot("8_door")
	print("H2 next=%s paused=%s" % [h.next_level(), get_tree().paused])
	h._door_ui.finish("outside")
	await _wait(2.0)
	print("H2 after door where=%s paused=%s" % [main.where, get_tree().paused])
	print("H2_DONE")
	get_tree().quit()
