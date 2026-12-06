extends Node3D
## World map (globe C2): title screen → globe → country view. Built in code; scenes/ui/world_map.tscn is this script
## on a Node3D. app.gd owns the flow between the map and the game scenes and listens to the signals below.
##   TITLE    globe drifts on the right, "NO NAME", tap anywhere to start
##   GLOBE    drag = spin (inertia, clouds trail, water reacts); tap a country = dive; back, hideout, spar gym
##   COUNTRY  the globe turns the country to the camera, camera dives in, spotlight on, level pins pop out of the
##            ground and the level list slides in; tap a pin or a list row to play; back = out to the globe
## Progress (GameData.beaten) drives the crew takeover on every country and which pins are open.

signal level_chosen(country: String, level: int)
signal hideout_chosen
signal spar_chosen(country: String)

const GLOBE := "res://art/ui/NN_ui_globe_c2.glb"
const CTL := "res://scripts/ui/globe/globe_c2.gd"
const SUN_DIR := Vector3(-0.62, 0.62, 0.48)

const PAPER := Color("#f2ead8")
const CREW := Color("#ff2d55")
const CYAN := Color("#4cc9f0")
const GOLD := Color("#ffd166")
const DIM := Color("#8a8796")
const INK := Color(0.035, 0.035, 0.06, 0.88)

## Level names (draft campaign, NN_Levels_World.md). Countries without names show the pin's city.
const LEVEL_NAMES := {
	"usa": { "L01": "Skid Row", "L02": "Pier 52", "L03": "Chop Shop", "L04": "Corner Store", "L05": "The El",
		"L06": "Rooftops", "L07": "The Hill", "ENDLESS": "The Block", "SPAR": "Bay Gym" },
}
## Pin placement owned by the game, not the baked .glb (Dec 5: USA spread coast to coast). Same values as
## BlenderFiles/tools/ui_globe_b.py; a Blender rebuild bakes the matching markers + takeover, this table wins either way.
const PIN_SPOTS := {
	"usa": { "L01": [-118.2, 34.1, "Los Angeles"], "L02": [-122.3, 47.4, "Seattle"], "L03": [-104.9, 39.7, "Denver"],
		"L04": [-95.4, 29.8, "Houston"], "L05": [-87.6, 41.9, "Chicago"], "L06": [-74.3, 40.7, "New York"],
		"L07": [-77.0, 38.9, "Washington"], "ENDLESS": [-80.6, 26.2, "Miami"], "SPAR": [-122.1, 37.8, "San Francisco"] },
}
## Levels that exist as scenes (country -> level number -> scene). app.gd loads these.
const BUILT := { "usa": { 1: "res://scenes/levels/usa_L01.tscn" } }
## A country opens once this one is fully taken (story: the mysterious caller after the USA finale).
const UNLOCK_AFTER := { "india": "usa", "japan": "usa" }

enum S { TITLE, GLOBE, COUNTRY }

var state := S.TITLE
var ctl                              # globe_c2.gd controller (untyped: its methods are called directly)
var cam: Camera3D
var sun: DirectionalLight3D
var country := ""
var pins := {}                       # key ("L01", "ENDLESS"...) -> pin node
var _pin_info := {}                  # key -> {level, open, kind}

var ui: CanvasLayer
var title_box: Control
var tap_lbl: Label
var top_bar: Control
var bottom_bar: Control
var hint_lbl: Label
var hover_lbl: Label
var toast_lbl: Label
var panel: PanelContainer
var lbl_country: Label
var lbl_sub: Label
var level_list: VBoxContainer
var btn_back: Button

var _look := Vector3.ZERO
var _cam_tween: Tween
var _press_pos := Vector2.ZERO
var _press_t := 0.0
var _pressed := false
var _busy := false
var _t := 0.0


func _ready() -> void:
	_build_world()
	_build_ui()
	_refresh_progress()
	_enter_title(true)


# ───────────── API for app.gd ─────────────

## Show the map. mode: "title" | "globe". result (after a level): { country, level, won, old }.
func activate(mode := "globe", result := {}) -> void:
	visible = true
	process_mode = Node.PROCESS_MODE_INHERIT
	ui.visible = true
	cam.make_current()
	_refresh_progress()
	if not result.is_empty() and result.get("won", false):
		await _enter_country(result.country, false)
		_play_takeover(result.country, float(result.get("old", 0)), float(GameData.beaten(result.country)), result.get("level", 1))
	elif not result.is_empty():
		await _enter_country(result.country, false)
	elif mode == "title":
		_enter_title(false)
	else:
		_enter_globe()


