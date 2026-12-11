class_name HitFX
extends Node3D
## Impact and parry flashes (Dec 7). Short-lived additive billboards on top of GoreFX's sparks and blood:
##   impact(pos, dir, kind)   kind: "light" (straight, gunshot), "heavy" (hook, throw, wall splat), "blade" (knife,
##                            katana), "blunt" (bat), "block" (a guard soaked it)
##   parry(pos, big)          big = parry chain of 3+ (gold, bigger, more streaks)
## Pieces: a jagged hit star (pops in, holds through the hitstop, then shrinks away), a shock ring that expands, and
## streaks (thin quads stretched along their velocity). Timing runs on the fight clock (Fight.now), so everything
## freezes with the hitstop and slows with slow-mo, like the prototype's sparks.
## Created by level_alley / spar_arena next to GoreFX; reach it through Fight.hitfx (null-safe: Fight.impact()).

const POOL := 48
const SHADER := preload("res://shaders/fx/hit_fx.gdshader")
const SHADER_MIX := preload("res://shaders/fx/hit_fx_mix.gdshader")
const BLOOD := Color(0.55, 0.03, 0.06)
const PARRY_COL := Color("#ffe14d")
const PARRY_BIG := Color("#ffb000")

var _quad: QuadMesh
var _mats := {}                  ## texture name -> ShaderMaterial
var _items: Array = []           ## active { mi, type, t0, life, pos, vel, s0, s1, rot, col, grav }
var _free: Array[MeshInstance3D] = []
var _last_now := 0.0


func _enter_tree() -> void:
	Fight.hitfx = self


func _exit_tree() -> void:
	if Fight.hitfx == self:
		Fight.hitfx = null


func _ready() -> void:
	_quad = QuadMesh.new()
	_quad.size = Vector2.ONE
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	_mats.star = _mat(_star_tex(rng, 9, 0.5))
	_mats.star2 = _mat(_star_tex(rng, 6, 0.75))
	_mats.ring = _mat(_ring_tex())
	_mats.streak = _mat(_streak_tex())
	_mats.blood = _mat(_splash_tex(rng), true)
	_mats.drop = _mat(_streak_tex(), true)
	for i in POOL:
		var mi := MeshInstance3D.new()
		mi.mesh = _quad
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visible = false
		mi.extra_cull_margin = 4.0
		add_child(mi)
		_free.append(mi)
	_last_now = Fight.now


func impact(pos: Vector3, dir: Vector3, kind := "light") -> void:
	if kind != "block":
		_blood(pos, dir, 1.4 if kind in ["heavy", "blunt", "blade"] else 1.0)
	match kind:
		"block":
			_spawn("star2", pos, Vector3.ZERO, 0.22, 0.34, 0.1, Color(0.75, 0.82, 1.0, 0.8))
			_streaks(pos, dir, 4, 2.5, 0.12, Color(0.8, 0.85, 1.0, 0.9), 0.5)
		"heavy":
			_spawn("star", pos, Vector3.ZERO, 0.42, 0.62, 0.14, Color(1.0, 0.93, 0.8, 1.0))
			_spawn("ring", pos, Vector3.ZERO, 0.2, 0.75, 0.16, Color(1.0, 0.85, 0.7, 0.55))
			_streaks(pos, dir, 7, 4.5, 0.16, Color(1.0, 0.9, 0.7, 1.0), 0.6)
		"blade":
			_spawn("star2", pos, Vector3.ZERO, 0.32, 0.5, 0.11, Color(1.0, 0.95, 0.95, 1.0))
			_streaks(pos, dir, 6, 6.0, 0.12, Color(1.0, 0.75, 0.75, 1.0), 0.9)
		"blunt":
			_spawn("star", pos, Vector3.ZERO, 0.45, 0.7, 0.15, Color(1.0, 0.9, 0.75, 1.0))
			_spawn("ring", pos, Vector3.ZERO, 0.25, 0.9, 0.18, Color(1.0, 0.8, 0.6, 0.6))
			_streaks(pos, dir, 6, 4.0, 0.15, Color(1.0, 0.85, 0.6, 1.0), 0.5)
		_:
			_spawn("star2", pos, Vector3.ZERO, 0.28, 0.42, 0.1, Color(1.0, 0.95, 0.85, 0.95))
			_streaks(pos, dir, 4, 3.5, 0.11, Color(1.0, 0.92, 0.75, 1.0), 0.6)


