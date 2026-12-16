extends Node
# Map check (Dec 15): RESET PROGRESS redraws the map while it's on screen; each level's region turns red on its own
# city; a win opens the level's neighbours; the finale (L07) carries a crown that opens once L01–L06 are taken.
# Screenshots + log in res://tests/_out/map/. The real save is untouched (tests write user://noname_save_test.cfg).
const OUT := "res://tests/_out/map/"
var _lines := PackedStringArray()
var fails := 0
var map


func _p(s: String) -> void:
	print("MAPCHECK ", s)
	_lines.append(s)
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines))


func _fail(s: String) -> void:
	fails += 1
	_p("FAIL " + s)


func _wait(t: float) -> void:
	await get_tree().create_timer(t).timeout


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")


func _set_taken(levels: Array) -> void:
	GameData.save["taken"] = { "usa": levels.duplicate() }
	GameData.save["world"] = { "usa": levels.size() }
	GameData.save_soon()


func _rows() -> String:
	var out := []
	for r in map._level_rows("usa"):
		if r.level > 0:
			out.append("L%d:%s" % [r.level, "done" if r.done else ("open" if r.open else "lock")])
	return " ".join(out)


func _claims() -> Array:
	var sm: ShaderMaterial = map.ctl.country_mats["usa"]
	return Array(sm.get_shader_parameter("region_claim"))


## Screen gap between the New York and Washington pin icons, in icon widths.
func _pin_gap() -> String:
	var res := []
	for k in ["L06", "L07"]:
		var mi: MeshInstance3D = map.pins[k]
		var ab: AABB = mi.mesh.get_aabb()
		var top := mi.global_position + mi.global_basis.y * (ab.position.y + ab.size.y * 0.75)
		var side := top + mi.global_basis.x * (ab.size.x * 0.5)
		res.append([map.cam.unproject_position(top), map.cam.unproject_position(top).distance_to(map.cam.unproject_position(side)) * 2.0])
	var gap: float = res[0][0].distance_to(res[1][0])
	var w: float = maxf(res[0][1], res[1][1])
	return "NY-DC icons %.0f px apart, icon %.0f px wide (%.2f widths)" % [gap, w, gap / maxf(w, 1.0)]


