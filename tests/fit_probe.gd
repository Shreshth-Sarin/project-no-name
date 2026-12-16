extends Node
# One-off: why does Japan's opening fit run down to ZOOM_MIN?
var map
func _ready() -> void:
	get_window().size = Vector2i(1280, 720)
	GameData.save["taken"] = { "usa": [1, 2, 3, 4, 5, 6, 7] }
	GameData.save["world"] = { "usa": 7 }
	map = (load("res://scenes/ui/world_map.tscn") as PackedScene).instantiate()
	add_child(map)
	await get_tree().create_timer(0.5).timeout
	map.activate("globe")
	await get_tree().create_timer(0.3).timeout
	var lines := []
	for cid in ["usa", "india", "japan"]:
		await map._enter_country(cid, false)
		await get_tree().create_timer(0.3).timeout
		var vp := get_viewport().get_visible_rect().size
		lines.append("%s zoom=%.2f panel_x=%.0f vp=%s" % [cid, map._zoom, map.panel.global_position.x, vp])
		for z in [1.3, 1.0, 0.8]:
			var c: Vector3 = Vector3(0, 0, 1.0) + map._cview_rel_cam / z
			var l: Vector3 = Vector3(0, 0, 1.0) + map._cview_rel_look / z
			map.cam.global_transform = Transform3D(Basis.IDENTITY, c).looking_at(l, Vector3.UP)
			var pts := []
			for k in map.PIN_SPOTS[cid]:
				var sp: Array = map.PIN_SPOTS[cid][k]
				var w: Vector3 = map.ctl.spin.global_transform * (map.ctl.lonlat_dir(float(sp[0]), float(sp[1])) * 1.06)
				var s2: Vector2 = map.cam.unproject_position(w)
				pts.append("%s(%.0f,%.0f)" % [k, s2.x, s2.y])
			lines.append("  z=%.1f %s" % [z, " ".join(pts)])
	var f := FileAccess.open("res://tests/_out/fit_probe.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	get_tree().quit()
