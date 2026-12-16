extends Node3D
# USA bosses L02-L07 through BossBody (Dec 11): glow meshes, Vic's coat layering. Front + back, then the same after
# knocking each boss's first fly_off item off. Needs a renderer. Output: res://tests/_out/usa_shots/bosses_*.png
const OUT := "res://tests/_out/usa_shots/"
const IDS := ["L02_hook", "L03_sparks", "L04_cashbox", "L05_conductor", "L06_vic", "L07_commander"]
var bodies := []


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(1200, 520)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.22, 0.22, 0.26)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.5, 0.5, 0.55)
	add_child(env)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, Vector3(-0.3, -0.6, -1.0), Vector3.UP)
	var cam := Camera3D.new()
	add_child(cam)
	cam.position = Vector3(0, 1.0, 7.2)
	cam.fov = 40.0
	for i in IDS.size():
		var b = preload("res://scripts/chr/boss_body.gd").new()
		add_child(b)
		b.setup("res://art/chr/NN_chr_boss_usa_%s" % IDS[i])
		b.position = Vector3((i - 2.5) * 1.25, 0, 0)
		bodies.append(b)
		var key := "usa_" + String(IDS[i]).substr(0, 3)
		print("LINEUP %s worn=%s glow=%s tris=%d" % [IDS[i], b.worn, b.glow_names(), b.visible_tris()])
	await _frames(4)
	_shot("bosses_front")
	for b in bodies:
		b.rotation.y = PI
	await _frames(4)
	_shot("bosses_back")
	for i in bodies.size():
		var b = bodies[i]
		b.rotation.y = 0.0
		var d: Dictionary = EnemyDefs.BOSSES["usa_" + String(IDS[i]).substr(0, 3)]
		for ev in d.fly_off:
			var rb = b.knock_off(ev.item, Vector3.ZERO)
			if rb:
				rb.freeze = true
				rb.global_position += Vector3(0, -10, 0)
	await _frames(4)
	_shot("bosses_stripped")
	get_tree().quit()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(nm: String) -> void:
	get_viewport().get_texture().get_image().save_png(OUT + nm + ".png")
	print("SHOT ", nm)
