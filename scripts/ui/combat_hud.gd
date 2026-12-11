class_name CombatHUD
extends Control
## The fight HUD, drawn crisp over the PS2 image. Port of index.html #hud + game.js updateHUD() / updateIndicators():
##   crosshair, stance rows with the threat marker, timing readout, callouts, banner, health / posture bars, boss bar,
##   practice stats, enemy attack markers (arrow = hook side, diamond = straight, red ring = unblockable),
##   enemy guard bar, off-screen attack arrows, lock-on mark, hit flash (the hurt vignette and screen blood: DamageOverlay).
##   Dec 5: cash counter with pickup pops (top right), stim slots with counts and keys (bottom right), buff timers.
##   Dec 7: weapon in hand (name + rounds / durability), the F context prompt (GRAB / THROW / SWAP / FINISH),
##   gunner lasers + "HEAD · DUCK ▼" labels with their aim timer, the stance row to dodge into, bullet tracers,
##   blood on the screen, and comic pops over heads ("HUH?!", Fight.emote).
##   Dec 10: a radial attack timer next to each attack arrow (on screen and off screen), see AttackTimer.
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
var _view: PS2View
var _bars := 0.0               ## letterbox amount during a cinematic (0..1)
var _pops: Array = []          ## { text, color, t0 } pickup pops under the cash counter
var _tracers: Array = []       ## { a, b, t0 } (world points, real ms)
var _emotes: Array = []        ## { who, text, style, t0 }
var _sub := { text = "", t0 = 0.0 }
var _nums: Array = []          ## floating damage numbers { at (world), amount, style, t0, dx }


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	font = ThemeDB.fallback_font
	Fight.callout_shown.connect(func(t, s): _callout = { text = t, style = s, t0 = Fight.real_ms() })
	Fight.readout_shown.connect(func(t, s): _readout = { text = t, style = s, t0 = Fight.real_ms() })
	Fight.banner_shown.connect(func(t, s): _banner = { title = t, sub = s, t0 = Fight.real_ms() })
	Fight.picked_up.connect(func(t, col): _pops.append({ text = t, color = col, t0 = Fight.real_ms() }))
	Fight.tracer.connect(func(a, b): _tracers.append({ a = a, b = b, t0 = Fight.real_ms() }))
	Fight.damage_shown.connect(func(at, amt, st): _nums.append({ at = at, amount = amt, style = st, t0 = Fight.real_ms(),
			dx = randf_range(-18.0, 18.0) }))
	var dmg := DamageOverlay.new()                  # hit vignette + lens blood, drawn under the HUD (Dec 7)
	dmg.name = "DamageOverlay"
	add_child(dmg)
	Fight.emote.connect(func(who, t, st): _emotes.append({ who = who, text = t, style = st, t0 = Fight.real_ms() }))
	Fight.subtitle.connect(func(t): _sub = { text = t, t0 = Fight.real_ms() })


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
			_draw_emotes()
			if _sub.text != "":                       # prototype subtitles: typewriter, 42 characters a second
				var n := int((Fight.real_ms() - _sub.t0) / 1000.0 * 42.0)
				_text_c(String(_sub.text).substr(0, n), Vector2(mid.x, sz.y - bh * 0.5 + 6.0), 20, PAPER, true)
			_draw_callout(sz, mid)
			if Fight.flash > 0.005:
				draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, Fight.flash))
			return
	_draw_markers()
	_draw_guns()
	_draw_emotes()
	_draw_numbers()
	_draw_chain(c, mid)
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
	# a gunner aiming: the stance that dodges the shot glows (head shot -> LOW, leg shot -> HIGH)
	var ev_row := -1
	var gb := 1e9
	var slip_hint := false
	for e in Fight.enemies:
		if is_instance_valid(e) and e.state == "aim" and not e.aim.is_empty():
			var rem: float = e.st + e.aim.dur - now
			if rem < gb:
				gb = rem
				ev_row = -1 if e.aim.sg else (2 if e.aim.h == 0 else (0 if e.aim.h == 2 else -1))
				slip_hint = e.aim.sg or e.aim.h == 1
	if GameData.cfg_get("stance_hud"):
		for i in 3:
			var r := Rect2(mid.x - 17.0, mid.y + 44.0 + i * 12.0, 34.0, 7.0)
			var me := i == c.stance
			var threat: bool = not th.is_empty() and th.height == i
			var red: bool = threat and th.unblockable
			if threat and me and not red:
				draw_rect(r.grow(5.0), Color(GOOD, 0.35))
			if i == ev_row:
				draw_rect(r.grow(4.0), Color("#4cc9f0"), false, 2.0)
				_text("◀ DODGE", Vector2(r.end.x + 16.0, r.get_center().y + 4.0), 11, Color("#4cc9f0"))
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
	if slip_hint:
		_text_c("SLIP  (Shift)", Vector2(mid.x, mid.y + 92.0), 13, Color("#4cc9f0"), true)
	# F context prompt (prototype touch context button, as a key hint here)
	var ci: Array = c.context_info()
	if int(ci[1]) > 0 and not c.dead and not (ci[0] == "THROW" and c.grabbed == null):
		_text_c("F · %s" % ci[0], Vector2(mid.x, mid.y + 132.0), 14 if ci[1] == 1 else 18, GOOD if ci[1] == 2 else PAPER, true)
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
	# flash (the hurt vignette and lens blood are DamageOverlay, under the HUD)
	if Fight.flash > 0.005:
		draw_rect(Rect2(Vector2.ZERO, sz), Color(1, 1, 1, Fight.flash))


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
	# weapon in hand (prototype #weapon): name + rounds (●○) or durability (▮)
	if not c.weapon.is_empty():
		var W: Dictionary = WeaponDefs.WEAPONS[c.weapon.id]
		var line: String = W.name + "  "
		if W.kind == "gun":
			line += "●".repeat(int(c.weapon.ammo)) + "○".repeat(maxi(0, int(W.ammo) - int(c.weapon.ammo)))
		else:
			line += "▮".repeat(maxi(0, int(c.weapon.dur)))
		_text_r(line, Vector2(sz.x - 26, top - 30), 16, PAPER)
		_text_r("F · THROW", Vector2(sz.x - 26, top - 14), 10, Color(PAPER, 0.55))
	else:
		_text_r("FISTS", Vector2(sz.x - 26, top - 22), 14, Color(PAPER, 0.6))
	var buffs := []
	if not c.stim.is_empty():
		buffs.append("INJECTING…")
	if now < c.patch_until: buffs.append("PATCH %ds" % ceili((c.patch_until - now) / 1000.0))
	if now < c.rush_until: buffs.append("RUSH %ds" % ceili((c.rush_until - now) / 1000.0))
	if now < c.iron_until: buffs.append("IRON %ds" % ceili((c.iron_until - now) / 1000.0))
	if buffs.size() > 0:
		_text_r(" · ".join(buffs), Vector2(sz.x - 26, top - 48), 12, GOOD)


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
	var timer_on: bool = GameData.cfg_get("attack_timer")
	var first: Node3D = null                         # the wind-up that lands first gets the full-strength timer
	var first_at := 1e18
	for e in Fight.enemies:
		if is_instance_valid(e) and e.state == "windup" and not e.atk.is_empty() and e.st + e.atk.windup < first_at:
			first_at = e.st + e.atk.windup
			first = e
	for e in Fight.enemies:
		if not is_instance_valid(e):
			continue
		var a: Dictionary = e.atk
		if not a.is_empty() and e.state == "windup":
			var t_alpha := 1.0 if e == first else 0.55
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
				if timer_on:
					# timer beside the marker, on the arrow's tail side (an arrow pointing left gets it on its right)
					var unit := _px_per_m(cam, wp) * clampf(e.dist / 1.8, 0.75, 1.6)
					var ring_r := clampf(unit * 0.09, 8.0, 20.0)
					var ext := unit * (0.3 if a.unblockable else 0.16)     # half-width of the marker at full size
					var side := -1.0 if (not a.unblockable and a.dir == "R") else 1.0
					AttackTimer.draw_ring(self, e, sp + Vector2(side * (ext + 4.0 + ring_r), 0.0), ring_r,
							HOT if a.unblockable else GOOD, col, t_alpha)
			var an := Fight.ang_to(e)
			if absf(an) > 0.75 or _view.is_behind(wp):
				var r := minf(sz.x, sz.y) * 0.36
				var rr := -an
				var c := Vector2(sz.x / 2 + sin(rr) * r, sz.y / 2 - cos(rr) * r * 0.75)
				var tri := PackedVector2Array([Vector2(0, -13), Vector2(14, 13), Vector2(-14, 13)])
				var xf := Transform2D(rr, c)
				draw_colored_polygon(xf * PackedVector2Array([Vector2(0, -17), Vector2(18, 16), Vector2(-18, 16)]), Color(0, 0, 0, 0.6))
				draw_colored_polygon(xf * tri, HOT if a.unblockable else GOOD)
				if timer_on:                       # timer just inside the off-screen arrow, toward the screen centre
					var out := Vector2(sin(rr), -cos(rr))
					AttackTimer.draw_ring(self, e, c - out * 34.0, 11.0, HOT if a.unblockable else GOOD,
							Color.WHITE if now - a.feint_flash < 160.0 else (HOT if a.unblockable else GOOD), t_alpha)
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
		if is_instance_valid(e) and e.state == "cs":
			continue
		if is_instance_valid(e) and e.is_boss and e.state != "dead":
			return e
	return null