func parry(pos: Vector3, big := false) -> void:
	var col := PARRY_BIG if big else PARRY_COL
	var k := 1.2 if big else 1.0
	_spawn("star", pos, Vector3.ZERO, 0.5 * k, 0.95 * k, 0.2, Color(1.0, 1.0, 0.9, 1.0))
	_spawn("star2", pos, Vector3.ZERO, 0.4 * k, 0.7 * k, 0.16, Color(col, 1.0))
	_spawn("ring", pos, Vector3.ZERO, 0.15, 1.2 * k, 0.24, Color(col, 0.9))
	if big:
		_spawn("ring", pos, Vector3.ZERO, 0.1, 1.5, 0.32, Color(1.0, 0.95, 0.8, 0.5))
	_streaks(pos, Vector3.ZERO, 14 if big else 10, 6.5 * k, 0.2, Color(col, 1.0), 0.0)


## Blood splash on a flesh hit (Dec 7): a splat that bursts open and fades, plus a few red drops thrown along the
## hit direction that fall. Off with the gore setting.
func _blood(pos: Vector3, dir: Vector3, k: float) -> void:
	if not GameData.cfg_get("gore"):
		return
	_spawn("blood", pos + dir.normalized() * 0.05, Vector3.ZERO, 0.18 * k, 0.5 * k, 0.32, Color(BLOOD, 0.95))
	var d := dir.normalized() if dir.length() > 0.01 else Vector3.ZERO
	for i in roundi(4 * k):
		var v := (Vector3(randf_range(-1, 1), randf_range(0.0, 1.2), randf_range(-1, 1)).normalized() * 0.5 + d).normalized()
		_spawn("drop", pos, v * randf_range(2.0, 4.5), 0.05, 0.035, randf_range(0.25, 0.4), Color(BLOOD, 1.0), 9.0)


## n streaks flying out of pos: biased along dir (bias 0 = all round, 1 = a tight cone).
func _streaks(pos: Vector3, dir: Vector3, n: int, spd: float, life: float, col: Color, bias: float) -> void:
	var d := dir.normalized() if dir.length() > 0.01 else Vector3.ZERO
	for i in n:
		var v := Vector3(randf_range(-1, 1), randf_range(-0.5, 1.0), randf_range(-1, 1)).normalized()
		if d != Vector3.ZERO:
			v = (v * (1.0 - bias) + d * bias).normalized()
		_spawn("streak", pos, v * spd * randf_range(0.6, 1.25), 0.05, 0.03, life * randf_range(0.7, 1.2), col, 6.0)


func _spawn(tex: String, pos: Vector3, vel: Vector3, s0: float, s1: float, life: float, col: Color, grav := 0.0) -> void:
	var mi: MeshInstance3D
	if _free.is_empty():
		var oldest: Dictionary = _items.pop_front()       # pool full: recycle the oldest flash
		mi = oldest.mi
	else:
		mi = _free.pop_back()
	mi.material_override = _mats[tex]
	mi.visible = true
	_items.append({ mi = mi, type = tex, t0 = Fight.now, life = life * 1000.0, pos = pos, vel = vel, s0 = s0, s1 = s1,
			rot = randf() * TAU, col = col, grav = grav })
	_place(_items.back(), 0.0)


func _process(_delta: float) -> void:
	var dt := clampf((Fight.now - _last_now) / 1000.0, 0.0, 0.1)
	_last_now = Fight.now
	for i in range(_items.size() - 1, -1, -1):
		var it: Dictionary = _items[i]
		var k: float = (Fight.now - it.t0) / it.life
		if k >= 1.0:
			it.mi.visible = false
			_free.append(it.mi)
			_items.remove_at(i)
			continue
		if it.type == "streak" or it.type == "drop":
			it.vel.y -= it.grav * dt
			it.pos += it.vel * dt
		_place(it, k)


