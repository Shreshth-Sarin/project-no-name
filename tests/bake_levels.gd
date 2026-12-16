extends Node
## Level bake (Dec 14): builds each level's layout JSON into its scene (scenes/levels/<country>_L<nn>.tscn), so the
## level is pre-built and editable in Godot: Environment, Geometry (kit piece instances), Scenes (props, crates,
## gates, door leaves), Lights and Logic (LevelMarker nodes). LevelAlley then reads everything from the scene.
## Needs the kit module scenes first (tests/bake_kit_modules.tscn).
##
## SAFE BY DEFAULT: a level whose scene is already pre-built (has a Logic node) is skipped, so edits made in Godot are
## never overwritten. To rebuild a level from its JSON on purpose (throwing away its Godot edits), put its number in
## FORCE below and run again.
## Run: godot --path . res://tests/bake_levels.tscn      Log: res://tests/_out/bake_levels.txt

const COUNTRY := "usa"
const LEVELS := [1, 2, 3, 4, 5, 6, 7]
const FORCE: Array[int] = []                       ## level numbers to rebuild from JSON even if already pre-built
const LEVEL_MARKER := preload("res://scripts/world/level_marker.gd")
const GROUPS := [["Spawn", ["SPAWN"]], ["Areas", ["AREA_"]], ["Doors", ["DOOR_"]], ["Ambush", ["AMBUSH_"]],
	["Gates", ["GATE_", "TRIGGER_"]], ["Boss", ["BOSS"]], ["Loot", ["LOOT_", "TAPE"]],
	["Hazards", ["HAZARD_", "LEDGE_", "TRAIN_", "CAR_", "BREAKER", "LIGHT_GROUP_"]]]
const SKIP_INFO := ["cells", "scenes", "markers", "lights"]

var _lines := PackedStringArray()


func _p(t: String) -> void:
	print(t)
	_lines.append(t)


func _ready() -> void:
	for n in LEVELS:
		_bake(n)
	_p("BAKE_DONE")
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	var f := FileAccess.open("res://tests/_out/bake_levels.txt", FileAccess.WRITE)
	f.store_string("\n".join(_lines))
	f.close()
	get_tree().quit()


func _bake(n: int) -> void:
	var path := "res://scenes/levels/%s_L%02d.tscn" % [COUNTRY, n]
	if not ResourceLoader.exists(path):
		_p("BAKE L%02d: no scene %s" % [n, path])
		return
	var root: Node3D = (load(path) as PackedScene).instantiate()
	if root.has_node("Logic") and not FORCE.has(n):
		_p("BAKE L%02d: already pre-built, skipped (add %d to FORCE to rebuild from JSON)" % [n, n])
		root.free()
		return
	for c in root.get_children():                   # a forced rebuild: drop the old build
		root.remove_child(c)
		c.free()
	root.bake_mode = true
	add_child(root)
	var L: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(root.level_json))
	root.L = L
	root._build_env()
	root._build_geometry()
	root._build_lights()
	root._build_extra_lights()
	_build_logic(root, L)
	var info := {}
	for k in L:
		if not (k in SKIP_INFO):
			info[k] = L[k]
	root.layout_info = info
	# built into Scenes / Lights now. Fresh typed arrays: empty arrays loaded from a scene can be one shared object,
	# and clearing it in place wrote all of them with one type.
	root.crates = Array([], TYPE_VECTOR3, &"", null)
	root.string_runs = Array([], TYPE_VECTOR3, &"", null)
	root.poles = Array([], TYPE_VECTOR4, &"", null)
	root.flicker_lights = Array(Array(root.flicker_lights).duplicate(), TYPE_STRING, &"", null)
	root.bake_mode = false
	remove_child(root)
	_own(root, root)
	var ps := PackedScene.new()
	var err := ps.pack(root)
	if err == OK:
		err = ResourceSaver.save(ps, path)
	var geo: int = root.get_node("Geometry").get_child_count()
	var props: int = root.get_node("Scenes").get_child_count()
	var lights: int = root.get_node("Lights").get_child_count() if root.has_node("Lights") else 0
	var marks: int = root.get_node("Logic").find_children("*", "Marker3D", true, false).filter(func(m): return m.get_script() == LEVEL_MARKER).size()
	_p("BAKE L%02d %s: %s  geometry %d, props %d, lights %d, markers %d" % [n, root.title, "saved" if err == OK else "ERROR " + error_string(err), geo, props, lights, marks])
	root.free()


func _build_logic(root: Node3D, L: Dictionary) -> void:
	var logic := Node3D.new()
	logic.name = "Logic"
	root.add_child(logic)
	var folders := {}
	for g in GROUPS:
		var f := Node3D.new()
		f.name = g[0]
		logic.add_child(f)
		folders[g[0]] = f
	var other := Node3D.new()
	other.name = "Other"
	logic.add_child(other)
	for k in L.markers:
		var m: Dictionary = L.markers[k]
		var lm: Marker3D = LEVEL_MARKER.new()
		lm.name = k
		var at := _v(m.pos) if m.has("pos") else Vector3.ZERO
		lm.position = at
		var data := {}
		var points := {}
		for f in m:
			if f == "pos":
				continue
			var v = m[f]
			if v is Array and v.size() == 3 and v.all(func(x): return x is float or x is int):
				points[f] = _v(v)
			else:
				data[f] = v
		lm.data = data
		var parent: Node3D = other
		for g in GROUPS:
			for pre in g[1]:
				if String(k).begins_with(pre):
					parent = folders[g[0]]
		parent.add_child(lm)
		for f in points:
			var c := Marker3D.new()
			c.name = f
			c.gizmo_extents = 0.25
			lm.add_child(c)
			c.position = points[f] - at
	for f in folders.values():
		if f.get_child_count() == 0:
			f.free()
	if other.get_child_count() == 0:
		other.free()


## Owner = the level root for every node the bake made. Kit piece instances keep their insides (owned by the piece).
func _own(n: Node, root: Node) -> void:
	for c in n.get_children():
		c.owner = root
		if c.scene_file_path == "":
			_own(c, root)


static func _v(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