## Gunner lasers (prototype updateGunVisuals) + the label over the gunner (prototype .gunLbl) + bullet tracers.
func _draw_guns() -> void:
	if _view == null:
		return
	var rn := Fight.real_ms()
	var now := Fight.now
	for e in Fight.enemies:
		if not is_instance_valid(e) or e.state != "aim" or e.aim.is_empty():
			continue
		var a: Dictionary = e.aim
		var o: Vector3 = e.muzzle_world()
		var end: Vector3 = a.origin + a.dir * 25.0 if a.locked else Fight.player.global_position + Vector3.UP * WeaponDefs.SHOT_H[a.h]
		var p := clampf((now - e.st) / a.dur, 0.0, 1.0)
		var col := (Color.WHITE if sin(rn * 0.06) > 0.0 else HOT) if a.locked else HOT
		_line3(o, end, Color(col, 0.45 + 0.5 * p), 6.0 if a.sg else 2.0)
		var tp: Vector3 = e.global_position + Vector3(0, 2.35 * e.scale_f, 0)
		if not _view.is_behind(tp):
			var sp := _view.world_to_screen(tp)
			var lbl: String = "SHOTGUN · SLIP ◀▶" if a.sg else ["HEAD · DUCK ▼", "BODY · SLIP ◀▶", "LEGS · HOP ▲"][a.h]
			var w := 150.0
			draw_rect(Rect2(sp.x - w * 0.5, sp.y - 22, w, 26), Color(0, 0, 0, 0.7))
			_text_c(lbl, Vector2(sp.x, sp.y - 4), 13, HOT if a.locked else GOOD)
			draw_rect(Rect2(sp.x - w * 0.5, sp.y + 4, w * (1.0 - p), 3), HOT)
	for t in _tracers.duplicate():
		var k: float = (rn - t.t0) / 90.0
		if k >= 1.0:
			_tracers.erase(t)
			continue
		_line3(t.a, t.b, Color("#ffe9a8", 1.0 - k), 2.0)


