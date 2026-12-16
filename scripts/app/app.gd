extends Node
## App flow (on scenes/main.tscn): title → world map (globe C2) → level / hideout / spar gym → back to the map.
## The map renders crisp in the root viewport; the game scenes go into PS2View's SubViewport (own World3D, so the
## globe and an alley never share a world) and get the PS2 post stack + combat HUD.
##
## Scene (scenes/main.tscn):
##   Main (Node, this script)
##   ├─ PS2View (Control) → SubViewport   game scenes are added here
##   └─ HUD (CanvasLayer) → CombatHUD, ShaderTuner
## The world map (scenes/ui/world_map.tscn), the menus (GameMenus: pause, settings, knocked out, results), the
## settings button on the map and the Audio hookup are added by code.
## Pause (Dec 7): Esc in a level / the gym / the hideout opens the pause menu and pauses the tree; the fight clock
## (Fight.now) stops with it. Dying shows KNOCKED OUT with a retry from the last area reached (checkpoint), a win
## shows the run's stats before the map plays the takeover.

const WORLD_MAP := "res://scenes/ui/world_map.tscn"
const HIDEOUT := "res://scenes/hideout/hideout.tscn"
const SPAR := "res://scenes/levels/spar.tscn"
const HIDEOUT_GRADE := [Color("#1a0f08"), Color("#fff0d8"), 0.35]
const MAP_MUSIC := "res://data/audio/music/gully_rhodes.tres"
const SPAR_MUSIC := "res://data/audio/music/corner_soul.tres"
## Hideout tape player: tracks in the order of GameData.save.hideout_track.
const TAPES := ["res://data/audio/music/fire_escape_keys.tres", "res://data/audio/music/gully_rhodes.tres", "res://data/audio/music/corner_soul.tres"]

@onready var view = $PS2View            # PS2View (untyped so the file parses before the class is registered)
@onready var hud: CanvasLayer = $HUD

var map                               # world_map.gd
var sv: SubViewport
var content: Node
var game_bar: CanvasLayer
var where := ""                       # "map" | "level" | "hideout" | "spar"
var menus: GameMenus
var map_bar: CanvasLayer
var _level := { country = "", level = 0 }   # what is loaded, for restarts
var _deaths := 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS            # Esc must reach us while the tree is paused
	view.process_mode = Node.PROCESS_MODE_PAUSABLE     # ...but the game (and its 3D world) stops
	hud.process_mode = Node.PROCESS_MODE_PAUSABLE
	sv = view.get_sub_viewport()
	sv.own_world_3d = true
	sv.audio_listener_enable_3d = true
	_build_game_bar()
	_build_map_bar()
	menus = GameMenus.new()
	add_child(menus)
	menus.resumed.connect(resume)
	menus.retry_checkpoint.connect(func(): _restart(true))
	menus.restart_level.connect(func(): _restart(false))
	menus.to_map.connect(func(): show_map("globe"))
	menus.continue_on.connect(func(): show_map("globe", _last_result))
	GameData.cfg_changed.connect(_on_cfg)
	_apply_window()
	show_map("title")


## mode: "title" | "globe". result: what a level reported (map plays the takeover on a win).
func show_map(mode := "globe", result := {}) -> void:
	_unpause()
	menus.close()
	_unload()
	where = "map"
	view.visible = false
	hud.visible = false
	game_bar.visible = false
	map_bar.visible = true
	Audio.music_play(MAP_MUSIC, 0)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	RenderingServer.global_shader_parameter_set(&"ps2_snap_grid", Vector2.ZERO)   # no PS2 vertex wobble on the map
	if map == null:
		map = (load(WORLD_MAP) as PackedScene).instantiate()
		map.process_mode = Node.PROCESS_MODE_PAUSABLE
		add_child(map)
		map.level_chosen.connect(start_level)
		map.hideout_chosen.connect(go_hideout)
		map.spar_chosen.connect(go_spar)
	map.activate(mode, result)


## start_area: the area to start in (checkpoint retry); the boss court skips the boss intro.
func start_level(country: String, level: int, start_area := 0, keep_stats := false) -> void:
	var path: String = map.BUILT.get(country, {}).get(level, "")
	if path == "":
		return
	_level = { country = country, level = level }
	var lvl = (load(path) as PackedScene).instantiate()
	if "start_area" in lvl:
		lvl.start_area = start_area
	var stats := Fight.stats.duplicate(true)
	_enter_game(lvl, "level")
	if keep_stats:
		Fight.stats = stats
		Fight.stats["deaths"] = _deaths
	else:
		_deaths = 0
	if lvl.has_signal("finished"):
		lvl.finished.connect(_on_level_finished)


var _last_result := {}

func _on_level_finished(r: Dictionary) -> void:
	_last_result = r
	_pause()
	if r.get("won", false):
		menus.open_result({ title = r.get("title", "LEVEL CLEARED"), sub = r.get("sub", ""), loot = r.get("loot", []) })
	else:
		_deaths += 1
		Fight.stats["deaths"] = _deaths
		menus.open_dead({ sub = r.get("retry_label", "") })