func deactivate() -> void:
	visible = false
	process_mode = Node.PROCESS_MODE_DISABLED
	ui.visible = false


# ───────────── states ─────────────

func _enter_title(instant: bool) -> void:
	state = S.TITLE
	_clear_country()
	ctl.input_enabled = false
	ctl.auto_spin = Vector3(0, 0.12, 0)
	title_box.visible = true
	top_bar.visible = false
	bottom_bar.visible = false
	panel.visible = false
	hint_lbl.visible = false
	ctl.set_locks_visible(false)
	_cam_to(Vector3(-1.45, 0.2, 5.2), Vector3(-1.45, 0.2, 0.0), 0.0 if instant else 1.0)


func _enter_globe() -> void:
	state = S.GLOBE
	_clear_country()
	ctl.input_enabled = true
	ctl.auto_spin = Vector3(0, 0.025, 0)
	title_box.visible = false
	top_bar.visible = true
	bottom_bar.visible = true
	panel.visible = false
	hint_lbl.visible = true
	btn_back.text = "<  TITLE"
	ctl.set_locks_visible(true)
	_cam_to(Vector3(0, 0, 4.9), Vector3.ZERO, 1.0)


func _enter_country(cid: String, from_tap := true) -> void:
	if _busy:
		return
	_busy = true
	_clear_country()
	state = S.COUNTRY
	country = cid
	var info: Dictionary = ctl.manifest.countries[cid]
	ctl.input_enabled = false
	ctl.auto_spin = Vector3.ZERO
	ctl.set_highlight("", 0.0)
	hover_lbl.visible = false
	hint_lbl.visible = false
	title_box.visible = false
	top_bar.visible = true
	bottom_bar.visible = true
	btn_back.text = "<  WORLD"
	ctl.set_locks_visible(false)
	var c: Array = info.center_lonlat
	ctl.turn_to(float(c[0]), float(c[1]), 1.1 if from_tap else 0.01)
	# frame the country in the left two thirds (the level panel takes the right third), tilted so the pins stand up
	var near := 2.75 if cid in ["usa", "brazil", "australia"] else 2.35
	var dx := 0.26 * (near - 1.0) / 1.75
	_cam_to(Vector3(dx, -0.7, near), Vector3(dx, 0.1, 1.0), 1.15 if from_tap else 0.01)
	await get_tree().create_timer(1.15 if from_tap else 0.05).timeout
	ctl.select_country(cid)
	_fill_panel(cid)
	panel.visible = true
	panel.modulate.a = 0.0
	create_tween().tween_property(panel, "modulate:a", 1.0, 0.35)
	_spawn_pins(cid)
	_busy = false


func _clear_country() -> void:
	for p in pins.values():
		if is_instance_valid(p):
			p.queue_free()
	pins.clear()
	_pin_info.clear()
	if country != "":
		ctl.select_country(country, false)
	country = ""


func _back() -> void:
	if _busy:
		return
	if state == S.COUNTRY:
		_enter_globe()
	elif state == S.GLOBE:
		_enter_title(false)


# ───────────── progress, pins, panel ─────────────

func _country_access(cid: String) -> String:
	var info: Dictionary = ctl.manifest.countries.get(cid, {})
	if info.get("state", "") != "playable":
		return "soon"
	if UNLOCK_AFTER.has(cid) and GameData.beaten(UNLOCK_AFTER[cid]) < 7:
		return "locked"
	return "open"


func _refresh_progress() -> void:
	for cid in ctl.manifest.get("countries", {}):
		ctl.set_progress(cid, float(GameData.beaten(cid)))
		var access := _country_access(cid)
		var label := ""
		if access == "soon":
			label = "COMING SOON"
		elif access == "locked":
			label = "LOCKED · TAKE THE %s" % ("USA" if UNLOCK_AFTER[cid] == "usa" else String(ctl.manifest.countries[UNLOCK_AFTER[cid]].name).to_upper())
		ctl.set_country_overlay(cid, access, label)
	ctl.set_locks_visible(state == S.GLOBE)


