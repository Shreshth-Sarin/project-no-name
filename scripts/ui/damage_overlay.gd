class_name DamageOverlay
extends Control
## Damage on the screen (Dec 7). Sits under the combat HUD (show_behind_parent), so bars and markers stay readable.
##
##  - Hit flash: every time your health drops, red rushes in from the screen edges and fades (hurt_vignette shader).
##    Bigger hits flash harder.
##  - Wound blood: each hit also leaves blood on the lens near the edges, and it stays. It is tied to the health you
##    lost: healing (a SHOT, a PATCH ticking, a restart) wipes the oldest blood first, so full health = clean screen.
##    The vignette's dark rim follows missing health the same way, and pulses under 35 HP (prototype #hurt).
##  - Spray: blood from close kills / getting shot (Fight.screen_splat) is temporary and fades in ~2 s, as before.
## The splats are small procedural textures drawn big with nearest filtering, so they look PS2-chunky.
## Watches the player's health itself, so any source of damage or healing works without extra calls.

const MAX_WOUNDS := 16
const SPLAT_TEX := 6
const SHADER := preload("res://shaders/ui/hurt_vignette.gdshader")

var _vig: ColorRect
var _mat: ShaderMaterial
var _tex: Array[ImageTexture] = []
var _wounds: Array = []         ## { tex, pos (0..1), size px, rot, hp (share it stands for), left (hp still on it), born }
var _spray: Array = []          ## { tex, pos, size, rot, born }
var _spray_a := 0.0
var _flash := 0.0
var _sweep := 1.0
var _last_hp := -1.0
var _combat: Node


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	show_behind_parent = true
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_vig = ColorRect.new()
	_vig.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_vig.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_vig.material = _mat
	add_child(_vig)
	_vig.show_behind_parent = false
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in SPLAT_TEX:
		_tex.append(_make_splat(rng, i))
	Fight.screen_splat.connect(_add_spray)


func _process(_delta: float) -> void:
	var rdt := Fight.rdt
	var c = Fight.combat
	if c != _combat:                                # new scene / player: start clean
		_combat = c
		_wounds.clear()
		_spray.clear()
		_flash = 0.0
		_last_hp = float(c.hp) if c else -1.0
	var hp := float(c.hp) if c and is_instance_valid(c) else 100.0
	if _last_hp >= 0.0:
		if hp < _last_hp - 0.01:
			_on_damage(_last_hp - hp)
		elif hp > _last_hp + 0.01:
			_on_heal(hp - _last_hp)
	_last_hp = hp
	_flash *= exp(-rdt * 3.2)
	_sweep = minf(1.0, _sweep + rdt / 0.38)
	_spray_a = maxf(0.0, _spray_a - rdt * 0.45)
	if _spray_a <= 0.0:
		_spray.clear()
	for w in _wounds:
		w.shown = Fight.damp(w.shown, clampf(w.left / maxf(w.hp, 0.01), 0.0, 1.0), 6.0, rdt)
	_wounds = _wounds.filter(func(w): return w.left > 0.01 or w.shown > 0.02)
	var now := Fight.real_ms()
	var low := 0.0
	if c and is_instance_valid(c) and hp < 35.0 and not c.dead:
		low = 0.65 + 0.35 * sin(now * 0.008)
	_mat.set_shader_parameter(&"flash", _flash)
	_mat.set_shader_parameter(&"sweep", _sweep)
	_mat.set_shader_parameter(&"wound", clampf((100.0 - hp) / 100.0, 0.0, 1.0))
	_mat.set_shader_parameter(&"low", low)
	_mat.set_shader_parameter(&"time", now * 0.001)
	_mat.set_shader_parameter(&"screen", size)
	_vig.visible = not Fight.cinematic or _flash > 0.01
	queue_redraw()


func _on_damage(d: float) -> void:
	_flash = clampf(maxf(_flash, 0.55 + d / 30.0), 0.0, 1.0)
	_sweep = 0.0
	var n := 1 if d < 12.0 else (2 if d < 22.0 else 3)
	for i in n:
		if _wounds.size() >= MAX_WOUNDS:              # full: thicken an existing splat instead of adding one
			var w: Dictionary = _wounds[randi() % _wounds.size()]
			w.hp += d / n
			w.left += d / n
			continue
		_wounds.append({ tex = _tex.pick_random(), pos = _edge_spot(), size = randf_range(170.0, 280.0) * (0.85 + d / 60.0),
				rot = randf_range(-0.4, 0.4), hp = d / n, left = d / n, shown = 0.0, born = Fight.real_ms(), flip = randf() < 0.5 })


## Healing wipes the oldest blood first.
func _on_heal(h: float) -> void:
	for w in _wounds:
		if h <= 0.0:
			break
		var take := minf(h, w.left)
		w.left -= take
		h -= take


