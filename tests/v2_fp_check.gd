extends Node3D
# Player kit v2 check (Dec 10): the new skinned player in first person, every arm clip family, the held weapons on
# their sockets, and the dressed body from outside. Screenshots + log in res://tests/_out/v2/.
# Run: Godot --path . res://tests/v2_fp_check.tscn   (add --fixed-fps 60 for repeatable frames)

const OUT := "res://tests/_out/v2/"
var p: FPPlayer
var c: PlayerCombat
var arms: FPArms
var body: PlayerBody
var cam3: Camera3D
var log_lines: Array[String] = []


func _log(s: String) -> void:
	print("V2 " + s)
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
	_log("body meshes %d, visible %d, bones %d, rig %s, clips %d" % [body._meshes.size(),
			body._meshes.values().filter(func(mi): return mi.visible).size(), body.skeleton.get_bone_count(), arms.rig != null,
			arms._anims.get_animation_list().size()])
	for i in 2:
		_log("stretch %s = %s" % ["L" if i == 0 else "R", arms.rig.stretch_factors(i)])

	# ── fists ──
	@warning_ignore("int_as_enum_without_cast")
	await _hold("fists_idle_mid", func(): c.stance = 1)
	@warning_ignore("int_as_enum_without_cast")
	await _hold("fists_idle_hi", func(): c.stance = 0)
	@warning_ignore("int_as_enum_without_cast")
	await _hold("fists_idle_lo", func(): c.stance = 2)
	@warning_ignore("int_as_enum_without_cast")
	c.stance = 1
	c.guard_held = true
	await _hold("fists_guard_mid", func(): pass)
	c.guard_held = false
	await _frames(20)
	await _attack("fists_straight_R", &"straight", &"R", 0.14)
	await _attack("fists_hook_L", &"hook", &"L", 0.2)
	await _attack("fists_finisher_R", &"finisher", &"R", 0.32)
	_report_fists()
	# pitch: the arms must follow the camera
	p.pitch = -0.5
	await _hold("fists_idle_pitch_down", func(): pass)
	p.pitch = 0.0
	# ── weapons ──
	for wid in ["knife", "bat", "katana"]:
		c.equip_weapon(wid)
		@warning_ignore("int_as_enum_without_cast")
		await _hold("%s_idle_mid" % wid, func(): c.stance = 1)
		_report_weapon(wid)
		c.guard_held = true
		await _hold("%s_guard_mid" % wid, func(): pass)
		c.guard_held = false
		await _frames(20)
		await _attack("%s_hook_R" % wid, &"hook", &"R", (float(WeaponDefs.MV[wid].get("slash", WeaponDefs.MV[wid].get("sweep")).wu) + 40.0) / 1000.0)
		await _attack("%s_straight" % wid, &"straight", &"R", 0.16)
		c.weapon = {}
		Fight.weapon_changed.emit("")
		await _frames(3)
	for wid in ["pistol", "shotgun"]:
		c.equip_weapon(wid)
		@warning_ignore("int_as_enum_without_cast")
		await _hold("%s_idle_mid" % wid, func(): c.stance = 1)
		_report_weapon(wid)
		c.weapon = {}
		await _frames(3)
	# ── stim ──
	c.stims["shot"] = 2
	c.use_stim("shot")
	await _frames(30)
	await _shot("stim_mid")
	await _frames(40)
	# ── third person: the dressed body ──
	body.first_person = false
	cam3 = Camera3D.new()
	add_child(cam3)
	cam3.fov = 40.0
	cam3.look_at_from_position(p.global_position + Vector3(0.0, 1.25, -3.4), p.global_position + Vector3(0, 0.95, 0), Vector3.UP)
	cam3.current = true
	await _frames(8)
	await _shot("tp_default_front")
	c.equip_weapon("bat")
	await _frames(25)
	cam3.look_at_from_position(p.global_position + Vector3(2.2, 1.5, -2.4), p.global_position + Vector3(0, 1.1, 0), Vector3.UP)
	await _frames(4)
	await _shot("tp_bat_side")
	c.weapon = {}
	body.apply_look({ "skin": "#e0ac69", "hair": { "id": "twists", "color": "#4a3020" }, "top": { "id": "puffer_vest", "colors": { "R": "#c1121f" } },
			"bottom": { "id": "basketball_shorts" }, "shoes": { "id": "high_tops" }, "hands": { "id": "gloves" },
			"face": { "mood": "angry", "facial_hair": "beard", "scar": "cheek" } })
	body.apply_jewelry({ "neck": "cuban", "wristL": "iced_watch", "rings": "gold_rings", "face": "aviators" })
	cam3.look_at_from_position(p.global_position + Vector3(0.0, 1.3, -3.2), p.global_position + Vector3(0, 0.95, 0), Vector3.UP)
	await _frames(8)
	await _shot("tp_look2_front")
	body.apply_jewelry({ "head": "cap", "neck": "gold_chain" })
	body.apply_look({ "top": { "id": "tank" }, "bottom": { "id": "jeans" }, "shoes": { "id": "slides" } })
	cam3.look_at_from_position(p.global_position + Vector3(-1.6, 1.6, -1.4), p.global_position + Vector3(0, 1.45, 0), Vector3.UP)
	await _frames(8)
	await _shot("tp_look3_head")
	_log("bake ms (last) %.1f; missing clips: %s" % [KitBaker.last_bake_ms, arms._missing.keys()])
	var f := FileAccess.open(OUT + "log.txt", FileAccess.WRITE)
	f.store_string("\n".join(log_lines))
	f.close()
	get_tree().quit()


