extends Node
# Stims in USA L01 without screenshot stalls in the timing window: Shot heals 35 after 650 ms, Patch heals over 8 s,
# a slip cancels and refunds. One screenshot mid-injection for the arm pose. Log: res://tests/_out/loot/stim.txt.

var lines: Array[String] = []


func _ready() -> void:
	get_window().size = Vector2i(1280, 720)
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	main.start_level("usa", 1)
	await _wait(2.5)
	var lvl = main.content
	for a in lvl._areas:
		a.started = true
	var c = Fight.combat
	c.stims = { shot = 2, patch = 1, rush = 0, iron = 1 }
	c.hp = 40.0
	var g0: float = Fight.now
	c.use_stim("shot")
	await _wait(0.4)
	lines.append("0.4 s: hp %.1f injecting=%s shots left %d" % [c.hp, not c.stim.is_empty(), c.stims.shot])
	await _wait(0.6)
	lines.append("1.0 s: hp %.1f injecting=%s game ms %.0f" % [c.hp, not c.stim.is_empty(), Fight.now - g0])
	c.use_stim("patch")
	await _wait(3.65)
	lines.append("patch +3 s heal: hp %.1f (expect ~92)" % c.hp)
	c.use_stim("shot")
	c.try_dodge()
	lines.append("slip mid-injection: injecting=%s shots %d (refunded)" % [not c.stim.is_empty(), c.stims.shot])
	await _wait(0.8)
	c.use_stim("iron")
	await _wait(0.35)
	get_viewport().get_texture().get_image().save_png("res://tests/_out/loot/12_injecting_pose.png")
	await _wait(0.6)
	get_viewport().get_texture().get_image().save_png("res://tests/_out/loot/13_iron_tint.png")
	lines.append("iron active=%s" % (Fight.now < c.iron_until))
	var f := FileAccess.open("res://tests/_out/loot/stim.txt", FileAccess.WRITE)
	f.store_string("\n".join(lines))
	f.close()
	get_tree().quit()


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout
