extends Node3D
## Hideout scene root. Puts the player on a marker from NN_env_hideout.glb and prints the lights for tuning.
## Marker facing: the current export (2026-12-03) has every marker empty rotated +90° on X, so the facing
## direction is the marker's local +Y and local +Z points down. marker_front() handles both that and the
## intended convention (+Z = Vector3.MODEL_FRONT, like characters), so it keeps working after a Blender fix.
## A camera looks down -Z, so the player's yaw is chosen to point -Z along the marker's front.
##
## Expected scene (scenes/hideout.tscn):
##   Hideout (Node3D, this script)
##   ├─ NN_env_hideout    (instance of res://art/env/NN_env_hideout.glb, not edited)
##   ├─ WorldEnvironment
##   └─ Player            (instance of res://scenes/player/player.tscn)

## Dec 7: the mirror is a real reflection (PlanarMirror + MirrorDouble) and the street door asks where to go next:
## GO OUTSIDE (straight into the next level) or OPEN MAP. app.gd listens to go_outside / open_map.
signal go_outside(country: String, level: int)
signal open_map

@export var spawn_marker := "SPAWN_intro"
@export var env_path: NodePath = ^"NN_env_hideout"
@export var player_path: NodePath = ^"Player"

## Interaction (Dec 7): stand near the shop counter, mirror, clothes rack or tape player and press F (context).
## Dec 16: each spot opens its own menu (HideoutMenu modes): the counter is the jewelry shop, the rack and the mirror
## open the closet (clothes + boss / goon pieces), the boombox by the TV is the tape deck, on its own.
const INTERACT := { "INTERACT_shop": ["SHOP", "shop"], "INTERACT_mirror": ["MIRROR · CLOSET", "closet"],
		"INTERACT_rack": ["CLOSET", "closet"], "INTERACT_tapes": ["RADIO · TAPES", "tapes"] }
const INTERACT_RANGE := 1.7
const DOOR_MESH := "NN_env_hideout_street_door"
const DOOR_RANGE := 1.5
const MIRROR_GLASS := "NN_env_hideout_mirror_glass"
const LEVELS := preload("res://scripts/ui/world_map.gd")   # BUILT: which levels exist

var _spots := []                 ## [marker, label, tab]
var _ui: CanvasLayer
var _prompt: Label
var _menu
var _near := -1
var _door: Vector3
var _door_ui                     ## DoorMenu while the "where to?" pop-up is open
var mirror: PlanarMirror
var double: MirrorDouble


func _ready() -> void:
	var env := get_node_or_null(env_path) as Node3D
	var player := get_node_or_null(player_path) as FPPlayer
	if env == null or player == null:
		push_error("hideout.gd: expected children '%s' and '%s'" % [env_path, player_path])
		return
	var m := env.find_child(spawn_marker, true, false) as Node3D
	if m == null:
		push_error("hideout.gd: marker '%s' not found in the hideout .glb" % spawn_marker)
		return
	var front := marker_front(m)
	player.global_position = m.global_position
	player.set_facing(atan2(-front.x, -front.z))
	print("HIDEOUT spawn %s at %s facing %s" % [spawn_marker, m.global_position, front.normalized()])
	for k in INTERACT:
		var mk := env.find_child(k, true, false) as Node3D
		if mk:
			_spots.append([mk, INTERACT[k][0], INTERACT[k][1]])
	_ui = CanvasLayer.new()                       # in the root viewport: crisp, not PS2-filtered
	_ui.layer = 22
	get_tree().root.add_child.call_deferred(_ui)
	_prompt = UIKit.label("", 20, UIKit.PAPER, 6)
	_prompt.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_prompt.offset_top = -150
	_prompt.offset_left = -200
	_prompt.offset_right = 200
	_prompt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_ui.add_child(_prompt)
	var door := env.find_child(DOOR_MESH, true, false) as MeshInstance3D
	if door:
		_door = (door.global_transform * door.get_aabb()).get_center()
		_spots.append([null, "LEAVE", "door"])
	var glass := env.find_child(MIRROR_GLASS, true, false) as MeshInstance3D
	if glass:
		var stand := env.find_child("MIRROR_stand", true, false) as Node3D
		mirror = PlanarMirror.new()
		mirror.name = "Mirror"
		add_child(mirror)
		mirror.setup(glass, stand.global_position if stand else player.global_position)
		double = MirrorDouble.new()
		double.name = "MirrorDouble"
		add_child(double)
		double.setup(player)
	_menu = HideoutMenu.new()
	_menu.body = player.get_node_or_null("Body")
	if double:
		_menu.extra_bodies = [double]
	_ui.add_child(_menu)
	for l in env.find_children("*", "OmniLight3D", true, false):
		var o := l as OmniLight3D
		print("HIDEOUT light %s energy=%.2f range=%.2f color=%s blender_W=%s" % [o.name, o.light_energy, o.omni_range, o.light_color.to_html(false), o.get_meta("blender_watts", "?")])


## Horizontal facing of a hideout marker (unit vector, y = 0). See the note at the top of this file.
static func marker_front(m: Node3D) -> Vector3:
	var b := m.global_basis
	var f := Vector3(b.z.x, 0.0, b.z.z)
	if f.length() < 0.5:          # +Z is vertical: current export, facing is local +Y
		f = Vector3(b.y.x, 0.0, b.y.z)
	return f.normalized()


func _exit_tree() -> void:
	if (_menu and _menu.is_open()) or (_door_ui and is_instance_valid(_door_ui)):
		get_tree().paused = false
	if _ui and is_instance_valid(_ui):
		_ui.queue_free()                  # takes the menu and the door pop-up with it


func _process(_delta: float) -> void:
	var player := get_node_or_null(player_path) as Node3D
	if player == null or _prompt == null:
		return
	_near = -1
	var best := 99.0
	for i in _spots.size():
		var door: bool = _spots[i][0] == null
		var at: Vector3 = _door if door else _spots[i][0].global_position
		var d := Vector2(at.x - player.global_position.x, at.z - player.global_position.z).length()
		if d < (DOOR_RANGE if door else INTERACT_RANGE) and d < best:
			best = d
			_near = i
	_prompt.text = "F · %s" % _spots[_near][1] if _near >= 0 and not _busy() else ""


func _busy() -> bool:
	return _menu.is_open() or (_door_ui != null and is_instance_valid(_door_ui))


func _unhandled_input(event: InputEvent) -> void:
	if _near >= 0 and event.is_action_pressed("context") and not _busy():
		_prompt.text = ""
		if _spots[_near][2] == "door":
			_open_door()
		else:
			_menu.open(_spots[_near][2])
		get_viewport().set_input_as_handled()


## The next level to play: the lowest open level not taken yet in the USA (the only country so far), or the last built one.
static func next_level() -> Array:
	var country := "usa"
	var built: Dictionary = LEVELS.BUILT.get(country, {})
	var want := GameData.next_level(country)
	if want == 0:
		want = 7
	if built.has(want):
		return [country, want, false]
	var best := 0
	for k in built:
		if int(k) <= want:
			best = maxi(best, int(k))
	return [country, best, true]                     # true = a replay (the next one isn't built yet)


## "Where to?" pop-up at the street door (Dec 7): GO OUTSIDE = straight into the next level, OPEN MAP = the globe.
func _open_door() -> void:
	var nx := next_level()
	var title := "LEVEL %d" % nx[1]
	var path: String = LEVELS.BUILT.get(nx[0], {}).get(nx[1], "")
	if path != "":
		var st := load(path) as PackedScene
		var lvl := st.instantiate() if st else null
		if lvl and "title" in lvl:
			title = "%s · %s" % [lvl.title, lvl.subtitle]
		if lvl:
			lvl.free()
	_door_ui = DoorMenu.new()
	_ui.add_child(_door_ui)
	_door_ui.build(("Replay: " if nx[2] else "Next: ") + title, nx[1] > 0)
	_door_ui.chosen.connect(func(what: String):
		_door_ui = null
		if what == "outside":
			go_outside.emit(nx[0], nx[1])
		elif what == "map":
			open_map.emit())


func _close_door() -> void:
	if _door_ui:
		_door_ui.finish("stay")


## The door pop-up. A CanvasLayer that keeps running while the tree is paused, so Esc can close it.
class DoorMenu extends CanvasLayer:
	signal chosen(what: String)            ## "outside" | "map" | "stay"

	func _init() -> void:
		layer = 42
		process_mode = Node.PROCESS_MODE_ALWAYS

	func build(next_text: String, can_go: bool) -> void:
		get_tree().paused = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		add_child(UIKit.shade())
		var cc := CenterContainer.new()
		cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		add_child(cc)
		var p := UIKit.panel(Vector2(460, 0))
		cc.add_child(p)
		var v := UIKit.vbox(12)
		p.add_child(v)
		v.add_child(UIKit.label("HIT THE STREETS?", 30, UIKit.PAPER, 6))
		v.add_child(UIKit.label(next_text, 15, UIKit.DIM))
		var go := UIKit.button("GO OUTSIDE", func(): finish("outside"), 22, UIKit.GOOD)
		go.disabled = not can_go
		v.add_child(go)
		v.add_child(UIKit.button("OPEN MAP", func(): finish("map"), 22))
		v.add_child(UIKit.button("STAY  (Esc)", func(): finish("stay"), 16, UIKit.DIM))
		go.grab_focus.call_deferred()

	func finish(what: String) -> void:
		if is_queued_for_deletion():
			return
		get_tree().paused = false
		if what == "stay":
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		queue_free()
		chosen.emit(what)

	func _unhandled_input(event: InputEvent) -> void:
		if event.is_action_pressed("pause"):
			get_viewport().set_input_as_handled()
			finish("stay")
