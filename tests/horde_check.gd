extends Node
# Horde check (Dec 7): goons walk out of the area's doors, circle at 2.8-4.3 m and only attack with a token.
# Spawns 5 goons in area B of USA L01 (max_alive raised to 5 for the test), the player can't be hurt, and for 14 s
# logs how many hold a token and how many are winding up at once. Pass: never more than max_attackers (2).
# Screenshots + log in res://tests/_out/horde/. Run: run_project(scene = "res://tests/horde_check.tscn").

const OUT := "res://tests/_out/horde/"
var log_lines: Array[String] = []


func _log(s: String) -> void:
	print("HORDECHECK " + s)
	log_lines.append(s)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	main.start_level("usa", 1)
	await _wait(1.5)
	var lvl = main.content
	Fight.mode = "practice"
	lvl.max_alive = 5
	var p = lvl.player
	p.global_position = Vector3(6.0, 0.0, -26.0)
	p.set_facing(0.0)
	for i in 2:
		lvl._areas[i].started = true
		lvl._areas[i].cleared = true
	var a: Dictionary = lvl._areas[1]
	a.wave = { goon = 5 }
	a.started = false
	await _wait(0.3)
	var max_tok := 0
	var max_wind := 0
	var shots := 0
	for i in 140:
		await _wait(0.1)
		var tok := 0
		var wind := 0
		var states := {}
		for e in Fight.enemies:
			if not is_instance_valid(e) or e.is_boss:
				continue
			if e.token: tok += 1
			if e.state in ["windup", "strike"]: wind += 1
			states[e.state] = int(states.get(e.state, 0)) + 1
		max_tok = maxi(max_tok, tok)
		max_wind = maxi(max_wind, wind)
		if i % 10 == 0:
			_log("t=%.1fs enemies=%d tokens=%d winding=%d states=%s" % [i * 0.1, Fight.enemies.size(), tok, wind, states])
		if i in [25, 60, 110]:
			shots += 1
			await _shot("%d_crowd" % shots)
	_log("max tokens=%d max winding=%d limit=%d -> %s" % [max_tok, max_wind, int(GameData.cfg_get("max_attackers")),
			"PASS" if max_tok <= int(GameData.cfg_get("max_attackers")) and max_wind <= int(GameData.cfg_get("max_attackers")) else "FAIL"])
	_finish()


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _finish() -> void:
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	print("HORDECHECK_DONE")
	get_tree().quit()
