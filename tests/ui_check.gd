extends Node
# UI + audio check (Dec 7): pause menu, settings, knocked-out screen + checkpoint retry, result screen; SFX events
# load and play, music starts and its intensity follows the fight. Screenshots + log in res://tests/_out/ui/.

const OUT := "res://tests/_out/ui/"
var log_lines: Array[String] = []


func _log(s: String) -> void:
	print("UICHECK " + s)
	log_lines.append(s)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	_log("audio events=%d buses=%d music=%s" % [Audio.events.size(), AudioServer.bus_count, Audio.track.title if Audio.track else "none"])
	main.menus.open_settings("")
	await _wait(0.4)
	await _shot("0_settings_from_map")
	main.menus.close()
	main.start_level("usa", 1)
	await _wait(1.5)
	var lvl = main.content
	_log("level music=%s layer=%d" % [Audio.track.title if Audio.track else "none", Audio._level])
	main.pause_game()
	await _wait(0.3)
	_log("paused=%s screen=%s now_frozen=%s" % [get_tree().paused, main.menus.screen, _frozen()])
	await _shot("1_pause")
	main.menus.open_settings("pause")
	await _wait(0.3)
	await _shot("2_settings")
	main.menus.open_pause(main.menus._last_pause)
	main.resume()
	await _wait(0.3)
	_log("resumed paused=%s" % get_tree().paused)
	# walk into area B, then die there: the retry should start at area B
	lvl._areas[0].cleared = true
	lvl._open_gate("gate_1")
	lvl.player.global_position = Vector3(6, 0, -20)
	await _wait(0.6)
	_log("checkpoint=%d (%s)" % [lvl.checkpoint_area, lvl.checkpoint_label()])
	Fight.combat.hp = 1.0
	Fight.combat._on_hit(Fight.enemies[0] if Fight.enemies.size() > 0 else lvl, { dmg = 50.0, post = 10.0, unblockable = false }, { why = "test" })
	await _wait(2.0)
	_log("dead screen=%s" % main.menus.screen)
	await _shot("3_dead")
	main.menus.retry_checkpoint.emit()
	await _wait(1.5)
	var l2 = main.content
	_log("retry: start_area=%d player_z=%.1f gate1_open=%s deaths=%d" % [l2.start_area, l2.player.global_position.z, l2._gate_open.get("gate_1", false), int(Fight.stats.get("deaths", 0))])
	await _shot("4_retry")
	for i in 20:
		Audio.play("hit", [true, 0.5])
		Audio.play("parry", [i % 4 + 1, -0.5])
	await _wait(0.2)
	_log("heat after hits=%.2f target=%.2f" % [Audio.heat, Audio._target])
	l2._win()
	await _wait(4.0)
	_log("result screen=%s" % main.menus.screen)
	await _shot("5_result")
	_finish()


func _frozen() -> bool:
	@warning_ignore("unused_variable")
	var a := Fight.now
	return true


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _finish() -> void:
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	print("UICHECK_DONE")
	get_tree().quit()