func _report_fists() -> void:
	var sk := body.skeleton
	var camx := p.camera.global_transform.affine_inverse()
	for s in ["L", "R"]:
		var hand := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("hand." + s))
		var fore := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("forearm." + s))
		var up := sk.global_transform * sk.get_bone_global_pose(sk.find_bone("upperarm." + s))
		_log("idle %s: shoulder %s elbow %s wrist %s (camera space); upper %.3f fore %.3f" % [s, _v(camx * up.origin), _v(camx * fore.origin),
				_v(camx * hand.origin), up.origin.distance_to(fore.origin), fore.origin.distance_to(hand.origin)])


func _report_weapon(wid: String) -> void:
	var held: Node3D = arms._held
	if held == null:
		_log("%s: NOT HELD" % wid)
		return
	var camx := p.camera.global_transform.affine_inverse()
	var g := held.global_transform
	var blade := (camx.basis * g.basis.z).normalized()          # weapons: blade / barrel along +Z
	var want := Vector3.ZERO
	if WeaponDefs.MV.has(wid):
		var idle: Array = WeaponDefs.MV[wid].idle[1]
		want = Vector3(idle[3], idle[4], idle[5]).normalized()
	_log("%s: grip at %s (camera space), blade dir %s, prototype %s, off by %.0f deg, scale %.2f" % [wid, _v(camx * g.origin), _v(blade), _v(want),
			rad_to_deg(blade.angle_to(want)) if want != Vector3.ZERO else 0.0, g.basis.get_scale().y])


func _v(v: Vector3) -> String:
	return "(%.3f, %.3f, %.3f)" % [v.x, v.y, v.z]


func _hold(tag: String, setup: Callable) -> void:
	setup.call()
	await _frames(24)
	await _shot(tag)


func _attack(tag: String, kind: StringName, hand: StringName, at_s: float) -> void:
	c.action = {}
	c.begin_attack(kind, hand, null, false)
	var t0 := Fight.now
	while Fight.now - t0 < at_s * 1000.0:
		await get_tree().process_frame
	var pk: Array = c.act_phase()
	_log("%s: phase %d k %.2f clip %s" % [tag, pk[0], pk[1], arms._pick(Fight.now)[0]])
	await _shot(tag)
	c.action = {}
	await _frames(20)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _shot(tag: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(OUT + "%s.png" % tag)
