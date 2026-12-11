class_name SettingsPanel
extends PanelContainer
## Settings screen, built from GameData.SCHEMA (the prototype's tuning panel): sliders, option lists and switches,
## grouped in sections, applied live (GameData.cfg_set writes the file and emits cfg_changed; the camera, audio and
## combat read the new value on the next frame). Used by the pause menu and the title / world map.
## Add a setting: give it a default in GameData.DEFAULTS and an entry in GameData.SCHEMA, then put its key in a
## SECTIONS list below (keys not listed land in "Other").

signal closed

const SECTIONS := [
	["COMBAT", ["parry_window", "parry_grace", "enemy_speed", "max_attackers", "parry_cancel", "parry_kill", "armor_parry"]],
	["CONTROLS", ["stance_mode", "flick_px", "sens", "soft_lock", "touch_ui", "touch_layout", "touch_sens"]],
	["SCREEN", ["fov", "hitstop", "shake", "fullscreen", "gore"]],
	["AUDIO", ["master", "music", "sfx", "audio_tells"]],
	["HELP", ["attack_timer", "timing", "stance_hud"]],
]

var _rows := {}               ## key -> refresh Callable
var _wipe_armed := -1e9


func _init() -> void:
	var s := StyleBoxFlat.new()
	s.bg_color = UIKit.INK
	s.border_color = Color(1, 1, 1, 0.08)
	s.set_border_width_all(1)
	s.set_content_margin_all(22)
	add_theme_stylebox_override("panel", s)
	custom_minimum_size = Vector2(640, 520)
	process_mode = Node.PROCESS_MODE_ALWAYS
	var root := UIKit.vbox(10)
	add_child(root)
	var head := UIKit.hbox()
	head.add_child(UIKit.label("SETTINGS", 34, UIKit.PAPER, 6))
	var sp := Control.new()
	sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(sp)
	head.add_child(UIKit.button("BACK", func(): closed.emit(), 18))
	root.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	root.add_child(scroll)
	var list := UIKit.vbox(6)
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(list)
	var used := {}
	for sec in SECTIONS:
		list.add_child(_section(sec[0]))
		for k in sec[1]:
			if GameData.DEFAULTS.has(k):
				list.add_child(_row(k))
				used[k] = true
	var other := []
	for s2 in GameData.SCHEMA:
		if not used.has(s2.k):
			other.append(s2.k)
	if other.size() > 0:
		list.add_child(_section("OTHER"))
		for k in other:
			list.add_child(_row(k))
	var foot := UIKit.hbox()
	foot.add_child(UIKit.button("RESET SETTINGS", func():
		GameData.reset_cfg()
		_refresh_all(), 15, UIKit.WARN))
	var wipe := UIKit.button("RESET PROGRESS", Callable(), 15, UIKit.HOT)
	wipe.pressed.connect(func():
		if Fight.real_ms() - _wipe_armed > 2500.0:
			_wipe_armed = Fight.real_ms()
			wipe.text = "PRESS AGAIN TO WIPE"
			return
		GameData.reset_progress()
		wipe.text = "PROGRESS WIPED")
	foot.add_child(wipe)
	root.add_child(foot)


func _section(t: String) -> Control:
	var l := UIKit.label(t, 13, UIKit.CYAN)
	l.custom_minimum_size.y = 26
	l.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	return l


func _row(k: String) -> Control:
	var s: Dictionary = GameData.schema_for(k)
	var row := UIKit.hbox(14)
	var name_l := UIKit.label(s.get("label", k), 15)
	name_l.custom_minimum_size.x = 250
	name_l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	name_l.tooltip_text = s.get("hint", "")
	row.add_child(name_l)
	if s.get("bool", false):
		var cb := CheckButton.new()
		cb.button_pressed = GameData.cfg_get(k)
		cb.toggled.connect(func(on): GameData.cfg_set(k, on))
		row.add_child(cb)
		_rows[k] = func(): cb.set_pressed_no_signal(GameData.cfg_get(k))
	elif s.has("options"):
		var ob := OptionButton.new()
		ob.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ob.add_theme_font_size_override("font_size", 14)
		var opts: Array = s.options
		for i in opts.size():
			ob.add_item(opts[i][1], i)
		var sel := func():
			for i in opts.size():
				if opts[i][0] == GameData.cfg_get(k):
					ob.select(i)
		sel.call()
		ob.item_selected.connect(func(i): GameData.cfg_set(k, opts[i][0]))
		row.add_child(ob)
		_rows[k] = sel
	else:
		var sl := HSlider.new()
		sl.min_value = s.min
		sl.max_value = s.max
		sl.step = s.step
		sl.value = float(GameData.cfg_get(k))
		sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sl.custom_minimum_size.x = 200
		var val := UIKit.label("", 15, UIKit.GOOD)
		val.custom_minimum_size.x = 76
		val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		@warning_ignore("shadowed_variable_base_class")
		var show := func(): val.text = "%s%s" % [_fmt(float(GameData.cfg_get(k)), float(s.step)), s.get("unit", "")]
		show.call()
		sl.value_changed.connect(func(v):
			GameData.cfg_set(k, v)
			show.call())
		row.add_child(sl)
		row.add_child(val)
		_rows[k] = func():
			sl.set_value_no_signal(float(GameData.cfg_get(k)))
			show.call()
	if s.get("hint", "") != "":
		var box := UIKit.vbox(0)
		box.add_child(row)
		var h := UIKit.label(s.hint, 11, UIKit.DIM)
		h.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		box.add_child(h)
		return box
	return row


static func _fmt(v: float, step: float) -> String:
	if step >= 1.0:
		return str(roundi(v))
	return ("%.2f" % v).rstrip("0").rstrip(".")


func _refresh_all() -> void:
	for k in _rows:
		_rows[k].call()
