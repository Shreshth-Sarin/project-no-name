extends Node
# Frame time in USA L01 with the Dec 5 lights on and off, at the start and in the boss court.
# Writes res://tests/_out/loot/perf.txt. Run: run_project(scene = "res://tests/perf_check.tscn").

var lines: Array[String] = []


func _ready() -> void:
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	main.start_level("usa", 1)
	await _wait(2.5)
	var lvl = main.content
	for a in lvl._areas:
		a.started = true
	var p = lvl.player
	var extra: Array = []
	for n in lvl.find_children("*", "Light3D", true, false):
		var nm := String(n.name)
		if nm.ends_with("_spot") or nm.begins_with("LIGHT_pole") or (nm.begins_with("LIGHT_string_") and nm.count("_") >= 3):
			extra.append(n)
	lines.append("lights total=%d new=%d" % [lvl.find_children("*", "Light3D", true, false).size(), extra.size()])
	for spot in [[Vector3(4, 0, -1.8), 0.0, "A"], [Vector3(6, 0, -46.0), 0.0, "court"]]:
		p.global_position = spot[0]
		p.set_facing(spot[1])
		for on in [true, false]:
			for l in extra:
				l.visible = on
			await _wait(1.0)
			var t0 := Time.get_ticks_usec()
			var f0 := Engine.get_process_frames()
			await _wait(2.0)
			var frames := Engine.get_process_frames() - f0
			var ms := (Time.get_ticks_usec() - t0) / 1000.0 / maxf(1.0, frames)
			lines.append("%s new_lights=%s: %.2f ms/frame (%.0f fps)" % [spot[2], on, ms, 1000.0 / ms])
	var f := FileAccess.open("res://tests/_out/loot/perf.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout
