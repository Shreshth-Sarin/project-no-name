extends Node
# Group-fight check (Dec 7): stun-lock fixes (mercy window, guard right after a hit, mash penalty only when idle,
# boss takes an attacker slot), counter-parry chain, cutaway freezes everyone else, damage numbers / chain counter.
const OUT := "res://tests/_out/group/"
var hits := []
var parries := []

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")

func _until(t: float) -> void:
	while Fight.now < t:
		await get_tree().process_frame

func _hold(es: Array) -> void:
	for e in es:
		e.atk = {}
		e.combo = []
		e.token = false
		e.next_atk_t = Fight.now + 1e7
		e.next_shot_t = Fight.now + 1e7
		e.set_state("stalk" if e.is_boss else "approach")

func _attack(e, h: int, impact_at: float) -> void:
	e.start_attack({ height = h, dir = "S", unblockable = false, feint = false }, 1.0)
	e.st = impact_at - float(e.atk.windup)

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(1.0).timeout
	main.start_level("usa", 1, 3)                 # boss checkpoint: Ronnie + crew, no intro
	await get_tree().create_timer(3.0).timeout
	var c: PlayerCombat = Fight.combat
	var p: FPPlayer = Fight.player
	@warning_ignore("confusable_local_declaration")
	Fight.readout_shown.connect(func(t, _s):
		if String(t).begins_with("HIT"): hits.append([Fight.now, t])
		if String(t).begins_with("PARRY"): parries.append([Fight.now, t]))
	var es: Array = Fight.enemies.filter(func(e): return is_instance_valid(e) and e.state != "dead")
	print("GROUP enemies=%d boss=%s" % [es.size(), es.any(func(e): return e.is_boss)])
	print("GROUP attackers counted with boss up: %d (cap %d)" % [Fight.horde.attackers(), GameData.cfg_get("max_attackers")])
	# line three of them up in front, 1.6 m out
	var f := -p.camera.global_basis.z
	f.y = 0
	f = f.normalized()
	var r := f.cross(Vector3.UP)
	var crew: Array = es.filter(func(e): return not e.is_boss)
	var boss = es.filter(func(e): return e.is_boss)[0]
	var trio := [boss, crew[0], crew[1]]
	for i in 3:
		trio[i].global_position = p.global_position + f * 1.6 + r * (i - 1) * 0.9
	_hold(es)
	await _until(Fight.now + 300)
	# A: wrong height, three impacts 80 ms apart: the first hits, the mercy window spaces the rest
	c.hp = 100.0
	@warning_ignore("int_as_enum_without_cast")
	c.stance = 0
	c.guard_down()
	var t := Fight.now
	for i in 3:
		_attack(trio[i], 1, t + 250 + i * 80)
	await _until(t + 1600)
	print("GROUP A hits at %s" % [hits.map(func(h): return roundi(h[0] - t))])
	print("GROUP A guarding right after hit: flinch_until-now=%d is_guarding=%s" % [roundi(c.flinch_until - Fight.now), c.is_guarding()])
	# B: right height, three impacts 220 ms apart, guard pressed ~60 ms before each: three parries + counters
	_hold(es)
	hits.clear()
	c.hp = 100.0
	@warning_ignore("int_as_enum_without_cast")
	c.stance = 1
	c.guard_held = false
	await _until(Fight.now + 400)
	for i in 3:
		trio[i].global_position = p.global_position + f * 1.6 + r * (i - 1) * 0.9
	t = Fight.now
	var imp := [t + 300, t + 520, t + 740]
	for i in 3:
		_attack(trio[i], 1, imp[i])
	var windows := []
	var counters := 0
	for i in 3:
		await _until(imp[i] - 60)
		c.guard_down()
		windows.append(roundi(c.press_window))
		await get_tree().process_frame
		await get_tree().process_frame
		if c.action.get("counter", false):
			counters += 1
		if i == 1:
			await _shot("1_counter_chain")
	await _until(t + 1100)
	await _shot("2_after_chain")
	print("GROUP B parries=%s windows=%s counters=%d chain=%d hits=%d" % [parries.map(func(x): return roundi(x[0] - t)), windows, counters, c.parry_chain, hits.size()])
	# C: a finisher cutaway freezes everyone else: crew[0] winds up, crew[1] is broken and finished
	_hold(es)
	await _until(Fight.now + 300)
	var w = crew[0]
	t = Fight.now
	_attack(w, 1, t + 400)
	crew[1].global_position = p.global_position + f * 1.5
	crew[1].set_state("broken")
	c.action = {}
	c.flinch_until = 0.0
	c.try_attack(&"hook", &"R")
	var st0: float = w.st
	print("GROUP C cinematic=%s target=%s" % [Fight.cinematic, Fight.cine_target == crew[1]])
	await get_tree().create_timer(0.4).timeout
	await _shot("3_cutaway")
	var hits_before := hits.size()
	while Fight.cinematic:
		await get_tree().process_frame
	print("GROUP C after cutaway: windup pushed by %d ms, still state=%s, hits during cutaway=%d, crew1=%s" % [roundi(w.st - st0), w.state, hits.size() - hits_before, crew[1].state])
	print("GROUP_DONE")
	get_tree().quit()