func _level_rows(cid: String) -> Array:
	## [{key, level, label, city, open, done, built, kind}]
	var info: Dictionary = ctl.manifest.countries[cid]
	var access := _country_access(cid)
	var b := GameData.beaten(cid)
	var names: Dictionary = LEVEL_NAMES.get(cid, {})
	var rows := []
	for p in info.get("pins", []):
		var key: String = p.key
		var spot: Array = PIN_SPOTS.get(cid, {}).get(key, [])
		var city: String = spot[2] if spot.size() == 3 else String(p.label)
		var r := { key = key, city = city, label = names.get(key, city), level = 0, open = false, done = false, built = false, kind = "locked",
			lonlat = Vector2(spot[0], spot[1]) if spot.size() == 3 else Vector2.INF }
		if key.begins_with("L"):
			r.level = int(key.substr(1))
			r.done = r.level <= b
			r.open = access == "open" and r.level <= b + 1
			r.built = BUILT.get(cid, {}).has(r.level)
			r.kind = "done" if r.done else ("locked" if not r.open else ("boss" if r.level == 7 else "level"))
		elif key == "ENDLESS":
			r.open = access == "open" and b >= 1
			r.kind = "endless" if r.open else "locked"
		else:
			r.open = access == "open"
			r.built = true
			r.kind = "spar" if r.open else "locked"
		rows.append(r)
	return rows


func _spawn_pins(cid: String) -> void:
	var i := 0
	for r in _level_rows(cid):
		var p: Node3D = ctl.make_pin(r.kind, "PIN_%s_%s" % [cid, r.key], r.lonlat)
		if p == null:
			continue
		pins[r.key] = p
		_pin_info[r.key] = r
		var target := p.scale * 1.7
		p.scale = Vector3.ONE * 0.001
		var tw := create_tween()
		tw.tween_interval(0.06 * i)
		tw.tween_property(p, "scale", target, 0.35).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		i += 1


func _fill_panel(cid: String) -> void:
	var info: Dictionary = ctl.manifest.countries[cid]
	var access := _country_access(cid)
	var b := GameData.beaten(cid)
	lbl_country.text = String(info.name).to_upper()
	match access:
		"soon": lbl_sub.text = "COMING SOON"
		"locked": lbl_sub.text = "LOCKED · TAKE OVER THE %s FIRST" % String(ctl.manifest.countries[UNLOCK_AFTER[cid]].name).to_upper()
		_: lbl_sub.text = ("%d / 7 TAKEN" % b) if b < 7 else "YOURS · 7 / 7"
	lbl_sub.add_theme_color_override("font_color", CREW if b > 0 and access == "open" else DIM)
	for ch in level_list.get_children():
		ch.queue_free()
	if access == "soon":
		var l := _label("Level design comes later. The globe already knows where it is.", 16, DIM)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		level_list.add_child(l)
		return
	for r in _level_rows(cid):
		var tag := "DONE" if r.done else ("NEXT" if r.open and r.level > 0 else ("OPEN" if r.open else "LOCKED"))
		if r.key == "SPAR": tag = "GYM"
		var head: String = ("%s  %s" % [r.key, String(r.label).to_upper()]) if r.level > 0 else String(r.label).to_upper()
		var btn := _button("%s\n%s · %s" % [head, r.city, tag], func(): _choose(r.key), 17)
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.disabled = not r.open
		var col := CREW if r.done else (GOLD if r.open and r.level > 0 else (CYAN if r.open else DIM))
		(btn.get_theme_stylebox("normal") as StyleBoxFlat).border_color = col
		level_list.add_child(btn)


func _choose(key: String) -> void:
	var r: Dictionary = _pin_info.get(key, {})
	if r.is_empty() or not r.open:
		_toast("Locked")
		return
	if key == "SPAR":
		spar_chosen.emit(country)
	elif key == "ENDLESS":
		_toast("Endless mode isn't built yet")
	elif r.built:
		level_chosen.emit(country, r.level)
	else:
		_toast("%s isn't built yet · the prototype has L01 only" % key)


func _play_takeover(cid: String, from: float, to: float, level: int) -> void:
	if to <= from:
		return
	ctl.set_progress(cid, from)
	var tw := create_tween()
	tw.tween_interval(0.5)
	tw.tween_method(func(v: float): ctl.set_progress(cid, v), from, to, 2.6).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	var r: Dictionary = {}
	for row in _level_rows(cid):
		if row.level == level: r = row
	_toast("%s CLEARED · %s IS YOURS" % [String(r.get("label", "LEVEL")).to_upper(), String(r.get("city", "")).to_upper()], 4.0)


# ───────────── input ─────────────

