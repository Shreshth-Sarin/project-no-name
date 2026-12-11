extends Node
# Gameloop check (Dec 5) in USA L01: lights per area, punching a crate open, enemy drops + pickups, stims,
# the parry-kill camera next to a wall, and a boss that stays down after its last mark.
# Screenshots + log in res://tests/_out/loot/ (log.txt). Run: run_project(scene = "res://tests/loot_check.tscn").

const OUT := "res://tests/_out/loot/"
var main
var lvl
var log_lines: Array[String] = []


func _log(s: String) -> void:
	print("LOOTCHECK " + s)
	log_lines.append(s)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var cash0 := int(GameData.save.get("cash", 0))
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	main.start_level("usa", 1)
	await _wait(2.0)
	lvl = main.content
	for a in lvl._areas:                     # no waves: this test drives everything by hand
		a.started = true
	var c = Fight.combat
	_log("omni=%d spot=%d breakables=%d flickers=%d flicker_surfs=%s stims=%s loot_items=%d" % [
		lvl.find_children("*", "OmniLight3D", true, false).size(), lvl.find_children("*", "SpotLight3D", true, false).size(),
		@warning_ignore("confusable_local_declaration")
		Fight.breakables.size(), lvl._flickers.size(), lvl._flickers.map(func(f): return f.surf), c.stims, lvl._loot.items.size()])
	var p = lvl.player
	# lighting tour (only area A can start; the rest stay empty)
	var spots := [[Vector3(4, 0, -1.8), 0.0, "1_A_start"], [Vector3(2.0, 0, -18.5), 0.0, "2_B"], [Vector3(7, 0, -31.5), 0.0, "3_C"],
		[Vector3(6, 0, -44.0), 0.0, "4_D_court"], [Vector3(6, 0, -58.0), PI, "5_D_back"]]
	for s in spots:
		p.global_position = s[0]
		p.set_facing(s[1])
		await _wait(0.6)
		_shot(s[2])
	# crate: walk up to the one at (0.7, -4.4) and hook it twice
	var crate = null
	for b in Fight.breakables:
		if b.global_position.distance_to(Vector3(0.7, 0, -4.4)) < 0.3:
			crate = b
	p.global_position = Vector3(3.0, 0, -4.4)
	p.set_facing(atan2(1.2, 0.0))          # face -x
	await _wait(0.4)
	_shot("6_crate_before")
	var items0: int = lvl._loot.items.size()
	for i in 3:
		c.action = {}
		c.flinch_until = 0.0
		c.try_attack(&"hook", &"L" if i % 2 == 0 else &"R")
		await _wait(0.7)
	_log("crate broken=%s hp=%s loot_items %d -> %d boxes=%d" % [crate.broken if crate else "none", crate.hp if crate else -1, items0, lvl._loot.items.size(), Fight.boxes.size()])
	_shot("7_crate_smashed")
	await _wait(1.0)
	_shot("8_crate_loot")
	# pickups: stand on the drops
	var stims0: Dictionary = c.stims.duplicate()
	for it in lvl._loot.items.duplicate():
		if is_instance_valid(it.node):
			p.global_position = Vector3(it.node.global_position.x, 0, it.node.global_position.z)
			await _wait(0.5)
	_log("after crate pickups cash %d -> %d stims %s -> %s" % [cash0, int(GameData.save.cash), stims0, c.stims])
	# enemy drops: kill 6 goons on the spot
	var drops := 0
	for i in 6:
		var e := Enemy.new()
		e.setup(EnemyDefs.BY_TYPE["goon"], false)
		lvl.add_child(e)
		e.global_position = Vector3(4, 0, -12)
		await _wait(0.05)
		var n0: int = lvl._loot.items.size()
		e.kill(Vector3.FORWARD, 5.0)
		await _wait(0.05)
		drops += lvl._loot.items.size() - n0
	_log("6 goon kills dropped %d items (cash stacks + stims)" % drops)
	await _wait(0.8)
	_shot("9_enemy_drops")
	# stim: shot heals 35 after 650 ms
	c.hp = 40.0
	c.stims.shot = maxi(1, int(c.stims.shot))
	var gt0: float = Fight.now
	c.use_stim("shot")
	await _wait(0.3)
	_shot("10_injecting")
	await _wait(0.6)
	_log("shot stim hp 40 -> %.1f (stim=%s dead=%s game ms %.0f in 0.9 s)" % [c.hp, c.stim, c.dead, Fight.now - gt0])
	c.stims.patch = maxi(1, int(c.stims.patch))
	c.use_stim("patch")
	await _wait(3.0)
	_log("patch after 3 s: hp %.1f" % c.hp)
	# parry kill against the east wall of area C (the old side shot was 3.4 m into the building)
	for e in Fight.enemies.duplicate():
		if is_instance_valid(e) and e.state != "dead":
			e.queue_free()
	await _wait(0.2)
	p.global_position = Vector3(8.5, 0, -37.0)
	p.set_facing(0.0)
	var g := Enemy.new()
	g.setup(EnemyDefs.BY_TYPE["goon"], false)
	lvl.add_child(g)
	g.global_position = Vector3(8.5, 0, -38.6)
	await _wait(0.3)
	var pk: Node = preload("res://scripts/combat/parry_kill.gd").new()
	c.add_child(pk)
	pk.start(c, g, &"R")
	var minx := 99.0
	var maxx := -99.0
	var dark := 0
	for i in 20:
		await _wait(0.15)
		if not is_instance_valid(pk) or pk.cam == null:
			break
		var cp: Vector3 = pk.cam.global_position
		minx = minf(minx, cp.x)
		maxx = maxf(maxx, cp.x)
		var img := get_viewport().get_texture().get_image()
		var l := _lum(img)
		if l < 0.04:
			dark += 1
		if i in [2, 6, 10]:
			img.save_png(OUT + "11_parry_wall_%02d.png" % i)
	_log("parry cam x range %.2f..%.2f (alley x 4..10) dark frames=%d" % [minx, maxx, dark])
	await _wait(2.5)
	# boss: last mark puts him down for good
	var boss := Enemy.new()
	var d: Dictionary = EnemyDefs.SPAR.duplicate(true)
	d.erase("practice")
	d.marks = 1
	boss.setup(d, true)
	lvl.add_child(boss)
	boss.global_position = Vector3(6, 0, -50)
	await _wait(0.2)
	var n1: int = lvl._loot.items.size()
	boss.do_finisher()
	await _wait(0.3)
	_log("boss after last finisher state=%s marks=%d drops=%d" % [boss.state, boss.marks, lvl._loot.items.size() - n1])
	GameData.save["cash"] = cash0
	GameData.write_save()
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	f.close()
	print("LOOTCHECK_DONE")
	get_tree().quit()


func _lum(img: Image) -> float:
	var s := 0.0
	var n := 0
	for y in range(80, img.get_height() - 80, 24):
		for x in range(0, img.get_width(), 24):
			var col := img.get_pixel(x, y)
			s += col.r * 0.3 + col.g * 0.59 + col.b * 0.11
			n += 1
	return s / maxf(1.0, n)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(n: String) -> void:
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