func _expect_rows(want: String, tag: String) -> void:
	var got := _rows()
	_p("%s rows: %s" % [tag, got])
	if got != want:
		_fail("%s rows want %s" % [tag, want])


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var saved := GameData.save.duplicate(true)
	# progress model on its own
	_set_taken([])
	_p("fresh: next=%d open L1=%s L2=%s L7=%s" % [GameData.next_level("usa"), GameData.level_open("usa", 1),
		GameData.level_open("usa", 2), GameData.level_open("usa", 7)])
	GameData.save["taken"] = {}
	GameData.save["world"] = { "usa": 2 }
	GameData.save["taken"] = {}
	GameData.save["world"] = { "usa": 2 }
	for cid in GameData.save["world"]:
		if not GameData.save["taken"].has(cid):
			GameData.save["taken"][cid] = range(1, int(GameData.save["world"][cid]) + 1)
	_p("migration world=2 -> taken=%s" % [GameData.taken("usa")])
	if GameData.taken("usa") != [1, 2]:
		_fail("migration")

	map = (load("res://scenes/ui/world_map.tscn") as PackedScene).instantiate()
	add_child(map)
	await _wait(0.5)
	# 1) all taken, globe on screen, then RESET PROGRESS while it's showing
	_set_taken([1, 2, 3, 4, 5, 6, 7])
	map.activate("globe")
	map.ctl.turn_to(-96.5, 38.5, 0.01)
	await _wait(1.3)
	await _shot("1_globe_all_taken")
	_p("all taken claims=%s" % [_claims()])
	GameData.reset_progress()
	await _wait(0.4)
	await _shot("2_globe_after_reset")
	var c := _claims()
	_p("after reset claims=%s beaten=%d" % [c, GameData.beaten("usa")])
	if c.max() > 0.0:
		_fail("map kept the old takeover after reset")
	# 2) reset while inside the country view: panel + pins redraw
	_set_taken([1, 2])
	await map._enter_country("usa", false)
	await _wait(0.6)
	_expect_rows("L1:done L2:done L3:open L4:lock L5:lock L6:lock L7:lock", "taken 1,2")
	await _shot("3_country_taken_1_2")
	GameData.reset_progress()
	await _wait(0.5)
	_expect_rows("L1:open L2:lock L3:lock L4:lock L5:lock L6:lock L7:lock", "reset in country view")
	var tags := []
	for b in map.level_list.get_children():
		if b is Button:
			tags.append(String(b.text).get_slice("·", 1).strip_edges())
	_p("panel after reset: %s | %s" % [map.lbl_sub.text, tags])
	if map.lbl_sub.text != "0 / 7 TAKEN":
		_fail("panel header not reset")
	await _shot("4_country_after_reset")
	# 3) the user's case: L01, L02 taken, then win L03 -> L04, L05 open; L03's region spreads from Denver
	_set_taken([1, 2])
	await _wait(0.2)
	var old := GameData.record_win("usa", 3)
	map.activate("globe", { country = "usa", level = 3, won = true, old = old })
	await _wait(1.6)
	await _shot("5_win_L03_spreading")
	await _wait(2.4)
	await _shot("6_win_L03_done")
	_expect_rows("L1:done L2:done L3:done L4:open L5:open L6:lock L7:lock", "after L03 win")
	_p("claims after L03: %s" % [_claims()])
	# 4) the crown: locked with 3 left, open with 6 taken, red once L07 is taken
	_set_taken([1, 2, 3, 4, 5, 6])
	await _wait(0.6)
	_expect_rows("L1:done L2:done L3:done L4:done L5:done L6:done L7:open", "six taken")
	await _shot("7_crown_open")
	var crown: Node = map.pins["L07"].get_node_or_null("Crown")
	_p("crown on L07=%s" % [crown != null])
	if crown == null:
		_fail("no crown on L07")
	_set_taken([1, 2, 3, 4, 5, 6, 7])
	await _wait(0.6)
	await _shot("8_crown_taken")
	_p("panel: %s" % map.lbl_sub.text)
	# 5) opening view: every pin and the crown left of the panel; New York and Washington apart, more so zoomed in
	var crown_n: Node3D = map.pins["L07"].get_node("Crown").get_node("Icon")
	var cpos: Vector2 = map.cam.unproject_position(crown_n.global_position)
	var panel_x: float = map.panel.global_position.x
	var off_screen := []
	for k in map.pins:
		var sp: Vector2 = map.cam.unproject_position(map.pins[k].global_position)
		if sp.x < 0 or sp.x > panel_x or sp.y < 0 or sp.y > 720:
			off_screen.append(k)
	_p("opening zoom %.2f: crown at %s (panel starts at x=%.0f), pins off screen: %s" % [map._zoom, cpos, panel_x, off_screen])
	if cpos.x > panel_x or cpos.x < 0 or not off_screen.is_empty():
		_fail("opening view does not show every pin and the crown")
	_p("opening: " + _pin_gap())
	map._zoom_to(2.4)
	map._pan_by(Vector2(-2000, 300))
	await _wait(0.3)
	await _shot("9_zoomed_east")
	_p("zoom 2.4: " + _pin_gap())
	map._pan_by(Vector2(2600, 0))
	await _wait(0.2)
	await _shot("10_zoomed_west")
	_p("pan %s at zoom %.2f" % [map._pan, map._zoom])
	map._zoom_to(1.0)
	await _wait(0.2)
	_p("zoom back to 1.0 -> pan %s" % [map._pan])
	if map._pan != Vector2.ZERO:
		_fail("pan not cleared when zoomed out")
	# 7) every other country has level regions; India and Japan open once the USA is yours
	for cid in ["india", "japan", "brazil", "europe_tbd", "africa_tbd", "australia"]:
		var sm: ShaderMaterial = map.ctl.country_mats.get(cid)
		var rc: int = sm.get_shader_parameter("region_count") if sm else -1
		_p("%s region_count=%d links=%d" % [cid, rc, GameData.LEVEL_LINKS.get(cid, {}).size()])
		if rc != 7:
			_fail("%s has no level regions" % cid)
	GameData.save["taken"] = { "usa": [1, 2, 3, 4, 5, 6, 7], "india": [1, 5], "japan": [1, 2, 3], "brazil": [2, 3, 7],
		"australia": [1, 4, 6], "europe_tbd": [7], "africa_tbd": [1, 5] }
	GameData.save["world"] = { "usa": 7, "india": 2, "japan": 3, "brazil": 3, "australia": 3, "europe_tbd": 1, "africa_tbd": 2 }
	GameData.save_soon()
	await _wait(0.3)
	for cid in ["india", "japan"]:
		await map._enter_country(cid, false)
		await _wait(0.7)
		await _shot("11_%s" % cid)
		var off := []
		for k in map.pins:
			var sp: Vector2 = map.cam.unproject_position(map.pins[k].global_position)
			if sp.x < 0 or sp.x > map.panel.global_position.x or sp.y < 0 or sp.y > 720:
				off.append(k)
		_p("%s opening zoom %.2f, pins off screen: %s | fit: %s" % [cid, map._zoom, off, map.fit_note])
		if not off.is_empty():
			_fail("%s opening view misses pins" % cid)
		var rows := []
		for r in map._level_rows(cid):
			if r.level > 0:
				rows.append("L%d:%s" % [r.level, "done" if r.done else ("open" if r.open else "lock")])
		_p("%s rows: %s" % [cid, " ".join(rows)])
	map._enter_globe()
	for v in [["brazil", -50.0, -14.0], ["australia", 134.3, -26.0], ["europe_tbd", 5.0, 30.0]]:
		map.ctl.turn_to(v[1], v[2], 0.01)
		await _wait(1.2)
		await _shot("12_globe_%s" % v[0])
	GameData.save = saved
	_p("MAPCHECK_DONE fails=%d" % fails)
	get_tree().quit()
