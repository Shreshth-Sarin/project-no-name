class_name CombatHUD
extends Control
## The fight HUD, drawn crisp over the PS2 image. Port of index.html #hud + game.js updateHUD() / updateIndicators():
##   crosshair, stance rows with the threat marker, timing readout, callouts, banner, health / posture bars, boss bar,
##   practice stats, enemy attack markers (arrow = hook side, diamond = straight, red ring = unblockable),
##   enemy guard bar, off-screen attack arrows, lock-on mark, hit flash and hurt vignette.
##   Dec 5: cash counter with pickup pops (top right), stim slots with counts and keys (bottom right), buff timers.
## Everything is drawn in _draw() — no child nodes — so the layout numbers below are the prototype's CSS pixels.
##
## Needs: a PS2View in the scene (group "ps2_view") for projecting 3D points to the screen.

const PAPER := Color("#f2ead8")
const HOT := Color("#ff2340")
const WARN := Color("#ffb000")
const GOOD := Color("#ffe14d")
const BAD_TXT := Color("#ff6b7d")
const EH := [0.70, 0.33, -0.03]
const ARROW := [Vector2(-0.11, 0.18), Vector2(0.14, 0.0), Vector2(-0.11, -0.18), Vector2(-0.04, 0.0)]
const DIAMOND := [Vector2(0.0, 0.17), Vector2(0.13, 0.0), Vector2(0.0, -0.17), Vector2(-0.13, 0.0)]

var font: Font
var _callout := { text = "", style = "", t0 = -1e9 }
var _readout := { text = "", style = "", t0 = -1e9 }
var _banner := { title = "", sub = "", t0 = -1e9 }
var _hurt_tex: GradientTexture2D
var _view: PS2View
var _bars := 0.0               ## letterbox amount during a cinematic (0..1)
var _pops: Array = []          ## { text, color, t0 } pickup pops under the cash counter


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	font = ThemeDB.fallback_font
	Fight.callout_shown.connect(func(t, s): _callout = { text = t, style = s, t0 = Fight.real_ms() })
	Fight.readout_shown.connect(func(t, s): _readout = { text = t, style = s, t0 = Fight.real_ms() })
	Fight.banner_shown.connect(func(t, s): _banner = { title = t, sub = s, t0 = Fight.real_ms() })
	Fight.picked_up.connect(func(t, col): _pops.append({ text = t, color = col, t0 = Fight.real_ms() }))
	var g := Gradient.new()
	g.set_color(0, Color(0, 0, 0, 0))
	g.set_color(1, Color(0.78, 0, 0.08, 0.75))
	g.add_point(0.45, Color(0, 0, 0, 0))
	_hurt_tex = GradientTexture2D.new()
	_hurt_tex.gradient = g
	_hurt_tex.fill = GradientTexture2D.FILL_RADIAL
	_hurt_tex.fill_from = Vector2(0.5, 0.5)
	_hurt_tex.fill_to = Vector2(1.0, 1.0)


func _process(_delta: float) -> void:
	if _view == null or not is_instance_valid(_view):
		_view = get_tree().get_first_node_in_group(&"ps2_view") as PS2View
	_bars = Fight.damp(_bars, 1.0 if Fight.cinematic else 0.0, 10.0, Fight.rdt)
	queue_redraw()


