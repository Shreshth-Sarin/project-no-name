extends Node3D
# Stance camera check (Dec 11 2026): the camera aims at the opponent's chest and tilts with the stance; the head, chest and
# lower-torso heights must each sit near the middle of the screen in their stance. Screenshots in res://tests/_out/stance_cam/.
# Run: Godot --path . res://tests/stance_cam_check.tscn   (add --fixed-fps 60 for repeatable frames)

const OUT := "res://tests/_out/stance_cam/"
var p: FPPlayer
var c: PlayerCombat
var arms: FPArms
var body: PlayerBody
var cam3: Camera3D
var log_lines: Array[String] = []


func _log(s: String) -> void:
	print("STANCE " + s)
	log_lines.append(s)


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(OUT)
	get_window().size = Vector2i(960, 540)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color("#3a3f52")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#c8c0b8")
	env.ambient_light_energy = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.look_at_from_position(Vector3(3, 6, 4), Vector3.ZERO)
	var floor_body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(40, 1, 40)
	cs.shape = bs
	cs.position.y = -0.5
	floor_body.add_child(cs)
	add_child(floor_body)
	var fm := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	fm.mesh = pm
	var m := StandardMaterial3D.new()
	m.albedo_color = Color("#6a5a50")
	fm.material_override = m
	add_child(fm)
	Fight.mode = "practice"
	Fight.new_stats()
	p = (load("res://scenes/player/player.tscn") as PackedScene).instantiate()
	add_child(p)
	p.global_position = Vector3(0, 0, 0)
	await _frames(5)
	c = p.get_node("PlayerCombat")
	arms = p.get_node("FPArms")
	body = p.get_node("Body")
	p.camera.fov = 72.0
	# a stand-in opponent 1.6 m in front, with bands at the three hit heights (head 1.55, chest 1.25, lower torso 0.95)
	var dummy := Dummy.new()
	add_child(dummy)
	dummy.global_position = p.global_position - p.global_basis.z * 1.6
	for spec in [[0.875, 1.75, Color("#8a8f9c"), 0.34], [1.55, 0.05, Color("#ff4040"), 0.36], [1.25, 0.05, Color("#ffd040"), 0.36], [0.95, 0.05, Color("#40a0ff"), 0.36]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(spec[3], spec[1], 0.2 if spec[1] > 1.0 else 0.22)
		mi.mesh = bm
		var mm := StandardMaterial3D.new()
		mm.albedo_color = spec[2]
		mi.material_override = mm
		mi.position.y = spec[0]
		dummy.add_child(mi)
	Fight.enemies.append(dummy)
	var ok := true
	var names := ["hi", "mid", "lo"]
	var heights := [1.55, 1.25, 0.95]
	for wid in ["katana", "bat", ""]:
		if wid != "":
			c.equip_weapon(wid)
		for st in 3:
			@warning_ignore("int_as_enum_without_cast")
			c.stance = st
			await _frames(70)
			var want: float = atan2(1.3 - FPPlayer.EYE_HEIGHT, 1.6) * 0.6 + FPPlayer.STANCE_PITCH[st]
			# where the stance's target height sits on screen (degrees below the middle of the view)
			var tgt := Vector3(dummy.global_position.x, heights[st], dummy.global_position.z)
			var local := p.camera.global_transform.affine_inverse() * tgt
			var below := rad_to_deg(atan2(-local.y, -local.z))
			if wid == "katana" or wid == "":
				_log("%s stance %s: pitch %.3f rad (want %.3f), eye %.2f m, target %.1f deg below centre" % [wid if wid != "" else "fists", names[st], p.pitch, want, p.head.position.y, below])
			if absf(p.pitch - want) > 0.01 or below < -2.0 or below > 12.0:
				ok = false
			await _shot("%s_idle_%s" % [wid if wid != "" else "fists", names[st]])
			if wid != "":
				var mv: Dictionary = WeaponDefs.MV[wid].get("slash", WeaponDefs.MV[wid].get("sweep"))
				c.action = {}
				c.begin_attack(&"hook", &"L", null, false)
				var t0 := Fight.now
				while Fight.now - t0 < float(mv.wu) + float(mv.act) * 0.62:
					await get_tree().process_frame
				_log("%s %s attack: clip %s" % [wid, names[st], arms._pick(Fight.now)[0]])
				await _shot("%s_cut_%s" % [wid, names[st]])
				c.action = {}
				await _frames(20)
		c.weapon = {}
		Fight.weapon_changed.emit("")
		await _frames(3)
	Fight.enemies.erase(dummy)
	_log("RESULT %s" % ("PASS" if ok else "FAIL"))
	get_tree().quit()


class Dummy extends Node3D:
	var inside := true
	var state := "idle"
	var scale_f := 1.0
	var is_boss := false
	var broken := false
	var atk := {}

	func take_hit(_a = null, _b = null, _c = null, _d = null, _e = null, _f = null) -> Variant:
		return null


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + "%s.png" % tag)
