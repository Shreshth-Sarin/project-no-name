class_name UIKit
extends RefCounted
## Shared look for the menus (pause, settings, death, results, hideout): the world map's palette (paper text on ink
## panels, a cyan edge on buttons) so every screen matches. Static helpers that build Controls in code.
## Godot note: Controls are Godot's UI widgets (Unity UI / Unreal UMG). Containers (VBoxContainer, HBoxContainer,
## GridContainer, ScrollContainer) lay their children out automatically, like Unity's Layout Groups.

const PAPER := Color("#f2ead8")
const INK := Color(0.035, 0.035, 0.06, 0.92)
const CYAN := Color("#4cc9f0")
const HOT := Color("#ff2340")
const GOOD := Color("#ffe14d")
const WARN := Color("#ffb000")
const DIM := Color(0.55, 0.52, 0.5)
const SHADE := Color(0.0, 0.0, 0.0, 0.72)


static func label(text: String, size := 16, color := PAPER, outline := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.9))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


static func button(text: String, cb: Callable, size := 20, accent := CYAN) -> Button:
	var b := Button.new()
	b.text = text
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_ALL                     # keyboard / pad navigation works in menus
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", PAPER)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_focus_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", DIM)
	for st in ["normal", "hover", "pressed", "disabled", "focus"]:
		var s := StyleBoxFlat.new()
		s.bg_color = INK
		if st == "hover" or st == "focus":
			s.bg_color = Color(0.13, 0.11, 0.18, 0.96)
		if st == "pressed":
			s.bg_color = Color(0.3, 0.05, 0.1, 0.95)
		s.border_color = accent if st != "disabled" else DIM
		s.border_width_left = 4 if st != "hover" and st != "focus" else 8
		s.set_content_margin_all(10)
		s.content_margin_left = 18
		b.add_theme_stylebox_override(st, s)
	b.pressed.connect(func():
		Fight.play("ui")
		if cb.is_valid():                            # Dec 14: buttons wired later (RESET PROGRESS) pass Callable(); calling it crashed
			cb.call())
	return b


static func panel(min_size := Vector2.ZERO) -> PanelContainer:
	var p := PanelContainer.new()
	var s := StyleBoxFlat.new()
	s.bg_color = INK
	s.border_color = Color(1, 1, 1, 0.08)
	s.set_border_width_all(1)
	s.set_content_margin_all(22)
	p.add_theme_stylebox_override("panel", s)
	p.custom_minimum_size = min_size
	return p


static func shade() -> ColorRect:
	var r := ColorRect.new()
	r.color = SHADE
	r.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	r.mouse_filter = Control.MOUSE_FILTER_STOP
	return r


static func vbox(sep := 8) -> VBoxContainer:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", sep)
	return v


static func hbox(sep := 12) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", sep)
	return h


## Run stats as [label, value] rows (prototype statsHTML()).
static func stat_rows() -> Array:
	var s := Fight.stats
	var parries: int = s.get("parries", 0)
	var blocks: int = s.get("blocks", 0)
	var hits: int = s.get("hits", 0)
	var def := parries + blocks + hits
	var offs: Array = s.get("offsets", [])
	var avg := "—"
	if offs.size() > 0:
		var sum := 0.0
		for o in offs:
			sum += o
		avg = Fight.fmt_off(sum / offs.size())
	var early: Array = s.get("early", [])
	var avg_b := ""
	if early.size() > 0:
		var sum := 0.0
		for o in early:
			sum += o
		avg_b = " · avg %dms early" % roundi(sum / early.size())
	return [
		["Parries", "%d%s" % [parries, " (%d%% of attacks)" % roundi(100.0 * parries / def) if def > 0 else ""]],
		["Avg parry timing", avg],
		["Blocks (not parried)", "%d%s" % [blocks, avg_b]],
		["Hits taken", "%d · %d wrong height · %d no guard" % [hits, s.get("wrong_height", 0), s.get("no_guard", 0)]],
		["Bullets dodged / taken", "%d / %d" % [s.get("dodges", 0), s.get("bullet_hits", 0)]],
		["Finishers", str(s.get("finishers", 0))],
		["Throws / wall splats", "%d / %d" % [s.get("throws", 0), s.get("splats", 0)]],
		["Goons dropped", str(s.get("kills", 0))],
		["Cash picked up", "$%d" % int(s.get("cash", 0))],
		["Stims used", str(s.get("stims", 0))],
		["Deaths", str(s.get("deaths", 0))],
	]


static func stats_grid() -> GridContainer:
	var g := GridContainer.new()
	g.columns = 2
	g.add_theme_constant_override("h_separation", 18)
	g.add_theme_constant_override("v_separation", 4)
	for r in stat_rows():
		g.add_child(label(r[0], 14, DIM))
		g.add_child(label(r[1], 14, PAPER))
	return g
