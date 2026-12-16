@tool
class_name LevelMarker
extends Marker3D
## One layout marker of a level: a spawn door, an ambush perch, an area, a gate, the boss spot, a loot spot, a hazard
## path... (Dec 14: baked from the Blender layout JSON into the level scene, so the logic is visible and editable).
##   The node NAME is the marker's key; its prefix says what it is: DOOR_, AMBUSH_, AREA_, GATE_, TRIGGER_, BOSS_spot,
##   SPAWN_player, LOOT_, TAPE, HAZARD_, LEDGE_, TRAIN_, CAR_, BREAKER, LIGHT_GROUP_ ... (LevelAlley and LevelHazards
##   look markers up by these names, so keep them when you duplicate one: DOOR_00 → DOOR_07 is fine).
##   The node's position is the marker's "pos".
##   Point fields are child Marker3D nodes named after the field (entry, land, lo, hi, path_start, kill_lo ...):
##   select one and drag it. Every other field lives in `data` (Inspector), e.g. area = "B", tell_s = 0.6.
## In the editor the marker draws what it means: door → entry arrow (green), ambush → landing line (orange),
## area → its box (cyan), hazard box (red). LevelAlley rebuilds its marker table from these nodes when the level
## starts (LevelAlley._layout_from_scene).

## The marker's other fields (anything that is not a point).
@export var data: Dictionary = {}

var _lines: MeshInstance3D
var _redraw_t := 0.0


## The marker as the layout JSON had it: data + pos + one [x, y, z] per point child.
func to_dict() -> Dictionary:
	var d := data.duplicate(true)
	var p := global_position if is_inside_tree() else position
	d["pos"] = [p.x, p.y, p.z]
	for c in get_children():
		if c is Marker3D and c.get_script() != get_script():
			var q: Vector3 = (c as Node3D).global_position if is_inside_tree() else position + (c as Node3D).position
			d[String(c.name)] = [q.x, q.y, q.z]
	return d


func kind() -> String:
	var n := String(name)
	return n.get_slice("_", 0) + "_" if "_" in n else n


func _ready() -> void:
	if Engine.is_editor_hint():
		_lines = MeshInstance3D.new()
		_lines.mesh = ImmediateMesh.new()
		_lines.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.vertex_color_use_as_albedo = true
		m.no_depth_test = true
		_lines.material_override = m
		add_child(_lines, false, Node.INTERNAL_MODE_BACK)   # editor-only helper: internal, never saved
		_lines.top_level = true
		_redraw()


func _process(delta: float) -> void:
	if not Engine.is_editor_hint():
		set_process(false)
		return
	_redraw_t -= delta
	if _redraw_t <= 0.0:
		_redraw_t = 0.15
		_redraw()


func _color() -> Color:
	var n := String(name)
	if n.begins_with("DOOR_"): return Color(0.3, 1.0, 0.45)
	if n.begins_with("AMBUSH_"): return Color(1.0, 0.6, 0.15)
	if n.begins_with("AREA_"): return Color(0.3, 0.9, 1.0)
	if n.begins_with("GATE_") or n.begins_with("TRIGGER_"): return Color(1.0, 0.95, 0.3)
	if n.begins_with("HAZARD_") or n.begins_with("LEDGE_"): return Color(1.0, 0.25, 0.25)
	if n.begins_with("BOSS"): return Color(1.0, 0.3, 0.9)
	if n.begins_with("SPAWN"): return Color(1, 1, 1)
	return Color(0.8, 0.8, 0.8)


func _redraw() -> void:
	if _lines == null or not is_inside_tree():
		return
	var im := _lines.mesh as ImmediateMesh
	im.clear_surfaces()
	var c := _color()
	var pts := {}
	for ch in get_children():
		if ch is Marker3D and ch.get_script() != get_script():
			pts[String(ch.name)] = (ch as Node3D).global_position
	var p := global_position
	var seg := []
	if pts.has("lo") and pts.has("hi"):
		_box(seg, pts.lo, pts.hi)
	if pts.has("kill_lo") and pts.has("kill_hi"):
		_box(seg, pts.kill_lo, pts.kill_hi)
	for k in pts:
		if k in ["lo", "hi", "kill_lo", "kill_hi"]:
			continue
		var q: Vector3 = pts[k]
		seg.append_array([p, q])
		var d := q - p
		d.y = 0.0
		if d.length() > 0.2:                              # arrow head
			var b := Basis(Vector3.UP, atan2(d.x, d.z))
			seg.append_array([q, q + b * Vector3(0.25, 0, -0.35), q, q + b * Vector3(-0.25, 0, -0.35)])
	if seg.is_empty():
		return
	im.surface_begin(Mesh.PRIMITIVE_LINES)
	for v in seg:
		im.surface_set_color(c)
		im.surface_add_vertex(v)
	im.surface_end()


static func _box(seg: Array, a: Vector3, b: Vector3) -> void:
	var lo := a.min(b)
	var hi := a.max(b)
	var cs := []
	for i in 8:
		cs.append(Vector3(hi.x if i & 1 else lo.x, hi.y if i & 2 else lo.y, hi.z if i & 4 else lo.z))
	for e in [[0, 1], [2, 3], [4, 5], [6, 7], [0, 2], [1, 3], [4, 6], [5, 7], [0, 4], [1, 5], [2, 6], [3, 7]]:
		seg.append_array([cs[e[0]], cs[e[1]]])