func _unhandled_input(event: InputEvent) -> void:
	if not visible or _busy:
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_pressed = true
			_press_pos = event.position
			_press_t = Time.get_ticks_msec() / 1000.0
		elif _pressed:
			_pressed = false
			var quick: bool = Time.get_ticks_msec() / 1000.0 - _press_t < 0.35
			if quick and event.position.distance_to(_press_pos) < 14.0:
				_on_tap(event.position)
	elif event is InputEventMouseMotion and state == S.GLOBE and not _pressed:
		_hover(event.position)
	elif event.is_action_pressed("ui_cancel") or event.is_action_pressed("pause"):
		_back()


func _on_tap(pos: Vector2) -> void:
	match state:
		S.TITLE:
			_enter_globe()
		S.GLOBE:
			var cid := pick_country(pos)
			if cid != "":
				_enter_country(cid)
		S.COUNTRY:
			var best := ""
			var best_d := 46.0
			for k in pins:
				var p: Node3D = pins[k]
				var top := p.global_position + p.global_basis.y * 0.06
				if cam.is_position_behind(top):
					continue
				var d := cam.unproject_position(top).distance_to(pos)
				if d < best_d:
					best_d = d
					best = k
			if best != "":
				_choose(best)


## Country under a screen point ("" if none).
func pick_country(pos: Vector2) -> String:
	var ll: Array = ctl.screen_to_lonlat(cam, pos)
	return "" if ll.is_empty() else ctl.country_at(ll[0], ll[1])


func _hover(pos: Vector2) -> void:
	var cid := pick_country(pos)
	ctl.set_highlight(cid, 0.35)
	hover_lbl.visible = cid != ""
	if cid != "":
		var access := _country_access(cid)
		var tag: String = { "open": "TAP TO ENTER", "locked": "LOCKED", "soon": "COMING SOON" }[access]
		hover_lbl.text = "%s\n%s" % [String(ctl.manifest.countries[cid].name).to_upper(), tag]
		hover_lbl.position = pos + Vector2(18, 12)


# ───────────── camera ─────────────

func _cam_to(pos: Vector3, look: Vector3, dur: float) -> void:
	if _cam_tween:
		_cam_tween.kill()
	if dur <= 0.0:
		cam.position = pos
		_look = look
		cam.look_at(_look, Vector3.UP)
		return
	var p0 := cam.position
	var l0 := _look
	_cam_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_cam_tween.tween_method(_cam_step.bind(p0, pos, l0, look), 0.0, 1.0, dur)


func _cam_step(t: float, p0: Vector3, p1: Vector3, l0: Vector3, l1: Vector3) -> void:
	cam.position = p0.lerp(p1, t)
	_look = l0.lerp(l1, t)
	cam.look_at(_look, Vector3.UP)


func _process(delta: float) -> void:
	_t += delta
	if tap_lbl and title_box.visible:
		tap_lbl.modulate.a = 0.55 + 0.45 * sin(_t * 3.2)
	for k in pins:                                    # pins bob a little so they read as tappable
		var p: Node3D = pins[k]
		if is_instance_valid(p) and _pin_info.get(k, {}).get("open", false) and not _pin_info[k].get("done", false):
			p.rotate_object_local(Vector3.UP, delta * 1.2)


# ───────────── world + UI construction ─────────────

func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Color(0.01, 0.013, 0.03)
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.28, 0.34, 0.5)
	e.ambient_light_energy = 0.6
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.glow_enabled = true
	e.glow_hdr_threshold = 0.9
	e.glow_intensity = 0.6
	env.environment = e
	add_child(env)
	sun = DirectionalLight3D.new()
	sun.light_color = Color(1.0, 0.88, 0.7)
	sun.light_energy = 1.7
	sun.shadow_enabled = true
	add_child(sun)
	sun.look_at_from_position(Vector3.ZERO, -SUN_DIR, Vector3.UP)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.5, 0.6, 1.0)
	moon.light_energy = 0.18
	add_child(moon)
	moon.look_at_from_position(Vector3.ZERO, Vector3(-0.7, 0.4, 0.45), Vector3.UP)
	cam = Camera3D.new()
	cam.fov = 26.0
	cam.near = 0.05
	add_child(cam)
	ctl = load(CTL).new()
	ctl.name = "Globe"
	add_child(ctl)
	var globe: Node3D = (load(GLOBE) as PackedScene).instantiate()
	ctl.add_child(globe)
	ctl.attach(globe)
	ctl.set_sun(sun)


