class_name GameMenus
extends CanvasLayer
## The in-game screens, owned by app.gd: PAUSE (Esc), SETTINGS, KNOCKED OUT (death + retry) and the level RESULT.
## Port of index.html #pause / #dead / #result (prototype pause(), die(), levelComplete()).
## While a screen is up the scene tree is paused (get_tree().paused; Fight stops its clock) and the mouse is free.
## This layer keeps running while paused (process_mode ALWAYS), like a Unity UI that ignores Time.timeScale.

signal resumed
signal retry_checkpoint
signal restart_level
signal to_map
signal continue_on               ## result screen: back to the map (takeover animation)

var screen := ""                 ## "" | "pause" | "settings" | "dead" | "result"
var _root: Control
var _settings_from := ""         ## screen to return to when settings close


func _init() -> void:
	layer = 40
	process_mode = Node.PROCESS_MODE_ALWAYS


func is_open() -> bool:
	return screen != ""


func close() -> void:
	_clear()
	screen = ""


func _clear() -> void:
	if _root and is_instance_valid(_root):
		_root.queue_free()
	_root = null


func _frame(center := true) -> Control:
	_clear()
	_root = Control.new()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_root)
	_root.add_child(UIKit.shade())
	if not center:
		return _root
	var cc := CenterContainer.new()
	cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.add_child(cc)
	return cc


## info: { title, sub, checkpoint (String: "area 2" / "the boss" / "") }
func open_pause(info: Dictionary) -> void:
	screen = "pause"
	var cc := _frame()
	var row := UIKit.hbox(24)
	cc.add_child(row)
	var left := UIKit.vbox(10)
	left.custom_minimum_size.x = 330
	row.add_child(left)
	left.add_child(UIKit.label("PAUSED", 56, UIKit.PAPER, 8))
	if info.get("title", "") != "":
		left.add_child(UIKit.label(info.title, 15, UIKit.GOOD))
	left.add_child(UIKit.label("", 6))
	var first := UIKit.button("RESUME", func(): resumed.emit())
	left.add_child(first)
	if info.get("checkpoint", "") != "":
		left.add_child(UIKit.button("RESTART FROM %s" % String(info.checkpoint).to_upper(), func(): retry_checkpoint.emit()))
	if info.get("restart", false):
		left.add_child(UIKit.button("RESTART LEVEL", func(): restart_level.emit()))
	left.add_child(UIKit.button("SETTINGS", func(): open_settings("pause")))
	left.add_child(UIKit.button("QUIT TO MAP", func(): to_map.emit(), 20, UIKit.HOT))
	left.add_child(UIKit.label("Esc · resume", 12, UIKit.DIM))
	if not Fight.stats.is_empty():
		var p := UIKit.panel(Vector2(380, 0))
		var v := UIKit.vbox(8)
		v.add_child(UIKit.label("THIS RUN", 13, UIKit.CYAN))
		v.add_child(UIKit.stats_grid())
		p.add_child(v)
		row.add_child(p)
	first.grab_focus.call_deferred()


## from: the screen to go back to ("pause", or "" when opened from the map)
func open_settings(from := "") -> void:
	_settings_from = from
	screen = "settings"
	var cc := _frame()
	var sp := SettingsPanel.new()
	sp.custom_minimum_size = Vector2(760, minf(640.0, get_viewport().get_visible_rect().size.y - 60.0))
	sp.closed.connect(func():
		if _settings_from == "pause":
			open_pause(_last_pause)
		else:
			close())
	cc.add_child(sp)


var _last_pause := {}

func remember_pause(info: Dictionary) -> void:
	_last_pause = info


## info: { sub (where the retry starts) }
func open_dead(info: Dictionary) -> void:
	screen = "dead"
	var cc := _frame()
	var v := UIKit.vbox(10)
	v.custom_minimum_size.x = 420
	cc.add_child(v)
	var t := UIKit.label("KNOCKED OUT", 64, UIKit.HOT, 8)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(t)
	var s := UIKit.label(info.get("sub", ""), 15, UIKit.PAPER)
	s.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(s)
	v.add_child(UIKit.label("", 4))
	var retry := UIKit.button("RETRY  (R)", func(): retry_checkpoint.emit())
	v.add_child(retry)
	v.add_child(UIKit.button("RESTART LEVEL", func(): restart_level.emit()))
	v.add_child(UIKit.button("BACK TO THE MAP", func(): to_map.emit(), 20, UIKit.HOT))
	retry.grab_focus.call_deferred()


## info: { title, sub, cash, loot (names of pieces new in the closet, Dec 16) }
func open_result(info: Dictionary) -> void:
	screen = "result"
	var cc := _frame()
	var p := UIKit.panel(Vector2(560, 0))
	cc.add_child(p)
	var v := UIKit.vbox(10)
	p.add_child(v)
	v.add_child(UIKit.label(info.get("title", "LEVEL CLEARED"), 44, UIKit.PAPER, 6))
	v.add_child(UIKit.label(info.get("sub", ""), 15, UIKit.GOOD))
	v.add_child(UIKit.stats_grid())
	v.add_child(UIKit.label("Cash on you: $%d" % int(GameData.save.get("cash", 0)), 15, UIKit.PAPER))
	var loot: Array = info.get("loot", [])                # Dec 16: what turned up in the hideout closet
	if not loot.is_empty():
		var names := ", ".join(PackedStringArray(loot.slice(0, 6)))
		if loot.size() > 6:
			names += " and %d more" % (loot.size() - 6)
		var l := UIKit.label("NEW IN YOUR CLOSET: %s" % names, 14, UIKit.CYAN)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		l.custom_minimum_size.x = 500
		v.add_child(l)
	var b := UIKit.hbox()
	var go := UIKit.button("CONTINUE", func(): continue_on.emit())
	b.add_child(go)
	b.add_child(UIKit.button("REPLAY", func(): restart_level.emit()))
	v.add_child(b)
	go.grab_focus.call_deferred()


func _unhandled_input(event: InputEvent) -> void:
	if screen == "dead" and event is InputEventKey and event.pressed and not event.echo and event.physical_keycode == KEY_R:
		retry_checkpoint.emit()
		get_viewport().set_input_as_handled()
	elif screen == "settings" and event.is_action_pressed("pause"):
		if _settings_from == "pause":
			open_pause(_last_pause)
		else:
			close()
		get_viewport().set_input_as_handled()
