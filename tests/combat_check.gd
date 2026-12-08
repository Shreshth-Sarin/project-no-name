extends Node
## Headless / on-PC check of the combat port. Loads main.tscn (Spar), then:
##  1. stance flick: mouse up / down moves the stance and the fists snap to the prototype heights
##  2. guard: fists never closer than FPArms.MIN_FIST_GAP
##  3. LMB = left hook (left fist swings out left, then across and forward), RMB = right hook, straight extends forward
##  4. parry: press guard at the right height ~60 ms before an enemy impact → PARRY; wrong height → hit
## Screenshots (on the PC, not headless) go to tests/_out/combat_*.png.

var main: Node
var cam: Camera3D
var fpa: FPArms
var pc: PlayerCombat
var shots := OS.has_feature("pc") and DisplayServer.get_name() != "headless"


func _ready() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	main.go_spar()                # main opens on the title map; the arena is one call away
	await _frames(30)
	pc = Fight.combat
	fpa = Fight.player.get_node("FPArms")
	cam = Fight.player.camera
	var e: Enemy = Fight.enemies[0]
	e.next_atk_t = 1e12          # partner waits while we test the arms
	e.hp = 1e6                   # and survives the test punches (goons die in two hooks)
	e.hp_max = 1e6
	GameData.cfg["parry_kill"] = false   # this test checks the plain parry (no kill cinematic); not saved
	print("enemy: ", e.state, " dist ", snappedf(e.dist, 0.01))
	# 1. stance flick
	for step in [["up", -60.0, 0], ["down", 60.0, 1], ["down", 60.0, 2], ["up", -60.0, 1]]:
		Fight.player.look_input.emit(Vector2(0, step[1]))
		await _frames(20)
		print("flick %s → stance %d (want %d)  fistR %s  want %s" % [step[0], pc.stance, step[2], _v(_fist(1)), _v(FPArms.base_pos(1, pc.stance, false))])
		await _shot("stance_%d" % pc.stance)
	# 2. guard
	pc.guard_held = true
	await _frames(30)
	var gap := _fist(-1).distance_to(_fist(1))
	print("guard: fists %s / %s gap %.3f (min %.3f) %s" % [_v(_fist(-1)), _v(_fist(1)), gap, FPArms.MIN_FIST_GAP, "OK" if gap >= FPArms.MIN_FIST_GAP - 0.005 else "FAIL"])
	await _shot("guard")
	pc.guard_held = false
	await _frames(20)
	# 3. punches (sample the moving fist through the action)
	for t in [["hook", &"L"], ["hook", &"R"], ["straight", &"R"]]:
		pc.try_attack(StringName(t[0]), t[1])
		var side := -1 if t[1] == &"L" else 1
		var line := "%s %s:" % [t[0], t[1]]
		var took := false
		for i in 14:
			await _frames(3)
			var f := _fist(side)
			line += " " + _v(f)
			if not took and not pc.action.is_empty() and pc.act_phase()[0] == PlayerCombat.Phase.ACTIVE:
				took = true
				await _shot("%s_%s" % [t[0], t[1]])
		print(line)
		await _frames(30)
	# 4. parry / wrong height
	for want_ok in [true, false]:
		GameData.cfg["parry_kill"] = false     # a lone goon is "the last one standing": the parry would cut away and kill it
		e.next_atk_t = Fight.now
		var t0 := Fight.real_ms()
		# wait for a parryable attack (heavy builds throw red unblockables, lean builds feint)
		while not (e.state == "windup" and not e.atk.unblockable and e.atk.feint_at == 0.0) and Fight.real_ms() - t0 < 8000:
			await _frames(1)
		var h: int = e.atk.height
		var dir: String = e.atk.dir
		pc.set_stance(h if want_ok else (h + 1) % 3)
		while Fight.now < e.st + e.atk.windup - 60.0:
			await _frames(1)
		pc.guard_down()
		await _frames(40)
		pc.guard_held = false
		print("attack h=%s dir=%s  guard %s → parries %d blocks %d hits %d" % [PlayerCombat.HN[h], dir, "right height" if want_ok else "wrong height", Fight.stats.parries, Fight.stats.blocks, Fight.stats.hits])
		e.combo = []
		await _frames(90)
	print("COMBAT_CHECK_DONE")
	get_tree().quit()


func _fist(side: int) -> Vector3:
	var m: Node3D = fpa.hand_l if side < 0 else fpa.hand_r
	return fpa._cur[side]


func _v(v: Vector3) -> String:
	return "(%.2f %.2f %.2f)" % [v.x, v.y, v.z]


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(name: String) -> void:
	if not shots:
		return
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png("res://tests/_out/combat_%s.png" % name)
