extends Node
# USA campaign check (Dec 11): loads main.tscn, starts each level L02-L07 (or the ones given after "--": e.g.
# `-- 3 6`), and plays it through by teleporting: walk into each area, kill what spawns, on to the next gate, then the
# boss court until the win. Along the way it probes the level's hazard (thrown goon into water / over a ledge /
# into a live fence, the train / car runs) and floor heights (L06 roofs). Lines start with USACHECK; problems with
# USACHECK FAIL. Screenshots (when a renderer is available) in res://tests/_out/usa/.
# Run headless: godot --headless --path . res://tests/usa_campaign_check.tscn -- 2 3

const OUT := "res://tests/_out/usa/"
var main
var fails := 0
var shots := true
var _lines := PackedStringArray()


func _p(a = "", b = "", c = "") -> void:
	var t := str(a) + str(b) + str(c)
	print(t)
	_lines.append(t)
	var f := FileAccess.open("res://tests/_out/usa_check_67.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines))
		f.close()


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	shots = DisplayServer.get_name() != "headless"
	var saved_world: Dictionary = GameData.save["world"].duplicate(true)
	var levels := []
	for a in OS.get_cmdline_user_args():
		if a.is_valid_int():
			levels.append(int(a))
	if levels.is_empty():
		levels = [6, 7]
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(0.5)
	for n in levels:
		await _play(n)
	GameData.save["world"] = saved_world
	GameData.write_save()
	_p("USACHECK_DONE fails=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


func _fail(msg: String) -> void:
	fails += 1
	_p("USACHECK FAIL ", msg)


func _play(n: int) -> void:
	main.start_level("usa", n)
	await _wait(1.2)
	var lvl = main.content
	if lvl == null or not ("_areas" in lvl):
		_fail("L%02d did not load" % n)
		return
	_p("USACHECK L%02d %s geometry=%d scenes=%d boxes=%d hazards=%d areas=%d boss=%s waiting=%s" % [n, lvl.title,
		lvl.get_node("Geometry").get_child_count(), lvl.get_node("Scenes").get_child_count(), Fight.boxes.size(),
		Fight.hazards.size(), lvl._areas.size(), lvl._boss.def.get("model", "?").get_file() if is_instance_valid(lvl._boss) else "none",
		lvl._boss_waiting])
	if lvl._areas.size() != 4:
		_fail("L%02d areas %d" % [n, lvl._areas.size()])
	var p = lvl.player
	var g0: float = Fight.ground_at(p.global_position.x, p.global_position.z, 0.0)
	_p("USACHECK L%02d spawn ground=%.2f player y=%.2f" % [n, g0, p.global_position.y])
	_shot("L%02d_0_start" % n)
	for i in lvl._areas.size():
		var ar: Dictionary = lvl._areas[i]
		var c: Vector2 = ar.rect.get_center()
		var at := Vector3(c.x, float(ar.floor) + 0.1, c.y)
		for h in Fight.hazards:                            # not on the tracks / in the car lane
			if String(h.kind) in ["train", "car"] or String(h.kind).begins_with("water"):
				pass
		if n == 5:
			at.z += 4.0
		if ar.boss:
			at = Vector3(c.x, float(ar.floor) + 0.1, ar.rect.end.y - 3.0)
		p.global_position = at
		p.velocity = Vector3.ZERO
		var t0 := Time.get_ticks_msec()
		while not ar.started and Time.get_ticks_msec() - t0 < 4000:
			await _wait(0.1)
		if not ar.started:
			_fail("L%02d area %s did not start (player at %s, floor %.1f)" % [n, ar.name, p.global_position, ar.floor])
			return
		await _wait(1.5)
		_shot("L%02d_%d_%s" % [n, i + 1, String(ar.name).to_lower()])
		await _probe(n, lvl, i)
		# clear the area: kill everything that spawns until the queue is empty
		t0 = Time.get_ticks_msec()
		var killed := 0
		var max_air := 0.0
		while not ar.cleared and Time.get_ticks_msec() - t0 < 45000:
			for e in Fight.enemies.duplicate():
				if not is_instance_valid(e) or e.state == "dead":
					continue
				max_air = maxf(max_air, absf(e.global_position.y - float(ar.floor)))
				if e.state == "cs" and not e.is_boss:
					continue                               # an ambusher still on his perch
				if e.is_boss:
					e.marks = 1
				e.kill(Vector3.FORWARD, 4.0)
				killed += 1
			p.global_position = at
			if Fight.combat:
				Fight.combat.hp = 100.0                   # the probes run trains and cars past you: stay alive
			await _wait(0.25)
		_p("USACHECK L%02d %s cleared=%s killed=%d enemy floor offset max=%.2f" % [n, ar.name, ar.cleared, killed, max_air])
		if not ar.cleared:
			_fail("L%02d area %s not cleared (queue %d, enemies %s)" % [n, ar.name, ar.queue.size(),
				ar.enemies.map(func(e): return [e.state, e.is_boss, e.global_position, e in Fight.enemies] if is_instance_valid(e) else "freed")])
			return
		await _wait(0.6)
	await _wait(4.5)
	_p("USACHECK L%02d won: beaten=%d where=%s" % [n, GameData.beaten("usa"), main.where])
	if main.where != "level" and main.where != "map":
		_fail("L%02d after win where=%s" % [n, main.where])
	main.menus.close()
	get_tree().paused = false


## Hazard probes per level, run once the area has started.
func _probe(n: int, lvl, i: int) -> void:
	var ar: Dictionary = lvl._areas[i]
	var g = null
	if n in [2, 6]:
		g = await _goon(lvl, ar)
	match n:
		2:
			if i == 2:                                     # pier walkway: water to the east
				await _throw_at_kind(lvl, ar, "water", g)
		3:
			if i == 1:
				# the car runs while area B is live: wait for one run, it must kill a goon standing in its lane
				var car: Dictionary = lvl.hazards._car
				if car.is_empty():
					_fail("L03 no car")
				else:
					var v = await _goon(lvl, ar)
					if v:
						v.global_position = car.a + car.dir * 6.0
						v.ground = 0.0
						v.set_state("stalk")
					car.t = car.period - 0.2
					await _wait(2.0)
					_p("USACHECK L03 car phase=%s goon state=%s" % [car.phase, v.state if v else "-"])
					if v and v.state != "dead":
						_fail("L03 car did not hit the goon")
			if i == 3:
				var b = lvl._boss
				await _wait(0.5)
				var on: bool = lvl.hazards._blackout.get("on", false)
				_p("USACHECK L03 blackout on=%s boss feint=%.2f" % [on, float(b.def.get("feint", 0.0))])
				if not on:
					_fail("L03 blackout did not trip")
				for k in 3:
					lvl.hazards._breaker_hit()
				_p("USACHECK L03 after 3 breaker hits on=%s" % lvl.hazards._blackout.on)
		5:
			if i >= 2:
				var tr: Dictionary = {}
				for t in lvl.hazards._trains:
					if String(t.area) == String(ar.name).right(1):
						tr = t
				if tr.is_empty():
					_fail("L05 no train for %s" % ar.name)
				else:
					var v = await _goon(lvl, ar)
					if v:
						v.global_position = Vector3(4.0, 0.0, tr.a.z)
						v.set_state("stalk")
					_p("USACHECK   train before: t=%.2f run=%.2f period=%.1f" % [tr.t, tr.run, tr.period])
					tr.t = tr.period - tr.bell - 0.1
					var tt := Time.get_ticks_msec()
					while tr.run < 0.8 and Time.get_ticks_msec() - tt < 6000:
						if v and v.state != "dead":
							v.global_position = Vector3(4.0, 0.0, tr.a.z)
						await get_tree().process_frame
					await _wait(0.6)
					_shot("L05_train_%s" % ar.name)
					_p("USACHECK L05 train %s run=%.2f arms=%d lamps=%d goon=%s" % [tr.name, tr.run, tr.arms.size(), tr.lamps.size(), v.state if v else "-"])
					if v and v.state != "dead":
						_fail("L05 train did not hit the goon")
		6:
			if i == 1:
				# walk up the stair climb: from the foot of the stairs, hold forward for 6 s
				var p = lvl.player
				p.global_position = Vector3(3.0, 0.1, -15.0)
				p.set_facing(0.0)
				Input.action_press("move_forward")
				var top := 0.0
				var t1 := Time.get_ticks_msec()
				while Time.get_ticks_msec() - t1 < 7000:
					top = maxf(top, p.global_position.y)
					await get_tree().process_frame
				Input.action_release("move_forward")
				_p("USACHECK L06 stair climb: reached y=%.2f at %s" % [top, p.global_position])
				_shot("L06_stairs")
				if top < 11.5:
					_fail("L06 stairs: player only got to y %.2f" % top)
			if i == 2:
				var y := Fight.ground_at(4.0, -40.0, 12.0)
				_p("USACHECK L06 roof ground=%.2f" % y)
				if absf(y - 12.0) > 0.3:
					_fail("L06 roof ground %.2f" % y)
				await _throw_at_kind(lvl, ar, "ledge", g)
			if i == 3:
				await _throw_at_kind(lvl, ar, "elec", g)
				# smash a fence box: its fence goes dead
				var f: Dictionary = lvl.hazards._fences[0] if not lvl.hazards._fences.is_empty() else {}
				for b in Fight.breakables.duplicate():
					if is_instance_valid(b) and String(b.name).contains("elec_box") and not b.broken:
						b.smash(Vector3.FORWARD)
						break
				_p("USACHECK L06 fences off=%s" % [lvl.hazards._fences.map(func(x): return x.hz.off)])


func _goon(lvl, ar: Dictionary):
	var t0 := Time.get_ticks_msec()
	while Time.get_ticks_msec() - t0 < 6000:
		for e in Fight.enemies:
			if is_instance_valid(e) and not e.is_boss and e.state in ["approach", "stalk", "enter", "stagger", "recover", "windup"]:
				return e
		await get_tree().process_frame
	return null


func _throw_at_kind(lvl, ar: Dictionary, kind: String, g) -> void:
	if g == null:
		_fail("L%02d no goon to throw at %s" % [lvl.level_number, kind])
		return
	var hz: Dictionary = {}
	var best := 1e9
	for h in Fight.hazards:
		if String(h.kind).begins_with(kind) and not h.get("off", false):
			var c: Vector3 = (h.aabb as AABB).get_center()
			var d: float = Vector2(c.x - g.global_position.x, c.z - g.global_position.z).length()
			if d < best:
				best = d
				hz = h
	if hz.is_empty():
		_fail("L%02d no %s hazard" % [lvl.level_number, kind])
		return
	var aim := Vector3.ZERO
	var from := Vector3.ZERO
	# stand him 2.5 m from it, on this floor, in the open, and throw him at it
	for h in Fight.hazards:
		if not String(h.kind).begins_with(kind) or h.get("off", false):
			continue
		var c2: Vector3 = (h.aabb as AABB).get_center()
		aim = Vector3(c2.x, float(ar.floor), c2.z)
		from = aim + (Vector3(ar.rect.get_center().x, float(ar.floor), ar.rect.get_center().y) - aim).normalized() * 2.5
		if Fight.collide(from, 0.5, float(ar.floor)).distance_to(from) < 0.001:
			hz = h
			break
	g.ground = float(ar.floor)
	g.global_position = Vector3(from.x, float(ar.floor), from.z)
	var dir: Vector3 = (aim - from)
	dir.y = 0.0
	g.throw_by_player(dir.normalized())
	_p("USACHECK   throw from %s at %s hz=%s state=%s" % [g.global_position, aim, hz.aabb, g.state])
	for k in 10:
		await _wait(0.1)
		_p("USACHECK     t=%d pos=%s y=%.2f state=%s hp=%.1f" % [k, g.global_position, g.y, g.state, g.hp])
	await _wait(1.5)
	_p("USACHECK L%02d throw into %s: state=%s sink=%s ledge=%s y=%.2f ground=%.2f" % [lvl.level_number, kind, g.state,
		g._sink, g._over_ledge, g.y, g.ground])
	if g.state != "dead":
		_fail("L%02d thrown goon survived the %s" % [lvl.level_number, kind])
	if kind == "ledge" and g.y > -6.0:
		_fail("L06 ledge: body did not fall off the roof (y %.2f)" % g.y)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(nm: String) -> void:
	if shots:
		get_viewport().get_texture().get_image().save_png(OUT + nm + ".png")
