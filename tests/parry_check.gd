extends Node
# Parry-kill camera check in USA L01: walks into area A, waits for a goon, fires the parry-kill cinematic directly
# and saves a frame strip to res://tests/_out/parry/. Logs PARRYCHECK lines (camera position, wall hits, brightness).
# Run: run_project(scene = "res://tests/parry_check.tscn").

const OUT := "res://tests/_out/parry/"
var main


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1280, 720)
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	main.start_level("usa", 1)
	await _wait(2.0)
	var lvl = main.content
	_shot("0_spawn")
	lvl.player.global_position = Vector3(4, 0, -6)
	var e = null
	for i in 40:
		await _wait(0.25)
		for x in Fight.enemies:
			if is_instance_valid(x) and not x.is_boss and x.state != "dead":
				e = x
				break
		if e:
			break
	if e == null:
		print("PARRYCHECK no enemy")
		get_tree().quit()
		return
	await _wait(1.0)
	var p = lvl.player
	var d: Vector3 = e.global_position - p.global_position
	d.y = 0
	e.global_position = p.global_position + d.normalized() * 1.6
	p.set_facing(atan2(-d.x, -d.z))
	await _wait(0.1)
	_shot("1_before")
	var pk: Node = preload("res://scripts/combat/parry_kill.gd").new()
	Fight.combat.add_child(pk)
	pk.start(Fight.combat, e, &"R")
	var t0 := Time.get_ticks_msec()
	var n := 0
	while is_instance_valid(pk) and n < 24:
		await _wait(0.16)
		n += 1
		var cam: Camera3D = pk.cam if is_instance_valid(pk) else null
		var img := get_viewport().get_texture().get_image()
		var lum := _lum(img)
		var info := ""
		if cam:
			info = "cam=%s phase=%s" % [cam.global_position, pk._phase]
		print("PARRYCHECK t=%d lum=%.3f %s" % [Time.get_ticks_msec() - t0, lum, info])
		img.save_png(OUT + "cine_%02d.png" % n)
	await _wait(0.5)
	_shot("9_after")
	print("PARRYCHECK_DONE")
	get_tree().quit()


func _lum(img: Image) -> float:
	var s := 0.0
	var c := 0
	for y in range(0, img.get_height(), 24):
		for x in range(0, img.get_width(), 24):
			var col := img.get_pixel(x, y)
			s += col.r * 0.3 + col.g * 0.59 + col.b * 0.11
			c += 1
	return s / maxf(1.0, c)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout


func _shot(n: String) -> void:
	get_viewport().get_texture().get_image().save_png(OUT + n + ".png")