## A world-space line drawn crisp on screen (clipped at the camera plane).
func _line3(a: Vector3, b: Vector3, col: Color, w: float) -> void:
	var cam := _view.view_camera()
	if cam == null:
		return
	var ca := cam.global_transform.affine_inverse() * a
	var cb := cam.global_transform.affine_inverse() * b
	var near := -0.06
	if ca.z > near and cb.z > near:
		return
	if ca.z > near:
		ca = ca.lerp(cb, (ca.z - near) / (ca.z - cb.z))
	elif cb.z > near:
		cb = cb.lerp(ca, (cb.z - near) / (cb.z - ca.z))
	var sa := _view.world_to_screen(cam.global_transform * ca)
	var sb := _view.world_to_screen(cam.global_transform * cb)
	draw_line(sa, sb, Color(0, 0, 0, col.a * 0.5), w + 2.0)
	draw_line(sa, sb, col, w)


## Comic pops over heads (Fight.emote): a spiky yellow burst with black lettering, pops in, holds, floats up.
func _draw_emotes() -> void:
	if _view == null:
		return
	var rn := Fight.real_ms()
	for em in _emotes.duplicate():
		var k: float = (rn - em.t0) / 1600.0
		if k >= 1.0 or not is_instance_valid(em.who):
			_emotes.erase(em)
			continue
		var top: Vector3 = em.who.global_position + Vector3(0, 2.25 * em.who.get("scale_f") if em.who.get("scale_f") else 2.25, 0)
		if _view.is_behind(top):
			continue
		var sp := _view.world_to_screen(top) + Vector2(0, -30.0 - 18.0 * maxf(0.0, k - 0.75) / 0.25)
		var pop := 1.0 + 0.6 * maxf(0.0, 1.0 - k / 0.08) - 0.25 * clampf((k - 0.04) / 0.08, 0.0, 1.0) * maxf(0.0, 1.0 - k / 0.12)
		var a := 1.0 if k < 0.8 else 1.0 - (k - 0.8) / 0.2
		var big: bool = em.style == "big"
		var r := (58.0 if big else 34.0) * pop
		var pts := PackedVector2Array()
		var n := 14
		for i in n * 2:
			var ang := TAU * i / (n * 2) + 0.15
			var rr := r * (1.0 if i % 2 == 0 else 0.68) * Vector2(1.35, 0.85).length() / 1.12
			pts.append(sp + Vector2(cos(ang) * rr * 1.35, sin(ang) * rr * 0.85))
		var shadow := PackedVector2Array()
		for q in pts:
			shadow.append(q + Vector2(5, 5))
		draw_colored_polygon(shadow, Color(0, 0, 0, 0.8 * a))
		draw_colored_polygon(pts, Color(GOOD if em.style != "bad" else HOT, a))
		pts.append(pts[0])
		draw_polyline(pts, Color(0, 0, 0, a), 3.0)
		var fs := int((34 if big else 20) * pop)
		_text_c(em.text, sp + Vector2(0, fs * 0.36), fs, Color(0.05, 0.03, 0.05, a))


