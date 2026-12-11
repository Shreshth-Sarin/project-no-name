extends Node
# Boss check (Dec 6) in USA L01: Lil' Ronnie spawns through the level's own boss code with his model, his items come
# off on the fly_off events (EnemyDefs.BOSSES), and the last finisher puts him down.
# Screenshots + log in res://tests/_out/boss/ (log.txt). Run: run_project(scene = "res://tests/boss_check.tscn").

const OUT := "res://tests/_out/boss/"
var log_lines: Array[String] = []


func _log(s: String) -> void:
	print("BOSSCHECK " + s)
	log_lines.append(s)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	main.start_level("usa", 1)
	await _wait(2.0)
	var lvl = main.content
	for a in lvl._areas:                     # no waves: this test drives everything by hand
		a.started = true
	Fight.mode = "practice"                  # the boss can't hurt the player during the check
	var p = lvl.player
	p.global_position = Vector3(6, 0, -47.6)
	p.set_facing(0.0)
	lvl._spawn(lvl._areas[lvl._areas.size() - 1], "BOSS")
	var boss = lvl._boss
	boss.global_position = Vector3(6, 0, -50.0)
	boss.next_atk_t = Fight.now + 600000.0   # stand still for the pictures
	await _wait(0.8)
	var bb = boss.boss_body
	_log("model=%s body=%s worn=%s visible_tris=%d marks=%d hp=%.0f" % [boss.def.get("model", "none"), bb != null, bb.worn if bb else [], bb.visible_tris() if bb else -1, boss.marks, boss.hp_max])
	if bb == null:
		_finish()
		return
	await _hold(boss, p, "1_dressed")
	boss.hp = boss.hp_max * 0.55
	boss._fly_off_check("hp")
	await _wait(0.25)
	_shot("2_visor_flying")
	await _hold(boss, p, "2_visor_off")
	_log("after hp event worn=%s loose=%d" % [bb.worn, bb.loose.size()])
	boss.break_enemy()
	await _wait(0.25)
	_shot("3_megaphone_flying")
	await _hold(boss, p, "3_megaphone_off")
	_log("after break worn=%s state=%s" % [bb.worn, boss.state])
	boss.do_finisher()
	await _wait(2.6)
	boss.next_atk_t = Fight.now + 600000.0
	await _hold(boss, p, "4_after_mark_1")
	_log("after finisher 1 worn=%s marks=%d state=%s" % [bb.worn, boss.marks, boss.state])
	boss.break_enemy()
	boss.do_finisher()
	await _wait(0.3)
	_shot("5_jacket_flying")
	await _wait(2.6)
	boss.next_atk_t = Fight.now + 600000.0
	await _hold(boss, p, "5_after_mark_2")
	_log("after finisher 2 worn=%s marks=%d visible_tris=%d" % [bb.worn, boss.marks, bb.visible_tris()])
	boss.break_enemy()
	boss.do_finisher()
	await _wait(1.2)
	_shot("6_down")
	_log("after finisher 3 state=%s marks=%d loose=%d" % [boss.state, boss.marks, bb.loose.size()])
	_finish()


## Put the boss back in front of the player, wait for him to stand, take the picture.
@warning_ignore("shadowed_variable_base_class")
func _hold(boss, p, name: String) -> void:
	for i in 12:
		if boss.state in ["stalk", "windup", "strike", "recover"]:
			break
		await _wait(0.3)
	p.global_position = Vector3(6, 0, -47.6)
	p.set_facing(0.0)
	boss.global_position = Vector3(6, 0, -50.0)
	boss.vel = Vector3.ZERO
	boss.kv = Vector3.ZERO
	await _wait(0.5)
	_shot(name)


func _finish() -> void:
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	f.close()
	print("BOSSCHECK_DONE")
	await _wait(6.0)                         # stay open long enough for get_debug_output to read the log
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(n: String) -> void:
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