func _draw() -> void:
	var c := Fight.combat as PlayerCombat
	if c == null or (Fight.enemies.is_empty() and Fight.mode != "story"):   # hideout: no fight HUD; levels keep it between waves
		return
	var sz := size
	var mid := sz * 0.5
	var now := Fight.now
	if Fight.cinematic or _bars > 0.01:
		# cinematic: letterbox bars (prototype #letterbox: 11 % of the height each), callout and flash only
		var bh := sz.y * 0.11 * _bars
		draw_rect(Rect2(0, 0, sz.x, bh), Color.BLACK)
		draw_rect(Rect2(0, sz.y - bh, sz.x, bh), Color.BLACK)
		if Fight.cinematic:
			_draw_callout(sz, mid)
			if Fight.flash > 0.005:
				draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, Fight.flash))
			return
	_draw_markers()
	# crosshair
	draw_circle(mid, 3.5, Color(0, 0, 0, 0.55))
	draw_circle(mid, 2.0, Color(1, 1, 1, 0.75))
	# stance rows + threat (the most imminent windup within 3.6 m)
	var th := {}
	var best := 1e9
	for e in Fight.enemies:
		if not is_instance_valid(e) or e.state != "windup" or e.atk.is_empty() or e.dist > 3.6:
			continue
		var rem: float = e.st + e.atk.windup - now
		if rem < best:
			best = rem
			th = e.atk
	if GameData.cfg_get("stance_hud"):
		for i in 3:
			var r := Rect2(mid.x - 17.0, mid.y + 44.0 + i * 12.0, 34.0, 7.0)
			var me := i == c.stance
			var threat: bool = not th.is_empty() and th.height == i
			var red: bool = threat and th.unblockable
			if threat and me and not red:
				draw_rect(r.grow(5.0), Color(GOOD, 0.35))
			draw_rect(r, PAPER if me else Color(0, 0, 0, 0.25))
			draw_rect(r, Color.WHITE if me else Color(1, 1, 1, 0.4), false, 1.5)
			_text(["H", "M", "L"][i], Vector2(r.position.x - 12.0, r.get_center().y + 3.5), 9, Color(1, 1, 1, 0.6))
			if threat:
				var tip := Vector2(r.end.x + 3.0, r.get_center().y)
				var tri := PackedVector2Array([tip, tip + Vector2(10, -7), tip + Vector2(10, 7)])
				draw_colored_polygon(tri, HOT if red else GOOD)
	# readout: shows 1.3 s, fades 0.25 s
	var rk: float = (Fight.real_ms() - _readout.t0) / 1000.0
	if rk < 1.55 and _readout.text != "":
		var a: float = 1.0 if rk < 1.3 else 1.0 - (rk - 1.3) / 0.25
		var col: Color = { "good": GOOD, "warn": WARN, "bad": BAD_TXT }.get(_readout.style, PAPER)
		_text_c(_readout.text, Vector2(mid.x, mid.y + 104.0), 13, Color(col, a), true)
	_draw_callout(sz, mid)
	# health (bottom left) and posture (bottom centre, fills from the middle)
	_text("HEALTH", Vector2(26, sz.y - 42), 11, Color(PAPER, 0.85))
	_bar(Rect2(26, sz.y - 36, 260, 12), clampf(c.hp / 100.0, 0.0, 1.0), PAPER, false)
	_text_c("POSTURE", Vector2(mid.x, sz.y - 46), 11, Color(PAPER, 0.85))
	var pc := HOT if now < c.broken_until else (Color("#ff7a1a") if c.posture > 70.0 else WARN)
	_bar(Rect2(mid.x - 170, sz.y - 40, 340, 10), c.posture / 100.0, pc, true)
	_draw_items(c, sz)
	# boss bar
	var b := _boss()
	if b:
		var w := minf(560.0, sz.x * 0.7)
		var x0 := mid.x - w * 0.5
		_text_c(b.def.name.to_upper(), Vector2(mid.x + 3, 76), 30, Color.BLACK)
		_text_c(b.def.name.to_upper(), Vector2(mid.x, 73), 30, PAPER)
		var y := 82.0
		if not b.def.get("practice", false):
			_text_c("◆".repeat(maxi(0, b.marks)), Vector2(mid.x, y + 16), 18, HOT)
			y += 22.0
		_bar(Rect2(x0, y, w, 12), clampf(b.hp / b.hp_max, 0.0, 1.0), HOT, false)
		_bar(Rect2(x0, y + 17, w, 9), minf(1.0, b.posture / b.posture_max), HOT if b.state == "broken" else WARN, true)
	_text_c("SPARRING" if Fight.mode == "practice" else "", Vector2(mid.x, 28), 12, Color(PAPER, 0.9))
	# practice stats (top right)
	if Fight.mode == "practice":
		var st := Fight.stats
		var offs: Array = st.offsets
		var avg := "—"
		if offs.size() > 0:
			var sum := 0.0
			for o in offs:
				sum += o
			avg = Fight.fmt_off(sum / offs.size())
		var last := ""
		for o in offs.slice(-6):
			last += ("−" if o < 0.0 else "+") + str(roundi(absf(o))) + " "
		var lines := ["PARRIES %d · BLOCKS %d · HITS %d" % [st.parries, st.blocks, st.hits], "avg parry: " + avg,
				"last: " + (last.strip_edges() if last != "" else "—") + " ms",
				"− early · + late · window %dms" % int(GameData.cfg_get("parry_window"))]
		var bw := 300.0
		draw_rect(Rect2(sz.x - 24 - bw, 20, bw, 82), Color(0, 0, 0, 0.35))
		for i in lines.size():
			_text_r(lines[i], Vector2(sz.x - 36, 40 + i * 19), 12, Color(PAPER, 0.6 if i == 3 else 1.0))
	# banner (2.6 s)
	var bk: float = (Fight.real_ms() - _banner.t0) / 2600.0
	if bk < 1.0 and _banner.title != "":
		var a: float = clampf(bk / 0.08, 0.0, 1.0) if bk < 0.08 else (1.0 if bk < 0.8 else 1.0 - (bk - 0.8) / 0.2)
		var sy := lerpf(0.2, 1.0, clampf(bk / 0.08, 0.0, 1.0))
		var cy := sz.y * 0.38
		var hh := 60.0 * sy
		draw_colored_polygon(PackedVector2Array([Vector2(0, cy - hh + 10), Vector2(sz.x, cy - hh - 20),
				Vector2(sz.x, cy + hh - 20), Vector2(0, cy + hh + 10)]), Color(0, 0, 0, a))
		_text_c(_banner.title, Vector2(mid.x, cy + 8), 72, Color(PAPER, a))
		_text_c(_banner.sub, Vector2(mid.x, cy + 36), 14, Color(GOOD, a))
	# flash + hurt
	if Fight.flash > 0.005:
		draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, Fight.flash))
	var hurt := maxf(Fight.hurt, (0.35 + 0.15 * sin(now * 0.008)) if c.hp < 35.0 else 0.0)
	if hurt > 0.005:
		draw_texture_rect(_hurt_tex, Rect2(Vector2.ZERO, sz), false, Color(1, 1, 1, hurt))


## Cash (top right) with pickup pops, stim slots (bottom right), buff timers (prototype #cash, #stims, buffs).
func _draw_items(c: PlayerCombat, sz: Vector2) -> void:
	if Fight.mode == "practice":
		return
	var now := Fight.now
	var cash := int(GameData.save.get("cash", 0))
	_text_r("$" + _thousands(cash), Vector2(sz.x - 26, 40), 22, PAPER)
	var rn := Fight.real_ms()
	var y := 60.0
	for p in _pops.duplicate():
		var k: float = (rn - p.t0) / 1200.0
		if k >= 1.0:
			_pops.erase(p)
			continue
		_text_r(p.text, Vector2(sz.x - 26, y + 10.0 * k), 14, Color(p.color, 1.0 - k * k))
		y += 16.0
	# stims: four slots, count + name + key; empty ones dim
	var w := 62.0
	var x0 := sz.x - 26.0 - w * 4.0 - 6.0 * 3.0
	var top := sz.y - 64.0
	for i in 4:
		var id: String = PlayerCombat.STIM_IDS[i]
		var st: Dictionary = PlayerCombat.STIMS[id]
		var n := int(c.stims.get(id, 0))
		var r := Rect2(x0 + i * (w + 6.0), top, w, 40)
		var a := 1.0 if n > 0 else 0.35
		draw_rect(r, Color(0, 0, 0, 0.55 * a + 0.1))
		draw_rect(Rect2(r.position, Vector2(4, r.size.y)), Color(st.color, a))
		_text(str(n), r.position + Vector2(10, 18), 16, Color(PAPER, a))
		_text(st.name, r.position + Vector2(10, 33), 10, Color(st.color, a))
		_text_r(st.key, r.position + Vector2(w - 6, 15), 10, Color(PAPER, 0.6 * a))
	var buffs := []
	if not c.stim.is_empty():
		buffs.append("INJECTING…")
	if now < c.patch_until: buffs.append("PATCH %ds" % ceili((c.patch_until - now) / 1000.0))
	if now < c.rush_until: buffs.append("RUSH %ds" % ceili((c.rush_until - now) / 1000.0))
	if now < c.iron_until: buffs.append("IRON %ds" % ceili((c.iron_until - now) / 1000.0))
	if buffs.size() > 0:
		_text_r(" · ".join(buffs), Vector2(sz.x - 26, top - 8), 12, GOOD)


static func _thousands(n: int) -> String:
	var s := str(absi(n))
	var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out
		s = s.substr(0, s.length() - 3)
	return ("-" if n < 0 else "") + s + out