func _restart(from_checkpoint: bool) -> void:
	var cp := 0
	if from_checkpoint and content and "checkpoint_area" in content:
		cp = content.checkpoint_area
	var c: String = _level.country
	var l: int = _level.level
	_unpause()
	menus.close()
	if where == "spar":
		go_spar()
		return
	start_level(c, l, cp, from_checkpoint)


func go_hideout() -> void:
	var h := (load(HIDEOUT) as PackedScene).instantiate()
	_enter_game(h, "hideout")
	if h.has_signal("go_outside"):                    # the street door's pop-up (Dec 7)
		h.go_outside.connect(func(country: String, level: int): start_level.call_deferred(country, level))
		h.open_map.connect(func(): show_map.call_deferred("globe"))
	view.set_grade(HIDEOUT_GRADE[0], HIDEOUT_GRADE[1], HIDEOUT_GRADE[2])
	Audio.music_stop(0.3)
	Audio.music_play(TAPES[clampi(int(GameData.save.get("hideout_track", 0)), 0, TAPES.size() - 1)], 1)


func go_spar(_country := "usa") -> void:
	_enter_game((load(SPAR) as PackedScene).instantiate(), "spar")
	Audio.music_play(SPAR_MUSIC, 1)


func _enter_game(scene: Node, kind: String) -> void:
	_unpause()
	menus.close()
	_unload()
	if map:
		map.deactivate()
	where = kind
	view.visible = true
	hud.visible = true
	game_bar.visible = true
	map_bar.visible = false
	view.snap_grid = view.snap_grid                     # re-applies the PS2 wobble global
	sv.add_child(scene)
	content = scene


func _unload() -> void:
	if content and is_instance_valid(content):
		sv.remove_child(content)
		content.queue_free()
	content = null
	Fight.enemies.clear()
	Fight.boxes.clear()
	Fight.box_y.clear()
	Fight.ground_fn = Callable()
	Fight.hazards.clear()
	Fight.player = null
	Fight.combat = null
	Fight.cinematic = false
	Fight.cine_target = null
	Fight.spawns_left = 0
	Engine.time_scale = 1.0


func _build_game_bar() -> void:
	game_bar = CanvasLayer.new()
	game_bar.layer = 20
	game_bar.process_mode = Node.PROCESS_MODE_PAUSABLE
	add_child(game_bar)
	var b := Button.new()
	b.text = "<  MAP"
	b.focus_mode = Control.FOCUS_NONE
	b.position = Vector2(16, 16)
	b.add_theme_font_size_override("font_size", 16)
	var s := StyleBoxFlat.new()
	s.bg_color = Color(0.035, 0.035, 0.06, 0.8)
	s.border_color = Color("#4cc9f0")
	s.border_width_left = 3
	s.set_content_margin_all(8)
	for st in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, s)
	b.pressed.connect(pause_game)
	b.text = "II  PAUSE"
	game_bar.add_child(b)
	game_bar.visible = false


## Settings button on the title / globe (top right).
func _build_map_bar() -> void:
	map_bar = CanvasLayer.new()
	map_bar.layer = 21
	add_child(map_bar)
	var b := UIKit.button("SETTINGS", func(): menus.open_settings(""), 16)
	b.focus_mode = Control.FOCUS_NONE
	b.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	b.offset_left = -150
	b.offset_right = -16
	b.offset_top = 16
	b.offset_bottom = 54
	map_bar.add_child(b)


# ───────────── pause ─────────────

func _pause() -> void:
	get_tree().paused = true
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


func _unpause() -> void:
	get_tree().paused = false


func pause_game() -> void:
	if where == "map" or menus.is_open():
		return
	_pause()
	var info := { title = "", checkpoint = "" }
	if where == "level" and content:
		info.title = "%s · %s" % [content.title, content.subtitle] if "title" in content else ""
		info.restart = true
		if "checkpoint_area" in content and content.checkpoint_area > 0:
			info.checkpoint = content.checkpoint_label()
	elif where == "spar":
		info.title = "SPAR GYM"
	elif where == "hideout":
		info.title = "THE HIDEOUT"
	menus.remember_pause(info)
	menus.open_pause(info)


func resume() -> void:
	menus.close()
	_unpause()
	if where != "map":
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("pause") and where != "map":
		if menus.screen == "pause":
			resume()
		elif not menus.is_open():
			pause_game()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	# the window lost focus or the phone backgrounded the app: pause the fight
	if (what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_APPLICATION_PAUSED) and where in ["level", "spar"]:
		pause_game()


func _on_cfg(key: String, _v: Variant) -> void:
	if key == "fullscreen":
		_apply_window()


func _apply_window() -> void:
	if OS.has_feature("editor") and DisplayServer.get_name() == "headless":
		return
	var fs: bool = GameData.cfg_get("fullscreen")
	var want := DisplayServer.WINDOW_MODE_FULLSCREEN if fs else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.window_get_mode() != want and (fs or DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN):
		DisplayServer.window_set_mode(want)
