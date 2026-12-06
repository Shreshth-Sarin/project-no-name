extends Node
## App flow (on scenes/main.tscn): title → world map (globe C2) → level / hideout / spar gym → back to the map.
## The map renders crisp in the root viewport; the game scenes go into PS2View's SubViewport (own World3D, so the
## globe and an alley never share a world) and get the PS2 post stack + combat HUD.
##
## Scene (scenes/main.tscn):
##   Main (Node, this script)
##   ├─ PS2View (Control) → SubViewport   game scenes are added here
##   └─ HUD (CanvasLayer) → CombatHUD, ShaderTuner
## The world map (scenes/ui/world_map.tscn) and a small in-game bar (MAP button) are added by code.

const WORLD_MAP := "res://scenes/ui/world_map.tscn"
const HIDEOUT := "res://scenes/hideout/hideout.tscn"
const SPAR := "res://scenes/levels/spar.tscn"
const HIDEOUT_GRADE := [Color("#1a0f08"), Color("#fff0d8"), 0.35]

@onready var view = $PS2View            # PS2View (untyped so the file parses before the class is registered)
@onready var hud: CanvasLayer = $HUD

var map                               # world_map.gd
var sv: SubViewport
var content: Node
var game_bar: CanvasLayer
var where := ""                       # "map" | "level" | "hideout" | "spar"
var _mouse_was_free := false


func _ready() -> void:
	sv = view.get_sub_viewport()
	sv.own_world_3d = true
	_build_game_bar()
	show_map("title")


## mode: "title" | "globe". result: what a level reported (map plays the takeover on a win).
func show_map(mode := "globe", result := {}) -> void:
	_unload()
	where = "map"
	view.visible = false
	hud.visible = false
	game_bar.visible = false
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	RenderingServer.global_shader_parameter_set(&"ps2_snap_grid", Vector2.ZERO)   # no PS2 vertex wobble on the map
	if map == null:
		map = (load(WORLD_MAP) as PackedScene).instantiate()
		add_child(map)
		map.level_chosen.connect(start_level)
		map.hideout_chosen.connect(go_hideout)
		map.spar_chosen.connect(go_spar)
	map.activate(mode, result)


func start_level(country: String, level: int) -> void:
	var path: String = map.BUILT.get(country, {}).get(level, "")
	if path == "":
		return
	var lvl = (load(path) as PackedScene).instantiate()
	_enter_game(lvl, "level")
	if lvl.has_signal("finished"):
		lvl.finished.connect(func(r: Dictionary): show_map.call_deferred("globe", r))


func go_hideout() -> void:
	_enter_game((load(HIDEOUT) as PackedScene).instantiate(), "hideout")
	view.set_grade(HIDEOUT_GRADE[0], HIDEOUT_GRADE[1], HIDEOUT_GRADE[2])


func go_spar(_country := "usa") -> void:
	_enter_game((load(SPAR) as PackedScene).instantiate(), "spar")


func _enter_game(scene: Node, kind: String) -> void:
	_unload()
	if map:
		map.deactivate()
	where = kind
	view.visible = true
	hud.visible = true
	game_bar.visible = true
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
	Fight.player = null
	Fight.combat = null
	Fight.cinematic = false
	Engine.time_scale = 1.0


func _build_game_bar() -> void:
	game_bar = CanvasLayer.new()
	game_bar.layer = 20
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
	b.pressed.connect(func(): show_map("globe"))
	game_bar.add_child(b)
	game_bar.visible = false


func _process(_delta: float) -> void:
	_mouse_was_free = Input.mouse_mode == Input.MOUSE_MODE_VISIBLE


func _unhandled_input(event: InputEvent) -> void:
	# Esc / pause frees the mouse (FPPlayer); a second press, with the mouse already free, goes back to the map.
	if where != "map" and event.is_action_pressed("pause") and _mouse_was_free:
		show_map("globe")