func _place(it: Dictionary, k: float) -> void:
	var cam := get_viewport().get_camera_3d()
	if cam == null:
		return
	var mi: MeshInstance3D = it.mi
	var to_cam: Vector3 = (cam.global_position - it.pos).normalized()
	var a := 1.0
	var s: float
	if it.type == "streak" or it.type == "drop":
		var v: Vector3 = it.vel
		var spd := v.length()
		var along := v / spd if spd > 0.01 else cam.global_basis.x
		var side := along.cross(to_cam).normalized()
		if side.length() < 0.5:
			side = cam.global_basis.y
		@warning_ignore("shadowed_global_identifier")
		var len := clampf(spd * 0.045, 0.06, 0.45) * (1.0 - k * 0.5)
		var wid: float = it.s1
		var b := Basis(along * len, side * wid, to_cam)
		mi.global_transform = Transform3D(b, it.pos)
		a = 1.0 - k * k
	else:
		if it.type == "ring":
			s = lerpf(it.s0, it.s1, 1.0 - pow(1.0 - k, 2.5))
			a = 1.0 - k
		elif it.type == "blood":
			s = lerpf(it.s0, it.s1, 1.0 - pow(1.0 - minf(1.0, k / 0.35), 3.0))
			a = 1.0 - maxf(0.0, (k - 0.4) / 0.6)
		else:
			# star: snaps open in the first fifth of its life, then shrinks and fades
			s = lerpf(it.s0, it.s1, minf(1.0, k / 0.2)) * (1.0 - maxf(0.0, k - 0.35) * 0.9)
			a = 1.0 - maxf(0.0, (k - 0.3) / 0.7)
		var up := cam.global_basis.y
		var right := up.cross(to_cam).normalized()
		up = to_cam.cross(right).normalized()
		var b := Basis(right, up, to_cam).rotated(to_cam, it.rot) * Basis.from_scale(Vector3(s, s, 1.0))
		mi.global_transform = Transform3D(b, it.pos)
	var c: Color = it.col
	mi.set_instance_shader_parameter(&"tint", Color(c.r, c.g, c.b, c.a * a))


func _mat(t: Texture2D, mix := false) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SHADER_MIX if mix else SHADER
	m.set_shader_parameter(&"tex", t)
	m.render_priority = 10
	return m


## A jagged star: n spikes of random length around a hot core (64 px, hard pixels).
static func _star_tex(rng: RandomNumberGenerator, n: int, core: float) -> ImageTexture:
	const N := 64
	var spikes := []
	for i in n:
		spikes.append([TAU * (i + rng.randf_range(-0.25, 0.25)) / n, rng.randf_range(0.55, 1.0), rng.randf_range(0.1, 0.18)])
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for y in N:
		for x in N:
			var p := (Vector2(x + 0.5, y + 0.5) / N - Vector2(0.5, 0.5)) * 2.0
			var r := p.length()
			var th := atan2(p.y, p.x)
			var reach := core * 0.42
			for sp in spikes:
				var dth := absf(wrapf(th - sp[0], -PI, PI))
				reach = maxf(reach, sp[1] * maxf(0.0, 1.0 - dth / sp[2]))
			var a := clampf((reach - r) / 0.08, 0.0, 1.0)
			var hot := clampf(1.0 - r / maxf(core, 0.05), 0.0, 1.0)
			var col := Color(1.0, lerpf(0.8, 1.0, hot), lerpf(0.55, 1.0, hot))
			img.set_pixel(x, y, Color(col, a * lerpf(0.75, 1.0, hot)))
	return ImageTexture.create_from_image(img)


## A splash: a lumpy centre with droplets thrown out all round (64 px, thresholded metaballs, hard pixels).
static func _splash_tex(rng: RandomNumberGenerator) -> ImageTexture:
	const N := 64
	var c := Vector2(N, N) * 0.5
	var balls := []
	for i in 6:
		balls.append([c + Vector2(rng.randf_range(-6, 6), rng.randf_range(-6, 6)), rng.randf_range(4.0, 7.0)])
	for i in 18:
		var a := rng.randf() * TAU
		var d := rng.randf_range(10.0, 28.0)
		balls.append([c + Vector2(cos(a), sin(a)) * d, rng.randf_range(1.0, 3.2) * (1.2 - d / 30.0)])
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for y in N:
		for x in N:
			var p := Vector2(x + 0.5, y + 0.5)
			var f := 0.0
			for b in balls:
				f += (b[1] * b[1]) / maxf(p.distance_squared_to(b[0]), 0.01)
			if f < 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
			else:
				var e := clampf((f - 1.0) / 1.5, 0.0, 1.0)
				img.set_pixel(x, y, Color(Color(0.45, 0.45, 0.45).lerp(Color.WHITE, e), lerpf(0.75, 1.0, e)))
	return ImageTexture.create_from_image(img)


static func _ring_tex() -> ImageTexture:
	const N := 64
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	for y in N:
		for x in N:
			var r := (Vector2(x + 0.5, y + 0.5) / N - Vector2(0.5, 0.5)).length() * 2.0
			var a := clampf(1.0 - absf(r - 0.86) / 0.1, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)


static func _streak_tex() -> ImageTexture:
	const W := 32
	const H := 8
	var img := Image.create(W, H, false, Image.FORMAT_RGBA8)
	for y in H:
		for x in W:
			var u := (x + 0.5) / W * 2.0 - 1.0
			var v := (y + 0.5) / H * 2.0 - 1.0
			var a := clampf((1.0 - u * u) * (1.0 - v * v * 1.2), 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a))
	return ImageTexture.create_from_image(img)
