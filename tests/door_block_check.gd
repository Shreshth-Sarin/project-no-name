extends Node
# Door / boss-court check (Dec 14). L02 Pier 52:
#  1. walk into area C's spawn doorway (DOOR_04) for 2 s: you must stay in the alley, on the floor
#  2. a goon shoved out through a doorway into the void is put back inside the area
#  3. the boss's last mark ends the level even with his crew still standing
# Lines start with DOORCHECK; problems with DOORCHECK FAIL.
# Run: godot --path . res://tests/door_block_check.tscn

var main
var fails := 0
var log_lines := PackedStringArray()


func _log(t: String) -> void:
	print(t)
	log_lines.append(t)


func _ready() -> void:
	var saved_world: Dictionary = GameData.save["world"].duplicate(true)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(0.5)
	await _door_test()
	await _boss_test()
	GameData.save["world"] = saved_world
	GameData.write_save()
	_log("DOORCHECK_DONE fails=%d" % fails)
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	var f := FileAccess.open("res://tests/_out/door_block_check.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(log_lines))
		f.close()
	get_tree().quit(1 if fails > 0 else 0)


func _fail(msg: String) -> void:
	fails += 1
	_log("DOORCHECK FAIL " + msg)


func _door_test() -> void:
	main.start_level("usa", 2, 2)                       # checkpoint at area C
	await _wait(1.5)
	var lvl = main.content
	var p = lvl.player
	_log("DOORCHECK blockers=%d" % lvl.get_node("DoorBlockers").get_child_count())
	p.global_position = Vector3(2.7, 0.1, -39.0)       # area C, next to DOOR_04 (x = 2, opens toward +x)
	p.set_facing(PI / 2.0)                             # face -x: straight into the doorway
	Input.action_press("move_forward")
	var min_x := 99.0
	var min_y := 99.0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 2500:
		min_x = minf(min_x, p.global_position.x)
		min_y = minf(min_y, p.global_position.y)
		if Fight.combat:
			Fight.combat.hp = 100.0
		await _wait(0.05)
	Input.action_release("move_forward")
	_log("DOORCHECK walk into DOOR_04: min x=%.2f min y=%.2f" % [min_x, min_y])
	if min_x < 1.95 or min_y < -0.5:
		_fail("player got into the doorway (x %.2f, y %.2f)" % [min_x, min_y])
	# a goon pushed out through the doorway into the void
	var ar: Dictionary = lvl._areas[2]
	var e = null
	t0 = Time.get_ticks_msec()
	while e == null and Time.get_ticks_msec() - t0 < 6000:
		for x in ar.enemies:
			if is_instance_valid(x) and x.state != "dead" and x.state != "cs":
				e = x
				break
		await _wait(0.1)
	if e == null:
		_fail("no goon spawned in area C")
		return
	var shown := 0
	var total := 0
	for x in Fight.enemies:
		if is_instance_valid(x) and x.body and "kit" in x.body:
			total += 1
			if x.body.kit.visible:
				shown += 1
	_log("DOORCHECK goons with atlas shown %d/%d" % [shown, total])
	if total > 0 and shown < total:
		_fail("goon still hidden waiting for its atlas")
	e.global_position = Vector3(-1.5, 0.0, -39.0)     # 3.5 m behind the wall: outside the level
	await _wait(0.3)
	var gp: Vector3 = e.global_position
	_log("DOORCHECK goon outside -> %s inside=%s" % [gp, ar.rect.grow(0.2).has_point(Vector2(gp.x, gp.z))])
	if not ar.rect.grow(0.2).has_point(Vector2(gp.x, gp.z)):
		_fail("goon left outside the level at %s" % gp)


func _boss_test() -> void:
	main.start_level("usa", 2, 3)                       # boss checkpoint
	await _wait(1.5)
	var lvl = main.content
	var p = lvl.player
	var ar: Dictionary = lvl._areas[3]
	var c: Vector2 = ar.rect.get_center()
	p.global_position = Vector3(c.x, 0.1, ar.rect.end.y - 3.0)
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 6000 and (not ar.started or ar.queue.size() > 0):
		if Fight.combat:
			Fight.combat.hp = 100.0
		await _wait(0.1)
	await _wait(1.5)
	var crew := 0
	for x in ar.enemies:
		if is_instance_valid(x) and not x.is_boss and x.state != "dead":
			crew += 1
	_log("DOORCHECK court started=%s crew up=%d queue=%d" % [ar.started, crew, ar.queue.size()])
	var boss = lvl._boss
	boss.kill(Vector3.FORWARD, 4.0)                     # the last mark (Enemy finisher path ends in kill())
	t0 = Time.get_ticks_msec()
	while main.where == "level" and Time.get_ticks_msec() - t0 < 8000:
		if Fight.combat:
			Fight.combat.hp = 100.0
		await _wait(0.1)
	_log("DOORCHECK after boss down: cleared=%s over=%s where=%s" % [ar.cleared, lvl._over if is_instance_valid(lvl) else "freed", main.where])
	if not ar.cleared:
		_fail("court not cleared after the boss died (crew up %d)" % crew)
	if main.menus:
		main.menus.close()
	get_tree().paused = false


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout
