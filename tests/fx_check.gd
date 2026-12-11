extends Node
# FX check (Dec 7): hit / parry flashes (HitFX) and the damage overlay (hurt vignette, lens blood that heals away).
const OUT := "res://tests/_out/fx/"

func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")

func _frames(n: int) -> void:
	for i in n:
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
	print("FX hitfx=%s overlay=%s" % [Fight.hitfx != null, main.hud.get_node("CombatHUD/DamageOverlay") != null])
	@warning_ignore("unused_variable")
	var e: Node3D = Fight.enemies[0] if Fight.enemies.size() > 0 else null
	var cam: Camera3D = Fight.player.camera
	var front := cam.global_position - cam.global_basis.z * 2.0
	Fight.parry_fx(Fight.contact_point(1), false)
	await _frames(1)
	await _shot("1_parry")
	await _frames(2)
	await _shot("2_parry_later")
	Fight.parry_fx(Fight.contact_point(0), true)
	await _frames(1)
	await _shot("3_parry_big")
	await _frames(8)
	Fight.impact(front + Vector3(-0.4, -0.2, 0), -cam.global_basis.z, "heavy")
	Fight.impact(front + Vector3(0.5, 0.1, 0), -cam.global_basis.z, "blade")
	Fight.impact(front + Vector3(0.0, -0.5, 0), cam.global_basis.z, "block")
	await _frames(1)
	await _shot("4_impacts")
	await _frames(8)
	print("FX active items after: %d" % Fight.hitfx._items.size())
	# damage overlay
	c.hp = 75.0
	await _frames(1)
	await _shot("5_hit25")
	await _frames(6)
	await _shot("6_hit25_later")
	c.hp = 35.0
	await _frames(2)
	await _shot("7_hit40")
	await _frames(10)
	await _shot("8_low_hp")
	var ov = main.hud.get_node("CombatHUD/DamageOverlay")
	print("FX wounds=%d" % ov._wounds.size())
	c.hp = 70.0
	await _frames(12)
	await _shot("9_healed35")
	print("FX wounds after heal35=%d left=%s" % [ov._wounds.size(), ov._wounds.map(func(w): return snappedf(w.left, 0.1))])
	c.hp = 100.0
	await _frames(14)
	await _shot("10_full")
	print("FX wounds at full=%d" % ov._wounds.size())
	print("FX_DONE")
	get_tree().quit()
