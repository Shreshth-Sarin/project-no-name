extends Node
## Check of goon builds, breakable armor and the level mix (2026-12-04). Loads main.tscn (Spar), then spawns test goons:
##  1. build numbers (EnemyDefs.with_build): native build = prototype numbers, lean / heavy multipliers
##  2. straights to put down a lean / standard / heavy goon
##  3. armor: a hit at a covered height hurts the piece, not the goon; the piece breaks off (RigidBody3D) and then hits land
##  4. bracers soak blocked hits and break; 5. attack directions per build; 6. level mix per level
##  7. parrying an armored goon, each GameData "armor_parry" mode: armor comes off first, the kill comes after

var arena: Node
var pc: PlayerCombat
var fails := 0


func _ready() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	main.go_spar()                # main opens on the title map; the arena is one call away
	await _frames(20)
	pc = Fight.combat
	GameData.cfg["parry_kill"] = false
	for e in Fight.enemies.duplicate():
		arena = e.get_parent()
		arena.spawn_partner = false
		e.queue_free()
	await _frames(5)
	# 1. numbers
	for t in ["goon", "blocker", "bruiser", "riot"]:
		var line: String = t + ":"
		for b in ["lean", "standard", "heavy"]:
			var d := EnemyDefs.with_build(EnemyDefs.BY_TYPE[t], b)
			line += "  %s hp %.0f post %.0f spd %.2f windup %.0f-%.0f dmg %.1f combo %s unblock %.2f" % [b, d.hp, d.posture, d.speed, d.windup[0], d.windup[1], d.dmg, str(d.combo), d.unblock]
		print(line)
	_check(is_equal_approx(EnemyDefs.with_build(EnemyDefs.GOON, "standard").hp, 28.0), "goon standard keeps 28 hp")
	_check(is_equal_approx(EnemyDefs.with_build(EnemyDefs.BRUISER, "heavy").hp, 70.0), "bruiser heavy keeps 70 hp")
	# 2. hits to drop
	var hits := {}
	for b in ["lean", "standard", "heavy"]:
		var e := await _spawn("goon", b, true)
		var n := 0
		while e.state != "dead" and n < 30:
			_hit(e, randi_range(0, 2), &"straight")
			n += 1
			await _frames(2)
		hits[b] = n
		print("%s goon (%.0f hp): %d straights" % [b, e.hp_max, n])
		e.queue_free()
	_check(hits.lean < hits.standard and hits.standard < hits.heavy, "lean < standard < heavy hits to drop")
	# 3. armor (riot: helmet always worn)
	var r := await _spawn("riot", "standard", true)
	var ids := []
	for p in r.armor:
		ids.append("%s %.0f %s" % [p.id, p.hp, str(p.heights)])
	print("riot armor: ", ids)
	var hp0 := r.hp
	var helmet: Dictionary = r.armor.filter(func(p): return p.id == "helmet")[0]
	var mesh_before := _armor_meshes(r, "helmet")
	var nh := 0
	while helmet.hp > 0.0 and nh < 10:
		_hit(r, 0, &"straight")
		nh += 1
		await _frames(2)
	print("helmet broke after %d straights; goon hp %.1f → %.1f (want unchanged)" % [nh, hp0, r.hp])
	_check(is_equal_approx(r.hp, hp0), "helmet takes the hits before the goon")
	await _frames(5)
	var flying := arena.find_children("Armor_helmet", "RigidBody3D", true, false)
	print("helmet meshes on goon before %d after %d; flying bodies %d" % [mesh_before, _armor_meshes(r, "helmet"), flying.size()])
	_check(flying.size() == 1 and _armor_meshes(r, "helmet") == 0, "helmet flew off")
	_hit(r, 0, &"straight")
	await _frames(2)
	print("next high hit: goon hp %.1f" % r.hp)
	_check(r.hp < hp0, "bare head takes damage")
	# 4. bracers on a guard
	var br: Dictionary = r.armor.filter(func(p): return p.guard)[0]
	r.posture = 0.0
	var bh: float = br.hp
	r.set_state("stalk")
	r.guarding = true
	r.guard_h = 1
	_hit(r, 1, &"straight")
	print("blocked hit: bracers %.0f → %.0f, posture %.1f" % [bh, br.hp, r.posture])
	_check(br.hp < bh, "bracers soak blocked hits")
	r.queue_free()
	# 5. attack directions
	for b in ["lean", "standard", "heavy"]:
		var e := await _spawn("goon", b, false)
		var c := { L = 0, R = 0, S = 0 }
		var lens := {}
		for i in 600:
			c[e._pick_dir()] += 1
		for i in 400:
			var k: int = e.def.combo.pick_random()
			lens[k] = lens.get(k, 0) + 1
		print("%s directions %s combo lengths %s feint %.2f unblock %.2f" % [b, str(c), str(lens), e.def.get("feint", 0.0), e.def.unblock])
		e.queue_free()
	# 6. level mix
	for lv in [1, 3, 5]:
		var tally := {}
		for i in 400:
			var rr := EnemyDefs.level_roll(lv)
			var k: String = "%s/%s" % rr
			tally[k] = tally.get(k, 0) + 1
		var keys := tally.keys()
		keys.sort_custom(func(a, b): return tally[a] > tally[b])
		var s := ""
		for k in keys:
			s += " %s %d" % [k, tally[k]]
		print("level %d mix:%s" % [lv, s])
	# 7. parry vs armor
	GameData.cfg["parry_kill"] = true
	for mode in ["height", "all", "piece"]:
		GameData.cfg["armor_parry"] = mode
		var g := await _spawn("riot", "standard", true)
		var seq := []
		var heights := [0, 0] if mode == "height" else [1, 2] if mode == "all" else [1, 1, 1, 1, 1, 1, 1, 1]
		for h in heights:
			var before := g.pieces_left()
			g.set_state("stalk")
			pc._on_parry(g, { height = h, dir = "S", hand = "R", post = 10.0, parried = false }, 0.0)
			await _frames(2)
			seq.append("%s:%d→%d%s" % [PlayerCombat.HN[h], before, g.pieces_left(), " KILL" if Fight.cinematic else ""])
			if Fight.cinematic:
				break
			g.posture = 0.0
		print("armor_parry=%s riot: %s" % [mode, " ".join(seq)])
		var killed := Fight.cinematic
		var want_parries: int = 2 if mode != "piece" else 0
		_check(killed and (want_parries == 0 or seq.size() == want_parries), "%s: armor first, then the parry kill" % mode)
		var t0 := Fight.real_ms()
		while Fight.cinematic and Fight.real_ms() - t0 < 8000:
			await _frames(5)
		await _frames(10)
		if is_instance_valid(g):
			g.queue_free()
	# a goon with no armor still dies on the first parry
	GameData.cfg["armor_parry"] = "height"
	var plain := await _spawn("goon", "standard", true)
	pc._on_parry(plain, { height = 1, dir = "S", hand = "R", post = 10.0, parried = false }, 0.0)
	await _frames(2)
	_check(Fight.cinematic, "unarmored goon: first parry kills")
	print("GOON TIERS: %s (%d fails)" % ["OK" if fails == 0 else "FAIL", fails])
	get_tree().quit()


func _spawn(t: String, b: String, freeze: bool) -> Enemy:
	var e := Enemy.new()
	e.build_override = b
	e.setup(EnemyDefs.BY_TYPE[t], false)
	arena.add_child(e)
	var p := Fight.player as Node3D
	e.global_position = p.global_position + Vector3(0, 0, -1.8)
	await _frames(3)
	if freeze:
		e.next_atk_t = 1e12
	return e


func _hit(e: Enemy, h: int, kind: StringName) -> void:
	e.posture = 0.0
	if e.state == "broken":
		e.set_state("stalk")
	e.take_hit({ height = h, kind = kind, hand = &"R" }, pc.straight if kind == &"straight" else pc.hook)


func _armor_meshes(e: Enemy, id: String) -> int:
	var n := 0
	for mn in GoonGen.manifest().categories.armor[id].meshes:
		if e.body._meshes.has(mn) and e.body._meshes[mn].visible:
			n += 1
	return n


func _check(ok: bool, what: String) -> void:
	print(("  OK   " if ok else "  FAIL ") + what)
	if not ok:
		fails += 1


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame
