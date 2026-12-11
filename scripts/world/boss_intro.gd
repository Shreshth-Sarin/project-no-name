extends Node3D
## Lil' Ronnie's intro (USA L01 boss court). NOT in the prototype as staged: the prototype's boss intros were a
## 3-shot camera move (startBossIntro); this one is scripted from Shreshth's brief (Dec 7):
##   Ronnie sits on the hood of the parked car, megaphone up, giving a speech to three goons who stand facing him.
##   You walk in → the camera shows the scene → Ronnie notices you ("HUH?!" pop) → his goons turn around → he jumps
##   off the car → everyone takes a fighting stance → the camera swings back into your eyes and the fight starts.
## Before you arrive (from area C) you can see and hear them through the fence: the speech loops on the megaphone.
## Skip: Space / Enter. A retry from the boss checkpoint skips it ("no intro this time").
##
## Shots are a list of { dur, cam: [from, to], look: [from, to], start, update, text } like the prototype's cutscenes
## (playCutscene / updateCutscene), timed in real seconds; poses use Enemy.cs_pose (state "cs").
## Unity / Unreal: a Timeline / Level Sequence, written as code so it can follow the level's layout.

signal finished

const SPEECH := [
	"LISTEN UP! FROM THE LIQUOR STORE TO THE LAUNDROMAT, EVERY CORNER ON SKID ROW PAYS RONNIE—",
	"YOU HEAR ME? NOBODY WALKS THIS BLOCK WITHOUT RONNIE'S SAY-SO—",
	"AND IF ANYBODY ASKS, YOU TELL 'EM RONNIE SAID—",
]

var level                       ## level_alley.gd
var ronnie: Enemy
var goons: Array = []           ## the three listeners
var car_xf := Transform3D()     ## the court car (seat and jump are worked out from it)
var seat := Vector3.ZERO        ## where Ronnie's hips sit
var face := Vector3.FORWARD     ## the way he faces during the speech (toward his goons)
var land := Vector3.ZERO        ## where he lands
var _shots: Array = []
var _i := -1
var _t := 0.0
var _cam: Camera3D
var _playing := false
var _done := false
var _squawk_t := 0.0
var _player_at := Vector3.ZERO
var _hips_y := 0.86
var _mega: MeshInstance3D       ## the megaphone, moved from his hip to his hand while he talks
var _mega_home: Node3D
var _mega_home_xf := Transform3D()
var _jump_from := Vector3.ZERO


## Places Ronnie on the car and his crew in front of him, all in cutscene state (not hittable, no AI).
func setup(lvl, boss: Enemy, crew: Array, car: Transform3D) -> void:
	level = lvl
	ronnie = boss
	goons = crew
	car_xf = car
	process_mode = Node.PROCESS_MODE_ALWAYS
	# the north hood (car local +Z) is 0.95 m up; he sits on its west half, facing west over the edge
	seat = car_xf * Vector3(-0.72, 0.95, 1.55)
	face = (car_xf.basis * Vector3(-1, 0, 0)).normalized()
	land = car_xf * Vector3(-1.95, 0.0, 1.75)
	_hips_y = _hips_height(ronnie)
	ronnie.global_position = Vector3(seat.x, 0.0, seat.z)
	ronnie.yaw = atan2(face.x, face.z)
	ronnie.y = seat.y - _hips_y + 0.06
	_cs(ronnie, _ronnie_speech)
	var side := face.cross(Vector3.UP).normalized()
	var spots := [face * 2.7 + side * 1.35, face * 3.05, face * 2.7 - side * 1.35]
	for i in goons.size():
		var g: Enemy = goons[i]
		var at: Vector3 = Vector3(seat.x, 0.0, seat.z) + spots[i]
		g.global_position = at
		var to := Vector3(seat.x, 0.0, seat.z) - at
		g.yaw = atan2(to.x, to.z)
		g.set_meta(&"nod", randf() * 6.0)
		_cs(g, _goon_listen)
	_grab_megaphone(true)


static func _hips_height(e: Enemy) -> float:
	var sk: Skeleton3D = e._sk
	if sk == null:
		return 0.92
	var hb := sk.find_bone("hips")
	return (sk.global_transform * sk.get_bone_global_rest(hb)).origin.y - e.global_position.y


func _cs(e: Enemy, pose: Callable) -> void:
	e.set_state("cs")
	e.cs_pose = pose
	e.cs_t0 = Fight.now
	e.atk = {}
	e.combo = []
	e.guarding = false


# ───────────── poses (upper-body space of the prototype humanoid: +Z forward, L hand x > 0) ─────────────

func _ronnie_speech(_e, t: float) -> Dictionary:
	var pump := sin(t * 7.0)
	return { legs = -1.35, knees = 1.35, lean = 0.06 + 0.05 * maxf(0.0, pump), twist = sin(t * 1.3) * 0.18,
			L = Vector3(0.05, 0.82, 0.3), R = Vector3(-0.34, 0.62 + 0.18 * pump, 0.32), ks = 16.0 }


func _ronnie_huh(_e, t: float) -> Dictionary:
	var k := clampf(t / 0.25, 0.0, 1.0)
	return { legs = -1.35, knees = 1.35, lean = lerpf(0.06, -0.2, k), twist = _twist_to_player(ronnie) * k,
			L = Vector3(0.26, 0.42, 0.22), R = Vector3(-0.3, 0.75, 0.2), ks = 18.0 }


func _ronnie_jump(_e, t: float) -> Dictionary:
	var k := clampf(t / 0.55, 0.0, 1.0)
	return { legs = lerpf(-1.35, -0.35, k), knees = lerpf(1.35, 0.6, k) if k < 1.0 else 0.0, lean = -0.1,
			L = Vector3(0.5, 0.95, 0.1), R = Vector3(-0.5, 0.95, 0.1), ks = 14.0 }


func _fight_stance(_e, t: float) -> Dictionary:
	var bob := sin(t * 9.0) * 0.02
	return { lean = 0.08, L = Vector3(0.1, 0.36 + bob, 0.36), R = Vector3(-0.1, 0.36 - bob, 0.36), ks = 12.0 }


func _goon_listen(e, t: float) -> Dictionary:
	var n: float = e.get_meta(&"nod", 0.0)
	var nod := maxf(0.0, sin(t * 2.2 + n)) * 0.12
	return { lean = nod, L = Vector3(-0.1, 0.5, 0.24), R = Vector3(0.1, 0.46, 0.27), ks = 8.0 }


@warning_ignore("unused_parameter")
func _goon_turn(e, t: float) -> Dictionary:
	var k := clampf(t / 0.35, 0.0, 1.0)
	return { lean = -0.06 * k, L = Vector3(0.12, 0.5, 0.25), R = Vector3(-0.12, 0.48, 0.25), ks = 10.0 }


func _twist_to_player(e: Enemy) -> float:
	var to: Vector3 = _player_at - e.global_position
	return clampf(Fight.wrap_angle(atan2(to.x, to.z) - e.yaw), -0.9, 0.9)


## The megaphone: from his hip to his mouth while he talks (bell pointing out in front of his face), back to the
## hip when he jumps down. It rides on the head bone, so it follows every nod.
const MEGA_FLIP := false        ## flip if the bell ends up facing his face

func _grab_megaphone(to_mouth: bool) -> void:
	var bb = ronnie.boss_body
	if bb == null or not bb.wears("prop/megaphone"):
		return
	if _mega == null:
		var names: Array = bb.manifest.items["prop/megaphone"].meshes.keys()
		_mega = bb._meshes.get(names[0])
		if _mega == null:
			return
		_mega_home = _mega.get_parent()
		_mega_home_xf = _mega.transform
	var head: BoneAttachment3D = null
	for ba: BoneAttachment3D in bb.skeleton.find_children("*", "BoneAttachment3D", false, false):
		if ba.bone_name == "head":
			head = ba
	if head == null:
		return
	if to_mouth and _mega.get_parent() != head:
		ronnie._vis.rotation = Vector3(0.0, ronnie.yaw, 0.0)
		ronnie._vis.position.y = ronnie.y
		var fwd := Vector3(sin(ronnie.yaw), 0.0, cos(ronnie.yaw))
		var aabb := _mega.get_aabb()
		var ax := 2 if aabb.size.z >= aabb.size.x and aabb.size.z >= aabb.size.y else (0 if aabb.size.x >= aabb.size.y else 1)
		var length := aabb.size[ax]
		var sc := _mega.global_basis.get_scale()
		var b := Basis.looking_at(-fwd if not MEGA_FLIP else fwd, Vector3.UP)      # local -Z -> forward
		if ax == 0:
			b = b * Basis(Vector3.UP, PI / 2.0)                                     # local +X -> ...
		elif ax == 1:
			b = b * Basis(Vector3.RIGHT, PI / 2.0)
		b = b.scaled(sc)
		var mouth := head.global_position + Vector3.UP * 0.1 * sc.y + fwd * 0.13 * sc.x
		var want := mouth + fwd * (length * sc.z * 0.5 + 0.02)
		var c := b * aabb.get_center()
		_mega.get_parent().remove_child(_mega)
		head.add_child(_mega)
		_mega.global_transform = Transform3D(b, want - c)
	elif not to_mouth and _mega.get_parent() != _mega_home:
		_mega.get_parent().remove_child(_mega)
		_mega_home.add_child(_mega)
		_mega.transform = _mega_home_xf


# ───────────── before the fight: the speech on loop ─────────────

func _process(_delta: float) -> void:
	if _done or ronnie == null or not is_instance_valid(ronnie):
		return
	if not _playing:
		if get_tree().paused:
			return
		var p := Fight.player
		if p == null:
			return
		var d := p.global_position.distance_to(ronnie.global_position)
		_squawk_t -= Fight.rdt
		if d < 22.0 and _squawk_t <= 0.0:              # the speech carries down the alley
			_squawk_t = randf_range(1.6, 2.6)
			Fight.play("megaphone", [])
		return
	_t += Fight.rdt
	var sh: Dictionary = _shots[_i]
	var k := clampf(_t / float(sh.dur), 0.0, 1.0)
	var e := -(cos(PI * k) - 1.0) / 2.0
	if sh.has("cam"):
		var pos: Vector3 = (sh.cam[0] as Vector3).lerp(sh.cam[1], e)
		var look: Vector3 = (sh.look[0] as Vector3).lerp(sh.look[1], e)
		_cam.global_transform = Transform3D(Basis.looking_at(look - pos, Vector3.UP), pos)
		_cam.fov = float(sh.get("fov", 52.0))
	if sh.has("update"):
		sh.update.call(k, _t)
	@warning_ignore("shadowed_variable_base_class")
	var tr := Fight.trauma * Fight.trauma
	var tt := Fight.real_ms() * 0.001
	_cam.rotation.x += sin(tt * 41.0) * tr * 0.04
	_cam.rotation.y += sin(tt * 37.0) * tr * 0.04
	if _t >= float(sh.dur):
		if sh.has("end"):
			sh.end.call()
		_next()


func _unhandled_input(event: InputEvent) -> void:
	if not _playing:
		return
	if event.is_action_pressed("guard") or event.is_action_pressed("ui_accept"):
		get_viewport().set_input_as_handled()
		skip()


# ───────────── the cutscene ─────────────

## You walked into the court: roll it.
func play() -> void:
	if _playing or _done:
		return
	_playing = true
	var p: Node3D = Fight.player
	_player_at = p.global_position
	Fight.cinematic = true
	Fight.drop_pending(ronnie)
	var c = Fight.combat
	if c:
		c.guard_held = false
		c.action = {}
		c.buffer = {}
		c.lock = null
	var body := p.get_node_or_null("Body")
	if body:
		body.first_person = false                    # the wide shots can see you at the gate
	_cam = Camera3D.new()
	_cam.name = "BossIntroCam"
	_cam.near = 0.05
	_cam.far = 120.0
	_cam.cull_mask = 0xFFFFF
	level.add_child(_cam)
	_cam.global_transform = p.camera.global_transform
	_cam.current = true
	var fill := OmniLight3D.new()
	fill.light_color = Color(1.0, 0.9, 0.8)
	fill.light_energy = 1.2
	fill.omni_range = 5.0
	fill.position = Vector3(0.3, 0.2, 0.0)
	_cam.add_child(fill)
	Audio.music_lowpass(700.0, 0.3, 3200.0)
	Audio.duck(0.4, 3000.0)
	var head := ronnie.global_position + Vector3.UP * (ronnie.y + _hips_y + 0.75)
	var crew_mid := Vector3.ZERO
	for g in goons:
		crew_mid += g.global_position
	crew_mid /= maxf(1.0, goons.size())
	var mid := (head + crew_mid + Vector3.UP * 1.2) * 0.5
	var to_p := (_player_at - ronnie.global_position)
	to_p.y = 0.0
	to_p = to_p.normalized()
	var side := to_p.cross(Vector3.UP).normalized()
	var gate_cam := _player_at + Vector3.UP * 2.3 + (ronnie.global_position - _player_at).normalized() * -0.6 + side * 0.4
	_ctx = { head = head, mid = mid, to_p = to_p, side = side, gate_cam = gate_cam }
	_shots = [
		# 1 · the speech, from over your shoulder at the gate: a slow push in
		{ dur = 3.4, cam = [gate_cam, gate_cam.lerp(mid, 0.45) + Vector3.UP * -0.45], look = [mid + Vector3.UP * 0.2, mid],
			fov = 50.0, start = _s1_start },
		# 2 · he notices you: HUH?!
		{ dur = 1.5, cam = [head + to_p * 1.9 + Vector3.UP * 0.15 + side * 0.35, head + to_p * 1.5 + Vector3.UP * 0.1 + side * 0.3],
			look = [head, head + Vector3.UP * 0.05], fov = 46.0, start = _s2_start },
		# 3 · over his shoulder: the crew turns around to face you
		{ dur = 1.45, cam = [head - to_p * 1.7 + Vector3.UP * 0.7 - side * 0.8, head - to_p * 1.95 + Vector3.UP * 0.8 - side * 0.95],
			look = [_player_at + Vector3.UP * 1.3, _player_at + Vector3.UP * 1.2], fov = 55.0, start = _s3_start },
		# 4 · he jumps off the hood
		{ dur = 1.25, cam = [car_xf * Vector3(0.7, 1.45, 5.4), car_xf * Vector3(0.4, 1.3, 5.0)],
			look = [seat + Vector3.UP * 0.5, land.lerp(seat, 0.4) + Vector3.UP * 0.8], fov = 50.0,
			start = _s4_start, update = _s4_update },
		# 5 · everyone squares up; the camera swings back into your eyes
		{ dur = 1.15, start = _s5_start, update = _s5_update },
	]
	# face the player toward the boss for the swing back
	var tb := ronnie.global_position - p.global_position
	p.set_facing(atan2(-tb.x, -tb.z))
	_i = -1
	_next()


var _ctx := {}
var _from_xf := Transform3D()
var _from_fov := 52.0


func _s1_start() -> void:
	Fight.subtitle.emit(SPEECH.pick_random())
	Fight.play("megaphone", [])
	get_tree().create_timer(1.7, true, false, true).timeout.connect(_squawk_again)


func _squawk_again() -> void:
	if _playing and _i == 0:
		Fight.play("megaphone", [])


func _s2_start() -> void:
	Fight.subtitle.emit("")
	Fight.play("rewind")
	get_tree().create_timer(0.18, true, false, true).timeout.connect(_huh)


func _huh() -> void:
	if not _playing:
		return
	_cs(ronnie, _ronnie_huh)
	Fight.emote.emit(ronnie, "HUH?!", "big")
	Fight.play("huh")
	Fight.shake(0.25)


func _s3_start() -> void:
	Fight.subtitle.emit("WHO LET THIS NOBODY ON MY BLOCK?!")
	for j in goons.size():
		get_tree().create_timer(0.12 * j, true, false, true).timeout.connect(_turn_goon.bind(goons[j]))


func _turn_goon(g: Enemy) -> void:
	if not is_instance_valid(g) or not _playing:
		return
	var to: Vector3 = _player_at - g.global_position
	var to_yaw := g.yaw + Fight.wrap_angle(atan2(to.x, to.z) - g.yaw)
	_cs(g, _goon_turn)
	var tw := create_tween()
	tw.tween_property(g, "yaw", to_yaw, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	Fight.emote.emit(g, "?!", "small")


func _s4_start() -> void:
	Fight.subtitle.emit("GET HIM!")
	_jump_from = Vector3(seat.x, 0.0, seat.z)
	_cs(ronnie, _ronnie_jump)
	_grab_megaphone(false)


func _s4_update(k: float, _tt: float) -> void:
	var u := clampf((k - 0.08) / 0.55, 0.0, 1.0)
	ronnie.global_position = _jump_from.lerp(Vector3(land.x, 0.0, land.z), u)
	var to2 := _player_at - ronnie.global_position
	ronnie.yaw = lerp_angle(ronnie.yaw, atan2(to2.x, to2.z), minf(1.0, Fight.rdt * 8.0))
	ronnie.y = lerpf(seat.y - _hips_y + 0.06, 0.0, u * u) + sin(u * PI) * 0.7
	if u >= 1.0 and not ronnie.get_meta(&"landed", false):
		ronnie.set_meta(&"landed", true)
		ronnie.y = 0.0
		Fight.play("thud")
		Fight.shake(0.6)
		Fight.sparks(ronnie.global_position + Vector3.UP * 0.1, Color("#b9b9b9"), 18, 4.0, 2.0)
		_cs(ronnie, _fight_stance)
		for g in goons:
			if is_instance_valid(g):
				_cs(g, _fight_stance)


func _s5_start() -> void:
	Fight.subtitle.emit("")
	Fight.banner(level.boss_name, level.boss_sub)
	_from_xf = _cam.global_transform
	_from_fov = _cam.fov


func _s5_update(k: float, _tt: float) -> void:
	var e2 := 1.0 - pow(1.0 - k, 3.0)
	var to_xf: Transform3D = Fight.player.camera.global_transform
	_cam.global_transform = Transform3D(_from_xf.basis.slerp(to_xf.basis, e2).orthonormalized(), _from_xf.origin.lerp(to_xf.origin, e2))
	_cam.fov = lerpf(_from_fov, Fight.player.camera.fov, e2)


func _next() -> void:
	_i += 1
	_t = 0.0
	if _i >= _shots.size():
		_end()
		return
	var sh: Dictionary = _shots[_i]
	if sh.has("start"):
		sh.start.call()


func skip() -> void:
	if not _playing:
		return
	_grab_megaphone(false)
	ronnie.global_position = Vector3(land.x, 0.0, land.z)
	ronnie.y = 0.0
	for g in goons:
		if is_instance_valid(g):
			var to: Vector3 = _player_at - g.global_position
			g.yaw = atan2(to.x, to.z)
	Fight.banner(level.boss_name, level.boss_sub)
	_end()


func _end() -> void:
	_playing = false
	_done = true
	Fight.subtitle.emit("")
	if _cam:
		Fight.player.camera.current = true
		_cam.queue_free()
		_cam = null
	var body := Fight.player.get_node_or_null("Body")
	if body:
		body.first_person = true
	Fight.cinematic = false
	release()
	finished.emit()


## Retry at the boss: no speech, no cutscene; they are already squared up where the fight starts.
func skip_to_fight() -> void:
	_done = true
	_grab_megaphone(false)
	ronnie.global_position = Vector3(land.x, 0.0, land.z)
	ronnie.y = 0.0
	_cs(ronnie, _fight_stance)
	var p: Node3D = Fight.player
	for g in goons:
		if is_instance_valid(g):
			var to: Vector3 = (p.global_position if p else g.global_position) - g.global_position
			g.yaw = atan2(to.x, to.z)
			_cs(g, _fight_stance)


## Hands the enemies to their AI: Ronnie stalks you, the crew joins the horde (attack tokens).
func release() -> void:
	_done = true
	_grab_megaphone(false)
	if is_instance_valid(ronnie):
		ronnie.cs_pose = Callable()
		ronnie.y = 0.0
		ronnie.set_state("stalk")
		ronnie.next_atk_t = Fight.now + 1300.0
	for g in goons:
		if is_instance_valid(g):
			g.cs_pose = Callable()
			g.y = 0.0
			g.token = false
			g.set_state("approach")
			g.next_atk_t = Fight.now + randf_range(600.0, 1400.0)
