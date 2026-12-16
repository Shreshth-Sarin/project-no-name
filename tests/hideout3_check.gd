extends Node
# Hideout check 3 (Dec 16): startup music (starts after the first smooth frames, fades in), full-res mirror composite,
# closet (kit clothes + boss / goon pieces: buy, wear, take off), the list keeping its scroll, tape deck on its own.
# Log: tests/_out/hideout3/log.txt (the Godot MCP drops output when the process quits). Writes the test save only.
const OUT := "res://tests/_out/hideout3/"

var _log := PackedStringArray()


func _p(s: String) -> void:
	print(s)
	_log.append(s)
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_log))


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")


func _wait(t: float) -> void:
	await get_tree().create_timer(t, true, false, true).timeout


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var t0 := Time.get_ticks_msec()
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	# 1. music start
	var frames := []
	var last := Time.get_ticks_msec()
	var started_at := -1
	for i in 240:
		await get_tree().process_frame
		var now := Time.get_ticks_msec()
		frames.append(now - last)
		last = now
		if Audio._started and started_at < 0:
			started_at = now - t0
			_p("H3 music started at %d ms (frame %d), gain=%.2f, frame times so far %s" % [started_at, i, Audio._music_gain, str(frames)])
		if started_at >= 0 and now - t0 > started_at + 1500:
			break
	_p("H3 music gain 1.5 s after start = %.2f (want ~1), layers=%d track=%s" % [Audio._music_gain, Audio._layers.size(), Audio.track.resource_path if Audio.track else "none"])
	var db := []
	for p in Audio._layers:
		db.append(snappedf(p.volume_db, 0.1))
	_p("H3 layer volumes dB %s" % str(db))
	# 2. hideout + mirror
	GameData.save["equip"] = {}
	GameData.save["owned"] = {}
	GameData.save["closet"] = {}
	GameData.save["outfit"] = {}
	GameData.save["cash"] = 20000
	main.go_hideout()
	await _wait(1.5)
	var h = main.content
	var p: FPPlayer = h.get_node("Player")
	var stand: Node3D = h.get_node("NN_env_hideout").find_child("MIRROR_stand", true, false)
	p.global_position = stand.global_position + Vector3(-0.6, 0, 0.25)
	p.set_facing(-PI / 2.0)
	await _wait(1.0)
	_p("H3 mirror active=%s composite=%s sv=%s post mirror_on=%s" % [h.mirror.active, h.mirror._composite, h.mirror._sv.size,
			main.view.post_material.get_shader_parameter("mirror_on")])
	await _shot("1_mirror_fullres")
	# 3. closet: catalog, found pieces after a run
	var cat := Closet.catalog()
	var n := { kit = 0, boss = 0, goon = 0 }
	for it in cat:
		n[it.src] += 1
	_p("H3 catalog %s" % str(n))
	var fresh := Closet.add_found(Closet.boss_keys("usa_L01") + Closet.boss_keys("usa_L02") + ["goon:top/leather_jacket", "goon:gear/beanie", "goon:bottom/suit_pants", "goon:armor/hockey_mask"])
	_p("H3 found %d: %s" % [fresh.size(), ", ".join(PackedStringArray(fresh.map(func(i): return i.name)))])
	var drop := ""
	for i in 30:
		drop = Closet.goon_drop({ top = { id = "jersey" }, bottom = { id = "jeans" }, shoes = { id = "dress_shoes" }, gear = [{ id = "cap_back" }] })
		if drop != "":
			break
	_p("H3 goon_drop sample = %s" % drop)
	var m: HideoutMenu = h._menu
	m.open("closet")
	await _wait(0.6)
	await _shot("2_closet_open")
	# scroll: go down, click a row, check it stays
	m._scroll.scroll_vertical = 420
	await _wait(0.2)
	var before := m._scroll.scroll_vertical
	m._select(Closet.item("boss:usa_L01:top/puffer"))
	await _wait(0.3)
	_p("H3 scroll before click %d after click %d (want equal)" % [before, m._scroll.scroll_vertical])
	await _shot("3_closet_tryon_puffer")
	# buy + wear the puffer, track pants, high-tops, visor; goon beanie
	for k in ["boss:usa_L01:top/puffer", "boss:usa_L01:bottom/track", "boss:usa_L01:shoes/hightop", "boss:usa_L01:face/visor", "goon:gear/beanie"]:
		var ok := Closet.buy(k)
		Closet.wear(k)
		_p("H3 buy %s ok=%s state=%s" % [k, ok, Closet.state(k)])
	m._done()
	await _wait(0.5)
	_p("H3 scroll after buy %d" % m._scroll.scroll_vertical)
	_p("H3 outfit %s cash %d drip %.2f" % [str(GameData.save.outfit), int(GameData.save.cash), HideoutMenu.drip_bonus()])
	await _shot("4_closet_wearing")
	m.close()
	await _wait(0.8)
	await _shot("5_mirror_boss_outfit")
	# first person: the puffer sleeves on the arms
	p.set_facing(PI / 2.0)
	await _wait(0.5)
	await _shot("6_fp_sleeves")
	p.set_facing(-PI / 2.0)
	# goon pieces
	for k in ["goon:top/leather_jacket", "goon:bottom/suit_pants", "goon:armor/hockey_mask"]:
		Closet.buy(k)
		Closet.wear(k)
	h.double.redress()
	p.get_node("Body").redress()
	await _wait(0.8)
	await _shot("7_mirror_goon_outfit")
	_p("H3 outfit %s" % str(GameData.save.outfit))
	# take off -> back to the kit pieces
	for s in ["top", "bottom", "face", "head", "shoes"]:
		Closet.take_off(s)
	h.double.redress()
	p.get_node("Body").redress()
	await _wait(0.6)
	await _shot("8_mirror_kit_again")
	# 4. shop and tape deck are their own menus
	m.open("shop")
	await _wait(0.5)
	await _shot("9_shop")
	m.close()
	m.open("tapes")
	await _wait(0.5)
	await _shot("10_tapes")
	m.close()
	_p("H3 prompts: %s" % str(h._spots.map(func(s): return s[1])))
	_p("H3_DONE")
	var lg := FileAccess.open(OUT + "engine_log.txt", FileAccess.WRITE)
	lg.store_string(FileAccess.get_file_as_string("user://logs/godot.log"))
	lg.close()
	get_tree().quit()
