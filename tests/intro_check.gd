extends Node
# Boss intro check (Dec 7): Ronnie gives his speech on the car to his crew; walking into the court plays the intro
# (notice + HUH?!, crew turns, jump, battle stance, camera back) and hands everyone to the AI.
# Frames (every 6 rendered frames of the cutscene) + log in res://tests/_out/intro/.

const OUT := "res://tests/_out/intro/"
var log_lines: Array[String] = []


func _log(s: String) -> void:
	print("INTRO " + s)
	log_lines.append(s)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(20)
	main.start_level("usa", 1)
	await _frames(20)
	var lvl = main.content
	Fight.mode = "practice"
	for i in 3:
		lvl._areas[i].started = true
		lvl._areas[i].cleared = true
	lvl._open_gate("gate_1", true)
	lvl._open_gate("gate_2", true)
	var p = lvl.player
	p.global_position = Vector3(7.0, 0, -41.0)
	var tb: Vector3 = lvl._boss.global_position - p.global_position
	p.set_facing(atan2(-tb.x, -tb.z))
	await _frames(12)
	_log("before: boss state=%s y=%.2f crew=%s intro=%s" % [lvl._boss.state, lvl._boss.y, lvl._crew.map(func(g): return g.state), lvl._intro != null])
	await _shot("0_speech_through_fence")
	lvl._open_gate("gate_3", true)
	p.global_position = Vector3(7.0, 0, -46.6)
	await _frames(4)
	var n := 1
	var safety := 0
	while (Fight.cinematic or n == 1) and safety < 400:
		await _frames(6)
		await _shot("%02d_intro" % n)
		n += 1
		safety += 1
	await _frames(10)
	await _shot("%02d_fight" % n)
	_log("after: cinematic=%s boss state=%s pos=%s crew=%s gate3_open=%s music_boss=%s area_enemies=%d" % [Fight.cinematic, lvl._boss.state,
			lvl._boss.global_position, lvl._crew.map(func(g): return g.state), lvl._gate_open.get("gate_3", false), Audio._in_boss, lvl._areas[3].enemies.size()])
	_finish()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + nm + ".png")


func _finish() -> void:
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	print("INTRO_DONE")
	get_tree().quit()
