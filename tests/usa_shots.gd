extends Node
# Screenshots of the USA levels (Dec 11): each level's areas from the player's eyes, the boss waiting in his court.
# Needs a renderer (not --headless). Output: res://tests/_out/usa_shots/. Args after "--": level numbers.
const OUT := "res://tests/_out/usa_shots/"
var main


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(960, 540)
	var levels := []
	for a in OS.get_cmdline_user_args():
		if a.is_valid_int():
			levels.append(int(a))
	if levels.is_empty():
		levels = [2, 3, 4, 5, 6, 7]
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(0.5)
	for n in levels:
		main.start_level("usa", n)
		await _wait(1.0)
		var lvl = main.content
		var p = lvl.player
		Fight.cinematic = true                         # nobody moves: the waves don't start while we look around
		for i in lvl._areas.size():
			var ar: Dictionary = lvl._areas[i]
			var g: Dictionary = lvl.L.markers.get("GATE_%d" % i, {}) if i > 0 else lvl.L.markers.SPAWN_player
			var at: Vector3 = lvl._v(g.pos) + (Vector3(0, 0, -1.0) if i > 0 else Vector3.ZERO)
			at.y = maxf(at.y, float(ar.floor))
			p.global_position = at + Vector3.UP * 0.05
			var c: Vector2 = ar.rect.get_center()
			var to := Vector3(c.x, 0, c.y) - Vector3(at.x, 0, at.z)
			p.set_facing(atan2(-to.x, -to.z))
			p.free_look = true
			await _wait(0.9)
			_shot("L%02d_%d_%s" % [n, i, String(ar.name).right(1)])
		if is_instance_valid(lvl._boss):
			var b: Vector3 = lvl._boss.global_position
			var fwd := Vector3(sin(lvl._boss.yaw), 0, cos(lvl._boss.yaw))
			p.global_position = b + fwd * 3.2 + Vector3.UP * 0.05
			p.set_facing(atan2(fwd.x, fwd.z))
			await _wait(0.9)
			_shot("L%02d_boss" % n)
		Fight.cinematic = false
	print("SHOTS_DONE")
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(nm: String) -> void:
	get_viewport().get_texture().get_image().save_png(OUT + nm + ".png")
	print("SHOT ", nm)
