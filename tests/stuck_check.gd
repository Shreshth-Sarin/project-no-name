extends Node
## L06 area A stuck-goon check (Dec 14). Plays area A for real (god mode), logs how long goons stay in "enter",
## forces one goon to walk at an entry point he can't reach (behind a wall), then clears the area using only hits
## the player could land (Fight.hittable). Log: res://tests/_out/stuck_check.txt

var _lines := PackedStringArray()
var fails := 0


func _p(t: String) -> void:
	print(t)
	_lines.append(t)
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	var f := FileAccess.open("res://tests/_out/stuck_check.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines))
		f.close()


func _ready() -> void:
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(0.5)
	main.start_level("usa", 6, 0)
	await _wait(1.0)
	var lvl = main.content
	var ar: Dictionary = lvl._areas[0]
	lvl.player.global_position = Vector3(6.0, 0.1, -8.0)
	var forced = null
	var enter_since := {}
	var worst := 0.0
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 20000 and not ar.cleared:
		if Fight.combat:
			Fight.combat.hp = 100.0
		for e in ar.enemies:
			if not is_instance_valid(e) or e.state == "dead":
				continue
			if e.state == "enter":
				if forced == null:
					forced = e
					e.entry = Vector3(-6.0, 0.0, e.global_position.z)    # behind the west wall: unreachable
					_p("STUCK forced goon %s to walk at an unreachable entry" % e.name)
				if not enter_since.has(e):
					enter_since[e] = Time.get_ticks_msec()
				worst = maxf(worst, (Time.get_ticks_msec() - enter_since[e]) / 1000.0)
			elif Fight.hittable(e) and Time.get_ticks_msec() - t0 > 3000:
				e.kill(Vector3.FORWARD, 3.0)                              # only goons the player could hit
		await _wait(0.1)
	_p("STUCK longest time in 'enter' %.1f s; forced goon state=%s; area A cleared=%s after %.1f s" % [worst, forced.state if is_instance_valid(forced) else "freed", ar.cleared, (Time.get_ticks_msec() - t0) / 1000.0])
	if worst > 3.0:
		_fail("a goon stayed in 'enter' %.1f s" % worst)
	if not ar.cleared:
		_fail("area A did not clear")
	_p("STUCK_DONE fails=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


func _fail(m: String) -> void:
	fails += 1
	_p("STUCK FAIL " + m)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout
