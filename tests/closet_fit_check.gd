extends Node
# Closet fit check (Dec 16): boss and goon pieces on the shop portrait, three outfits, plus this run's engine log.
const OUT := "res://tests/_out/hideout3/"

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")

func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout

func _ready() -> void:
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	GameData.save["closet"] = {}
	GameData.save["outfit"] = {}
	GameData.save["equip"] = {}
	GameData.save["cash"] = 50000
	main.go_hideout()
	await _wait(1.2)
	var m: HideoutMenu = main.content._menu
	var outfits := [
		["goon:top/leather_jacket", "goon:bottom/suit_pants", "goon:shoes/dress_shoes", "goon:armor/hockey_mask", "goon:gear/cigarette"],
		["boss:usa_L02:top/slicker", "boss:usa_L02:bottom/work_pants", "boss:usa_L02:shoes/rubber_boots", "boss:usa_L02:hat/wool_cap", "boss:usa_L02:teeth/pipe"],
		["boss:usa_L06:top/silk_shirt", "boss:usa_L06:outer/overcoat", "boss:usa_L06:bottom/slacks", "boss:usa_L06:hair/slick", "boss:usa_L07:back/eagle_cape", "goon:armor/bracers"],
	]
	for i in outfits.size():
		GameData.save["outfit"] = {}
		for k in outfits[i]:
			Closet.add_found([k])
			Closet.buy(k)
			Closet.wear(k)
		m.open("closet")
		await _wait(0.8)
		await _shot("fit_%d" % i)
		m._yaw = PI * 0.75
		await _wait(0.3)
		await _shot("fit_%d_back" % i)
		m.close()
		await _wait(0.2)
	var src := FileAccess.get_file_as_string("user://logs/godot.log")
	var f := FileAccess.open(OUT + "engine_log.txt", FileAccess.WRITE)
	f.store_string(src)
	f.close()
	get_tree().quit()