func _add_spray(k: float) -> void:
	var n := roundi(1.0 + k * 3.0)
	for i in n:
		_spray.append({ tex = _tex.pick_random(), pos = Vector2(randf_range(0.08, 0.92), randf_range(0.08, 0.75)),
				size = randf_range(120.0, 240.0) * (0.6 + k), rot = randf_range(-0.6, 0.6), flip = randf() < 0.5 })
	_spray_a = minf(1.0, _spray_a + 0.4 + k * 0.4)


## Somewhere near an edge (left / right bands mostly, some top / bottom), keeping the middle clear.
static func _edge_spot() -> Vector2:
	var r := randf()
	if r < 0.38:
		return Vector2(randf_range(0.0, 0.2), randf_range(0.05, 0.95))
	if r < 0.76:
		return Vector2(randf_range(0.8, 1.0), randf_range(0.05, 0.95))
	if r < 0.9:
		return Vector2(randf_range(0.1, 0.9), randf_range(0.0, 0.14))
	return Vector2(randf_range(0.1, 0.9), randf_range(0.86, 1.0))


func _draw() -> void:
	var sz := size
	var now := Fight.real_ms()
	for w in _wounds:
		var pop := clampf((now - w.born) / 90.0, 0.0, 1.0)
		_splat(w.tex, w.pos * sz, w.size * lerpf(0.6, 1.0, pop), w.rot, w.flip, Color(1, 1, 1, 0.82 * w.shown * pop))
	for s in _spray:
		_splat(s.tex, s.pos * sz, s.size, s.rot, s.flip, Color(1, 1, 1, 0.8 * _spray_a))


func _splat(t: Texture2D, at: Vector2, px: float, rot: float, flip: bool, mod: Color) -> void:
	if mod.a <= 0.005:
		return
	draw_set_transform(at, rot, Vector2(-1.0 if flip else 1.0, 1.0))
	draw_texture_rect(t, Rect2(Vector2(-px, -px) * 0.5, Vector2(px, px)), false, mod)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


## A 64 px blood splat (metaball field, thresholded): a small lumpy core, droplet tendrils thrown out in one direction,
## fine speckle, 1-2 drips running down. Darker at the rim, a few wet glints inside.
static func _make_splat(rng: RandomNumberGenerator, idx: int) -> ImageTexture:
	const N := 64
	var c := Vector2(N * 0.5, N * 0.44)
	var dir := rng.randf() * TAU
	var balls := []                                            # [centre, radius]
	for i in 4 + idx % 3:
		var off := Vector2(cos(dir), sin(dir)) * rng.randf_range(-3.0, 6.0) + Vector2(rng.randf_range(-3, 3), rng.randf_range(-3, 3))
		balls.append([c + off, rng.randf_range(3.0, 6.5)])
	for t in 5 + idx % 4:                                       # tendrils of shrinking droplets
		var a := dir + rng.randf_range(-1.1, 1.1)
		var d := rng.randf_range(7.0, 10.0)
		var r := rng.randf_range(2.0, 3.0)
		for k in rng.randi_range(3, 6):
			balls.append([c + Vector2(cos(a), sin(a)) * d, r])
			d += rng.randf_range(3.0, 6.0)
			r *= rng.randf_range(0.6, 0.85)
			a += rng.randf_range(-0.15, 0.15)
	for i in 14:                                               # speckle
		var a2 := rng.randf() * TAU
		balls.append([c + Vector2(cos(a2), sin(a2)) * rng.randf_range(8.0, 29.0), rng.randf_range(0.5, 1.1)])
	var drips := []
	for i in 1 + idx % 2:
		drips.append([c.x + rng.randf_range(-5, 5), c.y + 2.0, rng.randf_range(0.9, 1.6), rng.randf_range(10.0, 24.0)])
	var img := Image.create(N, N, false, Image.FORMAT_RGBA8)
	var base := Color(0.5, 0.02, 0.05)
	var dark := Color(0.2, 0.0, 0.02)
	for y in N:
		for x in N:
			var p := Vector2(x + 0.5, y + 0.5)
			var f := 0.0
			for b in balls:
				var dd: float = p.distance_squared_to(b[0])
				f += (b[1] * b[1]) / maxf(dd, 0.01)
			for dr in drips:
				if y >= dr[1] and y <= dr[1] + dr[3] and absf(p.x - dr[0]) < dr[2]:
					f += 1.2
				f += (dr[2] * dr[2] * 2.2) / maxf(p.distance_squared_to(Vector2(dr[0], dr[1] + dr[3])), 0.01)
			if f < 1.0:
				img.set_pixel(x, y, Color(0, 0, 0, 0))
				continue
			var edge := clampf((f - 1.0) / 1.4, 0.0, 1.0)            # 0 at the rim, 1 inside
			var col := dark.lerp(base, edge)
			if edge > 0.75 and rng.randf() < 0.05:
				col = col.lerp(Color(0.8, 0.25, 0.25), 0.45)          # wet glints
			img.set_pixel(x, y, Color(col, lerpf(0.7, 0.95, edge)))
	return ImageTexture.create_from_image(img)
