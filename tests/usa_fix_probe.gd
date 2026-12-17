extends Node
## Dec 16 fixes check (needs a renderer). Output: res://tests/_out/usa_fix/ (png + log.txt).
##  1. every spawn-door leaf of L01-L07: does its open arc hit anything (level_alley._door_swing)? L05's area-B door.
##  2. L06 stairs: the camera's slope pitch going up and down the flights, in flick mode.
##  3. L07 boss court: rope pens at the sides, open lawn; the crew must reach you.
## Args after "--": level numbers to limit it.
const OUT := "res://tests/_out/usa_fix/"
var _lines := PackedStringArray()
var main
var fails := 0


func _p(s: String) -> void:
	print("USAFIX ", s)
	_lines.append(s)
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines))


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(960, 540)
	var levels := []
	for a in OS.get_cmdline_user_args():
		if a.is_valid_int():
			levels.append(int(a))
	if levels.is_empty():
		levels = [1, 2, 3, 4, 5, 6, 7]
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(0.5)
	for n in levels:
		main.start_level("usa", n)
		await _wait(1.0)
		var lvl = main.content
		Fight.cinematic = true
		_doors(lvl, n)
		if n in [2, 4]:
			await _blocked_doors(lvl, n)
		if n == 5:
			await _l05(lvl)
		elif n == 6:
			await _l06(lvl)
		elif n == 7:
			await _l07(lvl)
		Fight.cinematic = false
	_p("USAFIX_DONE fails=%d" % fails)
	get_tree().quit()


func _doors(lvl, n: int) -> void:
	for d in lvl._doors:
		var dir: float = lvl._door_swing(d)
		_p("L%02d door %s at %s opens %s" % [n, d.name, d.global_position, "OUT" if dir < 0.0 else "IN (arc blocked by %s)" % d.get_meta(&"swing_blocker", "?")])


## Look at each door whose outward arc was blocked, from 3.5 m in front of it, opened.
func _blocked_doors(lvl, n: int) -> void:
	var p = lvl.player
	p.free_look = true
	for d in lvl._doors:
		if float(d.get_meta(&"swing", -1.0)) < 0.0:
			continue
		var hinge: Vector3 = d.global_position
		var mid: Vector3 = hinge + d.global_basis.x * 0.6            # middle of the closed leaf, across the doorway
		var out: Vector3 = (d.global_basis * Basis(Vector3.UP, -1.5)).x   # the outward-open leaf points at the street
		out.y = 0.0
		out = out.normalized()
		var eye := mid + out * 3.5
		await _view(p, ["L%02d_%s_open_in" % [n, d.name], Vector3(eye.x, 0.05, eye.z), rad_to_deg(atan2(out.x, out.z)), -0.05])
		lvl._swing_door(hinge)
		await _wait(0.35)
		_shot("L%02d_%s_open_in_swung" % [n, d.name])
		_p("  %s rot %.0f blocker %s" % [d.name, rad_to_deg(d.rotation.y), d.get_meta(&"swing_blocker", "?")])


func _l05(lvl) -> void:
	# a free camera in the level's own world (the player would be put back behind the closed area gate)
	var cam := Camera3D.new()
	lvl.add_child(cam)
	cam.fov = 70.0
	cam.global_position = Vector3(5.2, 1.7, -20.6)
	cam.look_at(Vector3(9.6, 0.9, -24.0), Vector3.UP)
	cam.current = true
	await _wait(0.5)
	_shot("L05_B_door_closed")
	lvl._swing_door(Vector3(10, 0, -23))
	for k in 20:
		cam.current = true
		await get_tree().process_frame
	_shot("L05_B_door_open")
	cam.queue_free()
	await _wait(0.2)


func _l06(lvl) -> void:
	var p = lvl.player
	p.free_look = false
	Fight.cinematic = false
	Fight.mode = "practice"
	var cases := [
		["L06_up_low", Vector3(4.0, 0.6, -17.0), 0.0],
		["L06_up_mid", Vector3(4.0, 4.6, -22.5), 0.0],
		["L06_up_top", Vector3(4.0, 10.0, -29.5), 0.0],
		["L06_down_mid", Vector3(4.0, 4.6, -22.5), 180.0],
		["L06_across_mid", Vector3(4.0, 4.6, -22.5), 90.0],
		["L06_roof_flat", Vector3(4.0, 12.1, -36.0), 0.0],
	]
	for c in cases:
		p.global_position = c[1]
		p.set_facing(deg_to_rad(c[2]))
		await _wait(1.2)
		var exp_s := 0.0
		if c[0].contains("up_"):
			exp_s = 0.64
		elif c[0].contains("down_"):
			exp_s = -0.64
		var ok := absf(p.slope - exp_s) < 0.12
		if not ok:
			fails += 1
		_p("%s pos %s slope %.2f (want %.2f) pitch %.2f %s" % [c[0], p.global_position, p.slope, exp_s, p.pitch,
			"ok" if ok else "FAIL"])
		_shot(c[0])
	Fight.mode = "story"
	Fight.cinematic = true


func _l07(lvl) -> void:
	var p = lvl.player
	p.free_look = true
	await _view(p, ["L07_court_gate", Vector3(4.0, 0.05, -45.2), 0.0, -0.05])
	await _view(p, ["L07_court_left", Vector3(4.0, 0.05, -45.2), 40.0, -0.1])
	await _view(p, ["L07_court_right", Vector3(4.0, 0.05, -45.2), -40.0, -0.1])
	await _view(p, ["L07_court_back", Vector3(4.0, 0.05, -60.0), 180.0, -0.1])
	# the court for real: areas A-C counted as cleared, step in, the crew walks out
	for i in lvl._areas.size() - 1:
		lvl._areas[i].started = true
		lvl._areas[i].cleared = true
	Fight.mode = "practice"
	Fight.cinematic = false
	p.free_look = false
	p.global_position = Vector3(4.0, 0.05, -47.5)
	p.set_facing(0.0)
	var reached := {}
	var t := 0.0
	while t < 14.0:
		await _wait(0.5)
		t += 0.5
		p.global_position = Vector3(4.0, p.global_position.y, -47.5)   # stand still, take no damage (practice)
		for e in Fight.enemies:
			if is_instance_valid(e) and e.state != "dead" and Vector2(e.global_position.x - 4.0, e.global_position.z + 47.5).length() < 2.6:
				if not reached.has(e):
					reached[e] = t
	var n := 0
	for e in Fight.enemies:
		if is_instance_valid(e):
			n += 1
			_p("L07 enemy %s %s at %s state %s reached you %s" % [e.name, "BOSS" if e.is_boss else "", e.global_position,
				e.state, ("at %.1f s" % reached[e]) if reached.has(e) else "NO"])
	if reached.size() < mini(n, 3):
		fails += 1
		_p("L07 FAIL only %d of %d reached the player" % [reached.size(), n])
	Fight.cinematic = true
	await _view(p, ["L07_court_fight", Vector3(4.0, 0.05, -47.5), 0.0, -0.05])
	Fight.mode = "story"


func _view(p, v: Array) -> void:
	p.global_position = v[1]
	p.set_facing(deg_to_rad(v[2]))
	p.pitch = v[3]
	await _wait(0.8)
	_shot(v[0])


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(nm: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + nm + ".png")
	_p("SHOT " + nm)
