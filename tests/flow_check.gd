extends Node
# Flow check: main.tscn → title → globe → tap USA (picking) → country view → L01 prototype (spawns a wave) → fake win →
# back on the map with the takeover → hideout → spar. Screenshots in res://tests/_out/flow/, FLOWCHECK lines in the log.
# The player's real save is restored at the end. Run: run_project(scene = "res://tests/flow_check.tscn").

const OUT := "res://tests/_out/flow/"
var main


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var saved_world: Dictionary = GameData.save.duplicate(true)
	GameData.save["world"] = {}
	GameData.save["taken"] = {}
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.5)
	_shot("1_title")
	var map = main.map
	map._on_tap(Vector2(400, 400))                       # tap anywhere on the title
	await _wait(1.6)
	_shot("2_globe")
	map.ctl.face(105.0, 28.0)
	await _wait(0.6)
	_shot("2b_locks_asia")
	map.ctl.face(-95.0, 10.0)
	await _wait(0.6)
	_shot("2c_outlines_americas")
	map.ctl.face(-97.0, 38.0)
	await _wait(0.3)
	var look: Node3D = map.ctl.root.find_child("LOOK_usa", true, false)
	var sp: Vector2 = map.cam.unproject_position(look.global_position)
	print("FLOWCHECK pick usa at %s -> '%s' ; ocean -> '%s'" % [sp, map.pick_country(sp), map.pick_country(sp + Vector2(0, 160))])
	map._hover(sp)
	await _wait(0.2)
	_shot("3_hover")
	map._on_tap(sp)
	await _wait(2.2)
	_shot("4_country_usa")
	print("FLOWCHECK country=%s pins=%s rows=%d" % [map.country, map.pins.keys(), map.level_list.get_child_count()])
	var pin: Node3D = map.pins.get("L01")
	if pin:
		print("FLOWCHECK pin L01 screen=%s" % map.cam.unproject_position(pin.global_position))
	main.start_level("usa", 1)
	await _wait(2.5)
	_shot("5_level_start")
	var lvl = main.content
	print("FLOWCHECK level geometry=%d scenes=%d lights=%d boxes=%d areas=%d" % [lvl.get_node("Geometry").get_child_count(),
		lvl.get_node("Scenes").get_child_count(), lvl.find_children("*", "OmniLight3D", false, false).size(), Fight.boxes.size(), lvl._areas.size()])
	lvl.player.global_position = Vector3(4, 0, -6)
	await _wait(4.0)
	print("FLOWCHECK area=%d enemies=%d" % [lvl._current, Fight.enemies.size()])
	_shot("6_level_wave")
	lvl._win()
	await _wait(5.5)
	print("FLOWCHECK after win where=%s usa_beaten=%d" % [main.where, GameData.beaten("usa")])
	_shot("7_takeover")
	await _wait(2.0)
	_shot("8_takeover_done")
	main.go_hideout()
	await _wait(1.5)
	_shot("9_hideout")
	main.go_spar()
	await _wait(1.5)
	_shot("10_spar")
	main.show_map("globe")
	await _wait(1.5)
	_shot("11_back_to_globe")
	GameData.save = saved_world
	GameData.write_save()
	print("FLOWCHECK_DONE")
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(n: String) -> void:
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
