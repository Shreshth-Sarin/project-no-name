extends Node
# Combo counter check (Dec 8): landed punches and parries add to Fight.combo, getting hit resets it.
const OUT := "res://tests/_out/combo/"

func _until(t: float) -> void:
	while Fight.now < t:
		await get_tree().process_frame

func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await get_tree().create_timer(1.0).timeout
	main.go_spar()
	await get_tree().create_timer(1.5).timeout
	var c: PlayerCombat = Fight.combat
	var p: FPPlayer = Fight.player
	var e = Fight.enemies[0]
	e.hp = 1e6
	var f := -p.camera.global_basis.z
	f.y = 0
	e.global_position = p.global_position + f.normalized() * 1.5
	for i in 3:
		e.next_atk_t = Fight.now + 1e7
		e.atk = {}
		e.combo = []
		e.guarding = false
		e.set_state("stagger")
		e.stagger_dur = 2000.0
		c.action = {}
		c.try_attack(&"hook", &"R" if i % 2 else &"L")
		await _until(Fight.now + 600)
	print("COMBO after 3 hooks: %d (%s)" % [Fight.combo, Fight.combo_last])
	# a parry (+1) and its counter hook (+1)
	e.set_state("stalk")
	c.set_stance(1)
	e.start_attack({ height = 1, dir = "S", unblockable = false, feint = false }, 1.0)
	var imp: float = e.st + float(e.atk.windup)
	await _until(imp - 60)
	c.guard_down()
	await _until(Fight.now + 120)
	c.guard_held = false
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + "combo.png")
	await _until(Fight.now + 500)
	print("COMBO after parry + counter: %d (%s)" % [Fight.combo, Fight.combo_last])
	# get hit: wrong height, no counting
	e.next_atk_t = Fight.now + 1e7
	e.set_state("stalk")
	c.set_stance(0)
	e.start_attack({ height = 2, dir = "S", unblockable = false, feint = false }, 1.0)
	await _until(e.st + float(e.atk.windup) + 200)
	print("COMBO after getting hit: %d" % Fight.combo)
	print("COMBO_DONE")
	get_tree().quit()