## Callout: pops in, holds, fades up (index.html @keyframes pop, 0.75 s).
func _draw_callout(sz: Vector2, mid: Vector2) -> void:
	var ck: float = (Fight.real_ms() - _callout.t0) / 750.0
	if ck < 1.0 and _callout.text != "":
		var s := lerpf(1.45, 1.0, clampf(ck / 0.12, 0.0, 1.0))
		var a: float = 1.0 if ck < 0.7 else 1.0 - (ck - 0.7) / 0.3
		var dy: float = 0.0 if ck < 0.7 else -0.12 * (ck - 0.7) / 0.3
		var fs := (86 if _callout.style == "big" else 64) * s
		var col: Color = { "parry": GOOD, "bad": HOT }.get(_callout.style, PAPER)
		var p := Vector2(mid.x, sz.y * 0.3 + fs * (0.35 + dy))
		_text_c(_callout.text, p + Vector2(4, 4), int(fs), Color(0, 0, 0, a))
		_text_c(_callout.text, p, int(fs), Color(col, a))


## Enemy attack markers, guard bars, off-screen arrows, lock mark (prototype overlayScene + updateIndicators).
func _draw_markers() -> void:
	if _view == null:
		return
	var cam := _view.view_camera()
	if cam == null:
		return
	var now := Fight.now
	var sz := size
	for e in Fight.enemies:
		if not is_instance_valid(e):
			continue
		var a: Dictionary = e.atk
		if not a.is_empty() and e.state == "windup":
			var p := clampf((now - e.st) / a.windup, 0.0, 1.0)
			var s := 1.0 if a.hand == "L" else -1.0
			var lx := 0.0 if a.unblockable else (s * 0.05 if a.dir == "S" else s * 0.62)
			var wp: Vector3 = e.marker_world(Vector3(lx, EH[a.height] + 0.92, 0.32))
			var col := Color.WHITE if now - a.feint_flash < 160.0 else (HOT if a.unblockable else GOOD)
			var k := (0.42 + 0.33 * p) * (1.3 if a.unblockable else 1.0) * clampf(e.dist / 1.8, 0.75, 1.6)
			if not _view.is_behind(wp):
				var sp := _view.world_to_screen(wp)
				var ppm := _px_per_m(cam, wp) * k        # marker size in metres (k) → pixels
				if a.unblockable:
					_ring(sp, 0.15 * ppm, 0.25 * ppm, col, 1.25)
				elif a.dir == "S":
					_shape(DIAMOND, sp, ppm, 0.0, col)
				else:
					_shape(ARROW, sp, ppm, PI if a.dir == "L" else 0.0, col)
			var an := Fight.ang_to(e)
			if absf(an) > 0.75 or _view.is_behind(wp):
				var r := minf(sz.x, sz.y) * 0.36
				var rr := -an
				var c := Vector2(sz.x / 2 + sin(rr) * r, sz.y / 2 - cos(rr) * r * 0.75)
				var tri := PackedVector2Array([Vector2(0, -13), Vector2(14, 13), Vector2(-14, 13)])
				var xf := Transform2D(rr, c)
				draw_colored_polygon(xf * PackedVector2Array([Vector2(0, -17), Vector2(18, 16), Vector2(-18, 16)]), Color(0, 0, 0, 0.6))
				draw_colored_polygon(xf * tri, HOT if a.unblockable else GOOD)
		if e.guarding and not (e.state in ["dead", "thrown", "grabbed", "broken"]):
			var gp: Vector3 = e.marker_world(Vector3(0.0, EH[e.guard_h] + 0.92, 0.42))
			if not _view.is_behind(gp):
				var sp := _view.world_to_screen(gp)
				var ppm := _px_per_m(cam, gp)
				var bar := Vector2(0.46, 0.055) * ppm
				draw_rect(Rect2(sp - bar * Vector2(1.12, 2.2) * 0.5, bar * Vector2(1.12, 2.2)), Color(0, 0, 0, 0.85))
				draw_rect(Rect2(sp - bar * 0.5, bar), Color(PAPER, 0.95))
		# goon tag: posture + health bars over the head once it has taken anything (prototype .etag)
		if not e.is_boss and e.state != "dead" and e.dist < 10.0 and (e.posture > 0.5 or e.hp < e.hp_max or e.state == "broken" or (e.armor_frac() >= 0.0 and e.armor_frac() < 1.0)):
			var tp: Vector3 = e.global_position + Vector3(0, 2.12 * e.scale_f, 0)
			if not _view.is_behind(tp):
				var sp := _view.world_to_screen(tp)
				var pr := Rect2(sp.x - 32, sp.y - 14, 64, 5)
				draw_rect(pr, Color(0, 0, 0, 0.6))
				var pw := 64.0 * minf(1.0, e.posture / e.posture_max)
				draw_rect(Rect2(sp.x - pw * 0.5, pr.position.y, pw, 5), WARN)
				var hr := Rect2(sp.x - 32, sp.y - 7, 64, 5)
				draw_rect(hr, Color(0, 0, 0, 0.6))
				draw_rect(Rect2(hr.position, Vector2(64.0 * maxf(0.0, e.hp) / e.hp_max, 5)), PAPER)
				var af: float = e.armor_frac()   # armor left (grey bar on top; gone when every piece is broken)
				if af >= 0.0:                    # armored goon: H / M / L pips, filled = armor still covers that height
					for hh in 3:
						var pip := Rect2(sp.x - 42, sp.y - 21 + hh * 7, 6, 5)
						if e.armored_at(hh):
							draw_rect(pip, Color(0.62, 0.66, 0.7))
						else:
							draw_rect(pip, Color(0.62, 0.66, 0.7), false, 1.0)
				if af > 0.0:
					var ar := Rect2(sp.x - 32, sp.y - 21, 64, 5)
					draw_rect(ar, Color(0, 0, 0, 0.6))
					draw_rect(Rect2(ar.position, Vector2(64.0 * af, 5)), Color(0.62, 0.66, 0.7))
		if e.state == "broken":
			var mp: Vector3 = e.global_position + Vector3(0, 2.12 * e.scale_f, 0)
			if not _view.is_behind(mp):
				var pulse := 1.0 + 0.3 * absf(sin(Fight.real_ms() * 0.00628))
				_text_c("◆", _view.world_to_screen(mp) + Vector2(0, -30), int(26 * pulse), HOT)
	var lk: Node3D = Fight.combat.lock
	if lk and Fight.hittable(lk):
		var lp := lk.global_position + Vector3(0, 2.3 * lk.scale_f, 0)
		if not _view.is_behind(lp):
			_text_c("▼", _view.world_to_screen(lp), 20, Color.WHITE)


func _px_per_m(cam: Camera3D, world: Vector3) -> float:
	var depth := maxf(0.05, -(cam.global_transform.affine_inverse() * world).z)
	return size.y / (2.0 * tan(deg_to_rad(cam.fov) * 0.5) * depth)


func _shape(pts: Array, at: Vector2, scale_px: float, rot: float, col: Color) -> void:
	var outline := PackedVector2Array()
	var fill := PackedVector2Array()
	for v: Vector2 in pts:
		var q := Vector2(v.x, -v.y).rotated(rot)
		outline.append(at + q * scale_px * 1.4)
		fill.append(at + q * scale_px)
	draw_colored_polygon(outline, Color(0, 0, 0, 0.85))
	draw_colored_polygon(fill, col)


func _ring(at: Vector2, r0: float, r1: float, col: Color, outline_k: float) -> void:
	draw_arc(at, (r0 + r1) * 0.5 * outline_k, 0.0, TAU, 32, Color(0, 0, 0, 0.85), (r1 - r0) * outline_k)
	draw_arc(at, (r0 + r1) * 0.5, 0.0, TAU, 32, col, r1 - r0)


func _bar(r: Rect2, k: float, fill: Color, centred: bool) -> void:
	draw_rect(r, Color(0, 0, 0, 0.6))
	var w := r.size.x * clampf(k, 0.0, 1.0)
	var fr := Rect2(r.position.x + (r.size.x - w) * 0.5 if centred else r.position.x, r.position.y, w, r.size.y)
	draw_rect(fr, fill)
	draw_rect(r, PAPER if not centred else Color(PAPER, 0.6), false, 2.0)


func _text(t: String, at: Vector2, fs: int, col: Color) -> void:
	draw_string(font, at, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _text_c(t: String, at: Vector2, fs: int, col: Color, shadow := false) -> void:
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	if shadow:
		draw_string(font, at + Vector2(-w * 0.5, 1), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, Color(0, 0, 0, col.a))
	draw_string(font, at - Vector2(w * 0.5, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _text_r(t: String, at: Vector2, fs: int, col: Color) -> void:
	var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	draw_string(font, at - Vector2(w, 0), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, col)


func _boss() -> Node3D:
	for e in Fight.enemies:
		if is_instance_valid(e) and e.is_boss and e.state != "dead":
			return e
	return null
