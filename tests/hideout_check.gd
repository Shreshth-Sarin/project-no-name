extends Node
# Hideout check (Dec 7): F at the shop opens the jewelry panel; buying + wearing dresses the player.
const OUT := "res://tests/_out/hideout/"

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(1.0).timeout
	main.go_hideout()
	await get_tree().create_timer(1.5).timeout
	var h = main.content
	print("HIDEOUTCHECK spots=%d" % h._spots.size())
	var shop = null
	for s in h._spots:
		if s[1] == "SHOP": shop = s[0]
	var p = h.get_node("Player")
	p.global_position = shop.global_position + Vector3(0.3, 0, 0.3)
	await get_tree().create_timer(0.5).timeout
	print("HIDEOUTCHECK prompt='%s'" % h._prompt.text)
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + "1_prompt.png")
	GameData.save["cash"] = 5000
	h._menu.open("jewelry")
	h._menu._buy(h._menu.JEWELRY[1])
	await get_tree().create_timer(0.4, true, false, true).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + "2_shop.png")
	print("HIDEOUTCHECK equip=%s cash=%d paused=%s" % [GameData.save.equip, GameData.save.cash, get_tree().paused])
	h._menu.close()
	print("HIDEOUTCHECK_DONE")
	get_tree().quit()
