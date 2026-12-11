extends Node
# Arsenal check (Dec 7): gunner AI (aim, laser label, dodge by stance), player pistol (headshot), bat / katana moves
# (held weapon, IAI decap), grab + throw into a wall (WALL SPLAT), throw into the exhaust fan, an armed goon disarmed
# by a parry, weapon pickups / swap / throw. The player can't die (hp refilled). Screenshots + log in
# res://tests/_out/arsenal/.

const OUT := "res://tests/_out/arsenal/"
var log_lines: Array[String] = []
var lvl
var p
var c


func _log(s: String) -> void:
	print("ARSENAL " + s)
	log_lines.append(s)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	main.start_level("usa", 1)
	await _wait(1.5)
	lvl = main.content
	p = lvl.player
	c = Fight.combat
	for a in lvl._areas:
		a.started = true                       # no waves: the test spawns what it needs
	@warning_ignore("unused_variable")
	var area: Dictionary = lvl._areas[0]
	# ── 1. gunner aims; player ducks a head shot ──
	p.global_position = Vector3(4, 0, -4)
	p.set_facing(0.0)
	var g = _spawn("gunner", Vector3(4, 0, -11))
	await _wait(0.4)
	g.next_shot_t = Fight.now
	var dodged := false
	for i in 60:
		await _wait(0.05)
		c.hp = 100.0
		if g.state == "aim":
			if g.aim.h == 0: c.set_stance(2)
			elif g.aim.h == 2: c.set_stance(0)
			if i % 6 == 0 and not dodged:
				await _shot("1_gunner_aim")
				dodged = true
	_log("gunner: state=%s ammo=%d dodges=%d bullet_hits=%d" % [g.state, g.gun_ammo, Fight.stats.get("dodges", 0), Fight.stats.get("bullet_hits", 0)])
	# ── 2. player pistol headshot ──
	c.equip_weapon("pistol")
	c.set_stance(0)
	await _wait(0.3)
	var hp0: float = g.hp
	var dg: Vector3 = g.global_position - p.global_position
	p.set_facing(atan2(-dg.x, -dg.z))
	g.next_shot_t = Fight.now + 1e6
	_log("pre-fire: g dist=%.2f ang=%.2f hittable=%s inside=%s state=%s yaw=%.2f" % [Fight.dist_to(g), Fight.ang_to(g), Fight.hittable(g), g.inside, g.state, p.yaw])
	c.fire_gun()
	await _wait(0.05)
	await _shot("2_pistol_fire")
	_log("pistol: gunner hp %.0f -> %.0f state=%s ammo=%d" % [hp0, g.hp, g.state, c.weapon.get("ammo", -1)])
	await _wait(1.0)
	# ── 3. bat: held + sweep ──
	c.weapon = {}
	c.equip_weapon("bat")
	c.set_stance(1)
	var gg = _spawn("goon", Vector3(4, 0, -6.2))
	gg.next_atk_t = Fight.now + 1e6
	await _wait(0.5)
	await _shot("3_bat_idle")
	var h1: float = gg.hp
	_log("pre-bat: dist=%.2f ang=%.2f hittable=%s action=%s flinch=%s now=%.0f" % [Fight.dist_to(gg), Fight.ang_to(gg), Fight.hittable(gg), c.action.keys(), c.flinch_until, Fight.now])
	c.try_attack(&"hook", &"R")
	_log("post-bat: action=%s move=%s" % [c.action.get("kind", "-"), c.action.get("anim", "-")])
	await _wait(0.28)
	await _shot("4_bat_sweep")
	await _wait(0.6)
	_log("bat sweep: goon hp %.0f -> %.0f dur=%d state=%s" % [h1, gg.hp, c.weapon.get("dur", -1), gg.state])
	# ── 4. grab + throw into a wall ──
	c.weapon = {}
	Fight.weapon_changed.emit("")
	await _wait(0.2)
	var t = _spawn("goon", Vector3(4, 0, -5.6))
	t.next_atk_t = Fight.now + 1e6
	t.set_state("approach")
	await _wait(0.3)
	p.set_facing(PI * 0.5)                      # face west: the wall is 4 m away
	t.global_position = p.global_position + Vector3(-1.1, 0, 0)
	await _wait(0.2)
	c.context_action()
	await _wait(0.3)
	_log("grab: grabbed=%s target state=%s ctx=%s" % [c.grabbed != null, t.state, c.context_info()])
	await _shot("5_grabbed")
	c.context_action()
	for i in 30:
		await _wait(0.03)
		if t.state in ["down", "dead"]:
			break
	await _wait(0.1)
	await _shot("6_wall_splat")
	_log("throw: state=%s hp=%.0f splats=%d" % [t.state, t.hp, Fight.stats.get("splats", 0)])
	# ── 5. the fan (area C) ──
	for i in 3:
		lvl._open_gate("gate_%d" % (i + 1), true)
	p.global_position = Vector3(7.5, 0, -37.0)
	p.set_facing(PI * 0.5)
	var f = _spawn("goon", Vector3(6.4, 0, -37.0))
	f.next_atk_t = Fight.now + 1e6
	await _wait(0.4)
	f.global_position = p.global_position + Vector3(-1.05, 0, 0)
	c.try_grab()
	await _wait(0.2)
	c.throw_grabbed()
	await _wait(0.5)
	await _shot("7_fan")
	_log("fan: state=%s env_kills=%d" % [f.state, Fight.stats.get("env_kills", 0)])
	# ── 6. katana IAI (third hit in a chain) ──
	p.set_facing(0.0)
	p.global_position = Vector3(7.0, 0, -36.0)
	c.equip_weapon("katana")
	var k = _spawn("goon", Vector3(7.0, 0, -38.4))
	k.next_atk_t = Fight.now + 1e6
	k.hp = 10.0
	await _wait(0.4)
	await _shot("8_katana_idle")
	for i in 3:
		c.try_attack(&"hook" if i < 2 else &"straight", &"R" if i % 2 == 0 else &"L")
		await _wait(0.22)
		if i == 2:
			await _shot("9_iai")
		await _wait(0.2)
	await _wait(0.6)
	_log("katana: chain=%d target state=%s (gore %s)" % [c.chain, k.state, GameData.cfg_get("gore")])
	# ── 7. armed goon, parried: disarmed ──
	c.weapon = {}
	Fight.weapon_changed.emit("")
	var ag = _spawn("goon", Vector3(7.0, 0, -38.0), "bat")
	await _wait(0.5)
	_log("armed goon: melee=%s dmg=%.1f weapon_node=%s" % [ag.melee, ag.def.dmg, ag.body.weapon != null])
	await _shot("10_armed_goon")
	ag.on_parried({ hand = "R", height = 1, dir = "L" })
	await _wait(0.3)
	_log("parried armed goon: melee=%s player weapon=%s" % [ag.melee, c.weapon.get("id", "")])
	_finish()


func _spawn(type: String, at: Vector3, melee := ""):
	var e := Enemy.new()
	e.horde = true
	e.melee = melee
	e.setup(EnemyDefs.BY_TYPE[type], false)
	lvl.add_child(e)
	e.global_position = at
	if type != "gunner":
		e.token = true                          # stands close (a goon without a token keeps its distance)
		e.token_t = Fight.now + 1e6
	return e


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")


## Waits for s seconds of GAME time (Fight.now): the software renderer here runs slower than real time.
func _wait(s: float) -> void:
	var t0 := Fight.now
	while Fight.now - t0 < s * 1000.0:
		await get_tree().process_frame


func _finish() -> void:
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	print("ARSENAL_DONE")
	get_tree().quit()