## Floating damage numbers (Dec 7): pop at the hit point, rise ~50 px and fade over 0.8 s. White = normal,
## yellow = big (20+), red = the killing blow.
func _draw_numbers() -> void:
	if _view == null:
		return
	var t := Fight.real_ms()
	_nums = _nums.filter(func(n): return t - n.t0 < 800.0)
	for n in _nums:
		var k: float = (t - n.t0) / 800.0
		if _view.is_behind(n.at):
			continue
		var sp: Vector2 = _view.world_to_screen(n.at) + Vector2(n.dx, -12.0 - 50.0 * (1.0 - pow(1.0 - k, 2.0)))
		var pop := 1.0 + 0.6 * maxf(0.0, 1.0 - k / 0.12)
		var big: bool = n.style != ""
		var fs := int((30.0 if big else 22.0) * pop)
		var col: Color = HOT if n.style == "kill" else (GOOD if n.style == "big" else PAPER)
		col.a = 1.0 - maxf(0.0, (k - 0.55) / 0.45)
		var txt := str(roundi(n.amount))
		for o in [Vector2(-2, 0), Vector2(2, 0), Vector2(0, -2), Vector2(0, 2)]:
			_text_c(txt, sp + o, fs, Color(0, 0, 0, col.a * 0.85))
		_text_c(txt, sp, fs, col)


## Combo counter (Dec 8, replaces the parry-only chain): right of the crosshair from the 2nd link on. Counts every
## hit you land and every parry (Fight.combo), with what the last link was underneath and a bar draining over the
## 3.5 s timeout. Pops on each increment; white → yellow at 10 → orange at 25. Getting hit wipes it.
func _draw_chain(_c: PlayerCombat, mid: Vector2) -> void:
	var left := Fight.COMBO_TIMEOUT - (Fight.now - Fight.combo_t)
	if Fight.combo < 2 or left <= 0.0:
		return
	var at := mid + Vector2(74.0, -34.0)
	var pop := 1.0 + 0.45 * maxf(0.0, 1.0 - (Fight.now - Fight.combo_t) / 140.0)
	var fs := int(42.0 * pop)
	var col := PAPER if Fight.combo < 10 else (GOOD if Fight.combo < 25 else Color("#ff7a1a"))
	var a := clampf(left / 600.0, 0.0, 1.0)          # fades out over the last 0.6 s
	col.a = a
	var txt := "%d" % Fight.combo
	_text(txt, at + Vector2(2, 2), fs, Color(0, 0, 0, 0.8 * a))
	_text(txt, at, fs, col)
	var w := font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	_text("COMBO", at + Vector2(w + 6.0, -14.0), 13, Color(PAPER, a))
	_text(Fight.combo_last, at + Vector2(w + 6.0, 0.0), 11, Color(0.75, 0.72, 0.68, a))
	draw_rect(Rect2(at + Vector2(0, 8), Vector2(110.0, 3.0)), Color(0, 0, 0, 0.5 * a))
	draw_rect(Rect2(at + Vector2(0, 8), Vector2(110.0 * clampf(left / Fight.COMBO_TIMEOUT, 0.0, 1.0), 3.0)), col)