func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)

	# title
	title_box = VBoxContainer.new()
	title_box.set_anchors_and_offsets_preset(Control.PRESET_CENTER_LEFT)
	title_box.position = Vector2(80, -130)
	title_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(title_box)
	title_box.add_child(_label("NO NAME", 110, PAPER, 10))
	title_box.add_child(_label("Take the streets. Then take the world.", 22, DIM))
	var sp := Control.new()
	sp.custom_minimum_size = Vector2(0, 48)
	title_box.add_child(sp)
	tap_lbl = _label("TAP TO START", 28, CREW, 4)
	title_box.add_child(tap_lbl)

	# top bar: back + prompt
	top_bar = HBoxContainer.new()
	top_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	top_bar.offset_left = 24
	top_bar.offset_top = 20
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(top_bar)
	btn_back = _button("<  TITLE", _back, 20)
	top_bar.add_child(btn_back)
	hint_lbl = _label("   SPIN THE GLOBE  ·  TAP A COUNTRY", 18, DIM, 3)
	top_bar.add_child(hint_lbl)

	# bottom bar: hideout + spar gym
	bottom_bar = HBoxContainer.new()
	bottom_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_LEFT)
	bottom_bar.offset_left = 24
	bottom_bar.offset_top = -84
	bottom_bar.add_theme_constant_override("separation", 12)
	bottom_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom_bar)
	bottom_bar.add_child(_button("HIDEOUT", func(): hideout_chosen.emit(), 20))
	bottom_bar.add_child(_button("SPAR GYM", func(): spar_chosen.emit(country if country != "" else "usa"), 20))

	# country panel (right)
	panel = PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_RIGHT_WIDE)
	panel.offset_left = -420
	panel.offset_right = -24
	panel.offset_top = 24
	panel.offset_bottom = -24
	var sb := StyleBoxFlat.new()
	sb.bg_color = INK
	sb.border_color = Color(1, 1, 1, 0.08)
	sb.set_border_width_all(1)
	sb.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel", sb)
	root.add_child(panel)
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation", 8)
	panel.add_child(col)
	lbl_country = _label("", 40, PAPER, 6)
	col.add_child(lbl_country)
	lbl_sub = _label("", 17, CREW, 2)
	col.add_child(lbl_sub)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	col.add_child(scroll)
	level_list = VBoxContainer.new()
	level_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	level_list.add_theme_constant_override("separation", 6)
	scroll.add_child(level_list)

	hover_lbl = _label("", 18, PAPER, 4)
	hover_lbl.visible = false
	root.add_child(hover_lbl)
	toast_lbl = _label("", 24, PAPER, 5)
	toast_lbl.anchor_left = 0.0                      # centred over the left two thirds (clear of the level panel)
	toast_lbl.anchor_right = 0.66
	toast_lbl.anchor_top = 1.0
	toast_lbl.anchor_bottom = 1.0
	toast_lbl.offset_top = -150
	toast_lbl.offset_bottom = -110
	toast_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast_lbl.modulate.a = 0.0
	root.add_child(toast_lbl)


func _label(text: String, size: int, color: Color, outline := 0) -> Label:
	var l := Label.new()
	l.text = text
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", color)
	if outline > 0:
		l.add_theme_constant_override("outline_size", outline)
		l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _button(text: String, cb: Callable, size := 18) -> Button:
	var b := Button.new()
	b.text = text
	b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_size_override("font_size", size)
	b.add_theme_color_override("font_color", PAPER)
	b.add_theme_color_override("font_hover_color", Color.WHITE)
	b.add_theme_color_override("font_disabled_color", DIM)
	for st in ["normal", "hover", "pressed", "disabled"]:
		var s := StyleBoxFlat.new()
		s.bg_color = INK if st != "hover" else Color(0.12, 0.1, 0.16, 0.95)
		if st == "pressed": s.bg_color = Color(0.3, 0.05, 0.1, 0.95)
		s.border_color = CYAN
		s.border_width_left = 4
		s.set_content_margin_all(12)
		s.content_margin_left = 16
		b.add_theme_stylebox_override(st, s)
	b.pressed.connect(cb)
	return b


func _toast(text: String, secs := 2.2) -> void:
	toast_lbl.text = text
	var tw := create_tween()
	tw.tween_property(toast_lbl, "modulate:a", 1.0, 0.2)
	tw.tween_interval(secs)
	tw.tween_property(toast_lbl, "modulate:a", 0.0, 0.5)
