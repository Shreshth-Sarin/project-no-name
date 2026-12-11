extends Node
# Spar prep room check (Dec 10): the player starts in the room, weapons float on the left with names, stims on the
# right; walking into one takes it and it comes back; entering the yard shows "SPAR" and brings the partner in;
# going back sends the partner away. Screenshots + log in res://tests/_out/spar_room/.

const OUT := "res://tests/_out/spar_room/"
var log_lines: Array[String] = []
var spar: SparArena
var p: FPPlayer
var c: PlayerCombat
var banners: Array = []


func _log(s: String) -> void:
	print("SPARROOM " + s)
	log_lines.append(s)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	@warning_ignore("unused_parameter")
	Fight.banner_shown.connect(func(t, s): banners.append(t))
	var main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _frames(30)
	main.go_spar()
	await _frames(40)
	spar = main.content as SparArena
	p = Fight.player
	c = Fight.combat
	_log("start: player at %s, banners %s, partner %s, rack items %d" % [p.global_position, banners, spar.get_node_or_null("SparPartner") != null,
			spar._loot.items.size()])
	await _shot("1_start")
	p.set_facing(PI * 0.5)                         # look at the left wall (weapons)
	await _frames(20)
	await _shot("2_weapons_wall")
	p.set_facing(-PI * 0.5)                        # right wall (stims)
	await _frames(20)
	await _shot("3_stims_wall")
	# take each weapon in turn
	for spot in SparArena.rack_spots():
		if spot.kind != "weapon":
			continue
		c.weapon = {}
		Fight.weapon_changed.emit("")
		p.global_position = Vector3(spot.pos.x + 0.5, 0.0, spot.pos.z)
		p.set_facing(PI * 0.5)
		await _wait(0.6)
		_log("weapon %s: in hand '%s'" % [spot.id, c.weapon.get("id", "")])
		if spot.id == "katana":
			await _shot("4_katana_taken")
	var held: String = c.weapon.get("id", "")
	# stims
	var before: Dictionary = c.stims.duplicate()
	for spot in SparArena.rack_spots():
		if spot.kind != "stim":
			continue
		p.global_position = Vector3(spot.pos.x - 0.5, 0.0, spot.pos.z)
		await _wait(0.6)
	_log("stims before %s after %s" % [before, c.stims])
	p.global_position = Vector3(0, 0, 20)
	await _wait(0.5)
	_log("restocked: rack items %d of %d" % [spar._loot.items.filter(func(it): return it.has("rack")).size(), SparArena.rack_spots().size()])
	# into the yard
	p.set_facing(0.0)
	await _frames(10)
	await _shot("5_door_view")
	banners.clear()
	p.global_position = Vector3(0, 0, 11.5)
	await _wait(0.4)
	_log("in yard: banners %s, partner %s, holding '%s' (took '%s')" % [banners, spar.get_node_or_null("SparPartner") != null, c.weapon.get("id", ""), held])
	await _shot("6_yard_spar_banner")
	await _wait(1.5)
	await _shot("7_yard_partner")
	p.global_position = Vector3(0, 0, 18)
	await _wait(0.4)
	_log("back in the room: partner %s" % [spar.get_node_or_null("SparPartner") != null])
	banners.clear()
	p.global_position = Vector3(0, 0, 11.5)
	await _wait(0.4)
	_log("second entry: banners %s, partner %s" % [banners, spar.get_node_or_null("SparPartner") != null])
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	f.close()
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _wait(s: float) -> void:
	var t0 := Fight.now
	while Fight.now - t0 < s * 1000.0:
		await get_tree().process_frame


func _shot(n: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
