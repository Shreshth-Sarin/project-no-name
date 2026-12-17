extends Node3D
## Alley level PROTOTYPE, built at runtime from a level layout JSON (art/env/levels/<id>.json, written by
## BlenderFiles/tools/env_level_usa_L01.py) and the region's alley kit (art/env/kit/NN_env_kit_<region>.glb).
##   cells  -> kit modules on the 2 x 3 x 2 m grid (duplicated nodes; a MeshLibrary/GridMap comes later)
##   scenes -> props, gates, door leaves, fan blades at free positions
##   lights -> OmniLight3D (Blender watts / 40, like the import plugin)
##   markers-> player spawn, areas, spawn doors, gates, boss spot
## Flow: each area starts when you walk in, goons walk out of that area's doors, clearing the area raises the next
## chain-link gate; the last area is the boss court. Win / knock-out -> finished(result) -> app.gd returns to the map.
## Loot (Dec 5): enemies drop cash and stims (Loot), crates can be punched open (Breakable), the level's fixed stims
## (LOOT_ markers) are placed, and you start with the prototype's kit (1 shot, 1 patch).
## Lights (Dec 5): door lamps also throw a spot down onto the street, string lights hang across every area,
## streetlights stand in the alleys and some of them flicker.
## Dec 7: horde director (attack tokens, max_alive), weapons on the floor (layout LOOT_ markers), the hidden tape
## behind the breach boards, breakable boards / glass, the exhaust-fan kill volume (throw a goon into it), blood
## (GoreFX), armed goons (EnemyDefs.LEVELS armed), gunners (max_guns aiming at once), checkpoints, music.
## Still static: the crowd cards.
## Dec 11 (USA L02-L07): one script for every level. Both kit packs load (each cell / scene names its kit: "usa" or
## "usa2"), the level palette tints the floor / wall / accent materials, areas can sit on any storey (L06 roofs:
## enemies, loot and gore follow the floor under them through Fight.ground_at), AMBUSH_ markers drop goons from
## catwalks and fire escapes, and the level's set pieces (train, car run, blackout, electric fences, ledges, water)
## run in LevelHazards (scripts/world/level_hazards.gd). Bosses other than Ronnie wait in their court (no cutscene)
## and step in when you enter it.
## Scene: scenes/levels/usa_L0x.tscn = this script on a Node3D (+ exported settings).

signal finished(result: Dictionary)

## Dec 14: levels are pre-built scenes. The bake (tests/bake_levels.tscn) builds this layout JSON into the scene once:
## Geometry (kit pieces: instances of scenes/kit/<kit>/<piece>.tscn), Scenes (props, crates, gates, doors), Lights,
## Environment and Logic (LevelMarker nodes: spawn doors, ambush perches, areas, gates, boss spot, loot, hazards).
## From then on the scene is the source: edit it in Godot. A level with a Logic node reads everything from its nodes
## (_layout_from_scene); without one it still builds from this JSON at runtime (the old way).
@export var level_json := "res://art/env/levels/usa_L01.json"
## The layout JSON's other fields (palette, music, waves, boss, weather ...), stored by the bake.
@export var layout_info: Dictionary = {}
@export var country := "usa"
@export var level_number := 1
@export var title := "SKID ROW"
@export var subtitle := "LOS ANGELES · LEVEL 1"
## Waves per area, prototype format. Default: the prototype's level 1 waves; the boss court's wave is Lil' Ronnie's
## crew (the goons listening to his speech, see boss_intro).
## Empty = the level's waves from EnemyDefs.LEVELS (Dec 7).
@export var waves: Array[Dictionary] = []
## Boss intro (Dec 7): Ronnie on the car giving a speech to his crew; the cutscene plays when you walk into the court.
@export var boss_intro := true
## The prop the boss sits on (a module name in the layout's scenes). Only Ronnie's intro uses it; "" = no seat: the
## boss waits at BOSS_spot (generic, Dec 11).
@export var boss_seat_module := "usa_car"
## Tint the kit's floor / wall / accent materials with the level palette (layout JSON "palette", near-white).
@export var tint_kits := true
## The level's music (MusicTrack): intensity loops + the boss drop. Audio plays it; the fight drives the intensity.
@export_file("*.tres") var music_track := "res://data/audio/music/gully_rhodes.tres"
@export var boss_name := "LIL' RONNIE"
@export var boss_sub := "LOUD CORNER BOSS"
## Breakable crates added on top of the layout's own: (x, z, yaw degrees). Default = L01.
@export var crates: Array[Vector3] = [Vector3(0.7, -4.4, 8), Vector3(6.4, -15.4, -15), Vector3(9.3, -29.5, -8),
		Vector3(2.7, -29.7, 20), Vector3(9.3, -36.4, 5), Vector3(-1.3, -52.5, 15), Vector3(13.2, -45.9, -10),
		Vector3(4.6, -59.2, 30)]
## String lights across the alley: (centre x, z, span m). Default = L01 (on top of the layout's two).
@export var string_runs: Array[Vector3] = [Vector3(4, -11, 8), Vector3(6, -29, 8), Vector3(7, -38, 6),
		Vector3(6, -48.5, 16), Vector3(6, -56, 16)]
## Streetlights: (x, z, yaw degrees, flicker 0/1). Yaw 90 = on a west wall facing east, 270 = east wall facing west.
@export var poles: Array[Vector4] = [Vector4(7.6, -6.0, 270, 0), Vector4(2.4, -23.6, 90, 1), Vector4(9.6, -34.6, 270, 0)]
## Layout lights that flicker (names in the level JSON).
@export var flicker_lights: Array[String] = ["LIGHT_street_W"]
## Most goons on the street at once (prototype LEVELS maxAlive: L1 3 ... L5 5). The rest wait behind the doors.
@export var max_alive := -1               ## -1 = EnemyDefs.LEVELS[level].max_alive
## Most gunners aiming at you at once (prototype LEVELS maxGuns).
@export var max_guns := -1                ## -1 = EnemyDefs.LEVELS[level].max_guns
## Checkpoint (Dec 7): the area to start in (app.gd sets it on a retry). Earlier areas start cleared, their gates
## open. Starting in the boss court skips the boss intro (prototype: "back to the boss — no cutscene this time").
@export var start_area := 0
## Stims you start the level with (prototype startLevel: 1 shot, 1 patch).
@export var start_stims := { shot = 1, patch = 1, rush = 0, iron = 0 }

const PLAYER := "res://scenes/player/player.tscn"
const KIT_IDS := ["usa", "usa2"]           ## kit packs with module scenes in scenes/kit/<id>/
const LEVEL_MARKER := preload("res://scripts/world/level_marker.gd")
const LOOT := preload("res://scripts/world/loot.gd")
const BREAKABLE := preload("res://scripts/world/breakable.gd")
const W_PER_ENERGY := 40.0
const SPAWN_GAP_S := Vector2(0.5, 1.1)     ## prototype: next goon 500-1100 ms after the last one, if room
const DOOR_SPOT := { energy = 4.0, range = 9.0, angle = 55.0, down = 1.4, color = Color(1.0, 0.8, 0.55) }
const STRING_LIGHT := { energy = 1.3, range = 7.0, color = Color(1.0, 0.82, 0.55), y = 5.0 }
const POLE_LIGHT := { energy = 6.0, range = 11.0, angle = 62.0, color = Color(1.0, 0.62, 0.3), head = 1.1, y = 4.8 }

var L: Dictionary
var player                    # FPPlayer (untyped: the class_name may not be registered when run headless)
var _kits := {}               # kit id ("usa", "usa2") -> instanced kit .glb (freed after the build)
var _mods := {}
var _tinted := {}             # source material -> level-tinted copy
var _ray: PhysicsRayQueryParameters3D
var hazards                   # LevelHazards (scripts/world/level_hazards.gd)
var _boss_waiting := false    # generic boss court: the boss stands at BOSS_spot until you walk in
var _gates := {}              # "gate_1" -> [nodes]
var _gate_open := {}
var _doors: Array[Node3D] = []
var _blades: Array[Node3D] = []
var _areas: Array = []        # {name, rect, doors, wave, started, cleared, enemies, queue}
var _current := -1
var _boss: Node3D
var _over := false
var checkpoint_area := 0       ## the last area you reached: a retry starts here
var _intro                     ## boss_intro.gd (Ronnie's speech + cutscene), or null
var _crew: Array = []
var _spawn_t := 0.0
var _loot                     # Loot (scripts/world/loot.gd; preloaded so it works before the class cache updates)
var _flickers: Array = []     # { light, base, on, t, burst, bt, mesh, surf }
var _string_lights: Array = []
var _dark_mat: StandardMaterial3D
var _safe_pos := Vector3.INF   # last spot the player stood on the floor inside an area (fall-out-of-map rescue)
var _min_floor := 0.0
var bake_mode := false         ## set by the bake tool: _ready does nothing, the tool calls the build steps
var _templates: Array = []     ## module scene instances kept as templates for _module (freed on exit)


func _ready() -> void:
	if bake_mode:
		return
	var baked := has_node("Logic")
	L = _layout_from_scene() if baked else JSON.parse_string(FileAccess.get_file_as_string(level_json))
	if not baked:
		_load_kits()
	_loot = LOOT.new()
	_loot.name = "Loot"
	add_child(_loot)
	var hd: Node = preload("res://scripts/combat/horde_director.gd").new()
	hd.name = "HordeDirector"
	add_child(hd)
	var gfx: Node = preload("res://scripts/world/gore_fx.gd").new()
	gfx.name = "GoreFX"
	add_child(gfx)
	add_child(preload("res://scripts/world/hit_fx.gd").new())   # impact / parry flashes (Dec 7)
	KitBaker.clear_cache()                           # Dec 14: last level's goon atlases (one per look and damage state) add up
	var gsz: Array = GoonGen.manifest().atlas.size
	KitBaker.warm(GoonBody.LAYER_DIR, Vector2i(gsz[0], gsz[1]))   # Dec 14: every goon paint layer, once per session
	var lvdef := EnemyDefs.level(level_number)
	if waves.is_empty():
		for w in lvdef.waves:
			waves.append(w)
	if max_alive < 0:
		max_alive = int(lvdef.get("max_alive", 3))
	if max_guns < 0:
		max_guns = int(lvdef.get("max_guns", 1))
	Fight.max_guns = max_guns
	Fight.hazards.clear()
	if baked:
		_hook_baked()
	else:
		_build_env()
		_build_geometry()
		_build_lights()
		_build_extra_lights()
	_block_spawn_doors()                             # from the DOOR_ markers every time, so it follows marker edits
	_setup_areas()
	_min_floor = 0.0 if _areas.is_empty() else _areas.map(func(a): return float(a.floor)).min()
	_ray = PhysicsRayQueryParameters3D.new()
	_ray.collide_with_areas = false
	Fight.ground_fn = _ground_ray
	hazards = preload("res://scripts/world/level_hazards.gd").new()
	hazards.name = "LevelHazards"
	add_child(hazards)
	hazards.setup(self)
	player = (load(PLAYER) as PackedScene).instantiate()
	add_child(player)
	var sp: Dictionary = L.markers.SPAWN_player
	player.global_position = _v(sp.pos)
	player.free_look = false
	player.set_facing(deg_to_rad(float(sp.get("facing_deg", 0.0))))
	var pc = player.get_node_or_null("PlayerCombat")
	if pc:
		pc.stims = start_stims.duplicate()
	_ray.exclude = [player.get_rid()]
	_place_fixed_loot()
	Fight.mode = "story"
	Fight.new_stats()
	_apply_checkpoint()
	_setup_boss_scene()
	_update_boxes()
	if Fight.combat and Fight.combat.has_signal("died"):
		Fight.combat.died.connect(_on_player_died)
	var v := get_tree().get_first_node_in_group(&"ps2_view")
	var g: Dictionary = L.palette.grade
	if v:
		v.set_grade(Color(g.sh), Color(g.hi), float(g.amt))
	Fight.banner(title, subtitle)
	Audio.music_play(music_track, 1)
	Fight.enemy_killed.connect(_on_enemy_killed_closet)   # Dec 16: goons drop clothes for the closet
	for k in _kits.values():
		(k as Node).free()
	_kits.clear()


func _exit_tree() -> void:
	if Fight.enemy_killed.is_connected(_on_enemy_killed_closet):
		Fight.enemy_killed.disconnect(_on_enemy_killed_closet)
	for t in _templates:
		if is_instance_valid(t):
			(t as Node).free()
	_templates.clear()
	if bake_mode:
		return
	Fight.boxes.clear()
	Fight.box_y.clear()
	Fight.ground_fn = Callable()
	Fight.breakables.clear()
	Fight.hazards.clear()
	Fight.mode = "practice"


# ───────────── build ─────────────

## Every kit pack the layout uses (cells / scenes name theirs in "kit"; L01's layout has none = the region's kit).
func _load_kits() -> void:
	var ids := { String(L.region): true }
	for c in L.cells:
		ids[String(c.get("kit", L.region))] = true
	for sc in L.scenes:
		ids[String(sc.get("kit", L.region))] = true
	for id: String in ids:
		var path := "res://art/env/kit/NN_env_kit_%s.glb" % id
		if ResourceLoader.exists(path):
			_kits[id] = (load(path) as PackedScene).instantiate()
		else:
			push_warning("level: no kit '%s'" % path)


## The module scene of a kit piece (scenes/kit/<kit>/<name>.tscn, from tests/bake_kit_modules.tscn), or null.
@warning_ignore("shadowed_variable_base_class")
func _module_scene(name: String, kit := "") -> PackedScene:
	var ids: Array = ([kit] if kit != "" else []) + [String(L.get("region", "usa"))] + KIT_IDS
	for id in ids:
		var path := "res://scenes/kit/%s/%s.tscn" % [id, name]
		if ResourceLoader.exists(path):
			return load(path) as PackedScene
	return null


## A kit module by name. kit = the pack it should come from ("" = any pack that has it).
@warning_ignore("shadowed_variable_base_class")
func _module(name: String, kit := "") -> Node3D:
	if not _mods.has(name):
		var found: Node3D = null
		var ps := _module_scene(name, kit)
		if ps:
			found = ps.instantiate() as Node3D
			_templates.append(found)
			_mods[name] = found
			return found
		if _kits.is_empty():
			_load_kits()
		if _kits.has(kit):
			found = (_kits[kit] as Node).find_child("NN_env_kit_" + name, true, false)
		if found == null:
			for k in _kits.values():
				found = (k as Node).find_child("NN_env_kit_" + name, true, false)
				if found:
					break
		_mods[name] = found
		if found == null:
			push_warning("level: kit has no module '%s'" % name)
	return _mods[name]


@warning_ignore("shadowed_variable_base_class")
func _place(name: String, pos: Vector3, rot_deg: float, parent: Node3D, kit := "") -> Node3D:
	var n := _piece(name, kit)
	if n == null:
		return null
	n.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(rot_deg)), pos)
	parent.add_child(n, true)
	if tint_kits and not bake_mode:
		_tint(n)
	return n


## A new copy of a kit piece: an instance of its module scene (the bake saves these as instances), or a duplicate
## of the .glb node when the piece has no module scene yet.
@warning_ignore("shadowed_variable_base_class")
func _piece(name: String, kit := "") -> Node3D:
	var ps := _module_scene(name, kit)
	var n: Node3D = ps.instantiate() as Node3D if ps else null
	if n == null:
		var m := _module(name, kit)
		if m == null:
			return null
		n = m.duplicate() as Node3D
	n.name = name
	return n


## Level palette on the kit's tinted materials (floor, wall, accent: authored for a white tint, brief "Level palettes").
func _tint(n: Node) -> void:
	var pal: Dictionary = L.get("palette", {})
	if pal.is_empty():
		return
	for mi in ([n] if n is MeshInstance3D else []) + n.find_children("*", "MeshInstance3D", true, false):
		var m3 := mi as MeshInstance3D
		if m3.mesh == null:
			continue
		for i in m3.mesh.get_surface_count():
			var src := m3.mesh.surface_get_material(i)
			if src == null:
				continue
			if not _tinted.has(src):
				_tinted[src] = null
				var nm := src.resource_name.to_lower()
				for slot in ["floor", "wall", "accent"]:
					if nm.ends_with("_" + slot) and pal.has(slot):
						var t: Material = src.duplicate()
						if t is ShaderMaterial:
							t.set_shader_parameter("albedo_color", Color(pal[slot]))
						elif t is BaseMaterial3D:
							(t as BaseMaterial3D).albedo_color = Color(pal[slot])
						_tinted[src] = t
						break
			if _tinted[src] != null:
				m3.set_surface_override_material(i, _tinted[src])


## Floor height under (x, z) for a body at ref (Fight.ground_fn): a ray down through the level's colliders. Steps up
## to 0.6 m are taken (stairs, decks); higher is a wall (stay at ref); no floor at all = stay at ref.
func _ground_ray(x: float, z: float, ref: float) -> float:
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space == null:
		return ref
	_ray.from = Vector3(x, ref + 1.2, z)
	_ray.to = Vector3(x, ref - 40.0, z)
	var hit := space.intersect_ray(_ray)
	if hit.is_empty():
		return ref
	var gy: float = hit.position.y
	return ref if gy > ref + 0.6 else gy


func _build_geometry() -> void:
	var geo := Node3D.new()
	geo.name = "Geometry"
	add_child(geo)
	for c in L.cells:
		var cell: Array = c.cell
		var g := _place(c.item, Vector3(float(cell[0]) * 2.0 + 1.0, float(cell[1]) * 3.0, float(cell[2]) * 2.0 + 1.0), float(c.rot_deg), geo, String(c.get("kit", "")))
		if g:
			g.set_meta(&"layout", c)
	var props := Node3D.new()
	props.name = "Scenes"
	add_child(props)
	for s in L.scenes:
		var kit := String(s.get("kit", ""))
		var n := _place(s.module, _v(s.pos), float(s.get("rot_deg", 0.0)), props, kit)
		if n == null:
			continue
		n.set_meta(&"layout", s)
		if s.has("scale"):
			n.scale = Vector3.ONE * float(s.scale) if s.scale is float or s.scale is int else _v(s.scale)
		var tag: String = s.get("tag", "")
		if tag == "breakable":                       # crates, barrels: loot; boards over the breach, glass shopfronts: none
			n.free()
			var with_loot: bool = "crate" in String(s.module) or "barrel" in String(s.module)
			var b := _crate(s.module, _v(s.pos), float(s.get("rot_deg", 0.0)), props, with_loot, kit)
			if b:
				b.set_meta(&"layout", s)
			continue
		if tag.begins_with("gate_"):
			if not _gates.has(tag): _gates[tag] = []
			_gates[tag].append(n)
		if s.module == "door_leaf":
			_doors.append(n)
		if s.module == "usa_hazard_fan_blades":
			_blades.append(n)
	for c in crates:
		var b2 := _crate("usa_crate", Vector3(c.x, 0.0, c.y), c.z, props)
		if b2:
			b2.set_meta(&"layout", { module = "usa_crate", pos = [c.x, 0.0, c.y], rot_deg = c.z, tag = "breakable" })


## A kit prop you can punch apart (Breakable), dropping loot into _loot.
func _crate(module: String, pos: Vector3, rot_deg: float, parent: Node3D, loot := true, kit := "") -> Node3D:
	var vis := _piece(module, kit)
	if vis == null:
		return null
	var b: Node3D = BREAKABLE.new()
	b.name = "Crate" if loot else "Breakable_" + module
	b.position = pos
	b.rotation.y = deg_to_rad(rot_deg)
	b.loot = _loot if loot else null
	b.set_meta(&"loot", loot)
	if not loot:
		b.radius = 1.1                                # a whole wall cell: reach it from anywhere in front
		b.sound = "glass" if "glass" in module else "crash"
	vis.transform = Transform3D.IDENTITY
	b.add_child(vis)
	if tint_kits and not bake_mode:
		_tint(vis)
	parent.add_child(b, true)
	if not bake_mode:
		b.smashed.connect(func(_b): _update_boxes())
	return b


## The layout's fixed loot (LOOT_ markers: stims and weapons), the hidden tape and the hazards.
func _place_fixed_loot() -> void:
	for k in L.markers:
		var m: Dictionary = L.markers[k]
		if String(k).begins_with("LOOT_"):
			var item: String = String(m.get("item", "")).get_slice(" ", 0)
			if PlayerCombat.STIMS.has(item):
				_loot.drop("stim", item, _v(m.pos) + Vector3.UP * 0.2, 0, true)
			elif WeaponDefs.WEAPONS.has(item):
				_loot.drop("weapon", item, _v(m.pos) + Vector3.UP * 0.2, -1, true)
		elif k == "TAPE" and not GameData.save.get("tapes", {}).has(str(level_number)):
			_loot.drop("tape", "", _v(m.pos) + Vector3.UP * 0.1, level_number, true)
		elif String(k).begins_with("HAZARD_") and m.has("kill_lo"):
			var lo := _v(m.kill_lo)
			var hi := _v(m.kill_hi)
			var box := AABB(lo.min(hi), (hi - lo).abs())
			Fight.hazards.append({ aabb = box, kind = String(k).trim_prefix("HAZARD_").to_lower(), callout = "FAN'D" if "fan" in String(k) else "LIGHTS OUT" })


func _lights_node() -> Node3D:
	var n := get_node_or_null("Lights") as Node3D
	if n == null:
		n = Node3D.new()
		n.name = "Lights"
		add_child(n)
	return n


func _build_lights() -> void:
	for l in L.lights:
		var o := OmniLight3D.new()
		o.name = l.name
		o.position = _v(l.pos)
		o.light_color = Color(l.color[0], l.color[1], l.color[2])
		o.light_energy = float(l.get("watts_blender", 60)) / W_PER_ENERGY
		o.omni_range = float(l.get("range", 6))
		o.omni_attenuation = 1.2
		_lights_node().add_child(o)
		if String(l.name).begins_with("LIGHT_door"):
			_door_spot(o)
		if String(l.name) in flicker_lights and not bake_mode:
			_add_flicker(o, null)


## Door lamp: a spot under the lamp throws a pool of light out onto the street (the omni only lit the door).
func _door_spot(o: OmniLight3D) -> void:
	var out := Vector3.ZERO
	var best := 1e9
	for k in L.markers:
		if String(k).begins_with("DOOR_"):
			var d: Dictionary = L.markers[k]
			var dp := _v(d.pos)
			var dd := Vector2(dp.x - o.position.x, dp.z - o.position.z).length()
			if dd < best and d.has("entry"):
				best = dd
				out = (_v(d.entry) - dp).normalized()
	if out == Vector3.ZERO:
		return
	var sp := SpotLight3D.new()
	sp.name = String(o.name) + "_spot"
	sp.light_color = DOOR_SPOT.color
	sp.light_energy = DOOR_SPOT.energy
	sp.spot_range = DOOR_SPOT.range
	sp.spot_angle = DOOR_SPOT.angle
	sp.spot_attenuation = 1.0
	sp.spot_angle_attenuation = 1.4
	_lights_node().add_child(sp)
	sp.look_at_from_position(o.position + out * 0.15, o.position + out * 1.0 + Vector3.DOWN * DOOR_SPOT.down, Vector3.UP)


## String lights across each area and streetlights along the walls (exports above).
func _build_extra_lights() -> void:
	var props := get_node("Scenes") as Node3D
	for r in string_runs:
		var n := _place("usa_string_lights_8m", Vector3(r.x, 0.0, r.y), 0.0, props)
		if n:
			n.scale = Vector3(r.z / 8.0, 1.0, 1.0)
		var count := maxi(2, roundi(r.z / 5.0))
		for i in count:
			var o := OmniLight3D.new()
			o.name = "LIGHT_string_%d_%d" % [roundi(-r.y), i]
			o.light_color = STRING_LIGHT.color
			o.light_energy = STRING_LIGHT.energy
			o.omni_range = STRING_LIGHT.range
			o.omni_attenuation = 1.2
			o.position = Vector3(r.x - r.z * 0.5 + r.z * (i + 0.5) / count, STRING_LIGHT.y, r.y)
			o.set_meta(&"string_light", true)
			_lights_node().add_child(o)
			_string_lights.append(o)
	for p in poles:
		var yaw := deg_to_rad(p.z)
		var n := _place("usa_streetlight", Vector3(p.x, 0.0, p.y), p.z, props)
		if n:
			n.name = "streetlight_%d" % roundi(-p.y)
			n.set_meta(&"layout", { module = "usa_streetlight", pos = [p.x, 0.0, p.y], rot_deg = p.z })
		var arm := Basis(Vector3.UP, yaw) * Vector3.BACK         # the lamp arm points along the module's local +Z
		var sp := SpotLight3D.new()
		sp.name = "LIGHT_pole_%d" % roundi(-p.y)
		sp.light_color = POLE_LIGHT.color
		sp.light_energy = POLE_LIGHT.energy
		sp.spot_range = POLE_LIGHT.range
		sp.spot_angle = POLE_LIGHT.angle
		sp.spot_attenuation = 1.0
		sp.spot_angle_attenuation = 1.0
		_lights_node().add_child(sp)
		var head := Vector3(p.x, POLE_LIGHT.y, p.y) + arm * POLE_LIGHT.head
		sp.look_at_from_position(head, head + Vector3.DOWN + arm * 0.35, Vector3.FORWARD)
		if p.w > 0.5:
			sp.set_meta(&"flicker", true)
			sp.set_meta(&"pole", String(n.name) if n else "")
			if not bake_mode:
				_add_flicker(sp, n)


## Flickering light: mostly on with a faint buzz, now and then a burst of 3-8 quick cuts (sodium lamp on its way
## out). Its pole's glowing surfaces go dark with it.
func _add_flicker(light: Light3D, pole: Node3D) -> void:
	var f := { light = light, base = light.light_energy, on = true, t = randf_range(1.0, 4.0), burst = 0, bt = 0.0, mesh = null, surf = [] }
	if pole is MeshInstance3D:
		var mi := pole as MeshInstance3D
		for i in mi.mesh.get_surface_count():
			var mat := mi.get_active_material(i)
			var nm := (mat.resource_name if mat else "").to_lower()
			if "glow" in nm or "neon" in nm or "lamp" in nm or "emit" in nm:
				f.surf.append(i)
		f.mesh = mi
	if _dark_mat == null:
		_dark_mat = StandardMaterial3D.new()
		_dark_mat.albedo_color = Color(0.08, 0.07, 0.06)
	_flickers.append(f)


func _update_flicker(rdt: float) -> void:
	var tt := Fight.real_ms() * 0.001
	for f in _flickers:
		var was: bool = f.on
		if f.burst > 0:
			f.bt -= rdt
			if f.bt <= 0.0:
				f.on = not f.on
				f.burst -= 1
				f.bt = randf_range(0.03, 0.14)
		else:
			f.on = true
			f.t -= rdt
			if f.t <= 0.0:
				f.burst = randi_range(3, 8) * 2
				f.t = randf_range(2.5, 7.0)
		var buzz := 1.0 + sin(tt * 47.0) * 0.03 + sin(tt * 13.0) * 0.02
		(f.light as Light3D).light_energy = f.base * (buzz if f.on else 0.06)
		if was != f.on and f.mesh:
			for i in f.surf:
				(f.mesh as MeshInstance3D).set_surface_override_material(i, null if f.on else _dark_mat)
	var k := 1.0 + sin(tt * 1.7) * 0.04                     # string lights breathe a little
	for o in _string_lights:
		(o as OmniLight3D).light_energy = STRING_LIGHT.energy * k


func _build_env() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	var fog := Color(L.palette.get("fog", "#1d0f16"))
	e.background_color = fog
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.26, 0.2, 0.28)
	e.ambient_light_energy = 1.0
	e.fog_enabled = true
	e.fog_light_color = fog
	e.fog_density = 0.035
	env.environment = e
	env.name = "Environment"
	add_child(env)
	var moon := DirectionalLight3D.new()
	moon.name = "Moon"
	moon.light_color = Color(0.55, 0.62, 0.9)
	moon.light_energy = 0.25
	add_child(moon)
	moon.look_at_from_position(Vector3.ZERO, Vector3(0.3, -1.0, -0.4), Vector3.UP)


# ───────────── pre-built scene (Dec 14) ─────────────

## The layout table (the same shape as the JSON) read from the scene's own nodes, so edits made in the editor count:
## markers from Logic (LevelMarker), cells from Geometry, props from Scenes (positions from the nodes).
func _layout_from_scene() -> Dictionary:
	var d: Dictionary = layout_info.duplicate(true)
	var markers := {}
	for m in get_node("Logic").find_children("*", "Marker3D", true, false):
		if m.get_script() == LEVEL_MARKER:
			markers[String(m.name)] = m.to_dict()
	d["markers"] = markers
	var cells := []
	var geo := get_node_or_null("Geometry")
	if geo:
		for n in geo.get_children():
			if not (n is Node3D):
				continue
			var lay: Dictionary = (n.get_meta(&"layout", {}) as Dictionary).duplicate()
			var p: Vector3 = (n as Node3D).position
			lay["cell"] = [roundi((p.x - 1.0) / 2.0), roundi(p.y / 3.0), roundi((p.z - 1.0) / 2.0)]
			if not lay.has("item"):
				lay["item"] = _scene_module(n)          # a piece dragged in from scenes/kit/
			lay["rot_deg"] = rad_to_deg((n as Node3D).rotation.y)
			cells.append(lay)
	d["cells"] = cells
	var scenes := []
	var props := get_node_or_null("Scenes")
	if props:
		for n in props.get_children():
			if not (n is Node3D):
				continue
			var lay2: Dictionary = (n.get_meta(&"layout", {}) as Dictionary).duplicate()
			var mod := String(lay2.get("module", _scene_module(n)))
			if mod == "":
				continue
			var q: Vector3 = (n as Node3D).position
			lay2["module"] = mod
			lay2["pos"] = [q.x, q.y, q.z]
			lay2["rot_deg"] = rad_to_deg((n as Node3D).rotation.y)
			n.set_meta(&"layout", lay2)                   # LevelHazards reads the layout off the node
			scenes.append(lay2)
	d["scenes"] = scenes
	d["lights"] = []
	return d


## The kit piece a node is (its module scene's file name), for pieces that carry no layout.
func _scene_module(n: Node) -> String:
	if n.scene_file_path != "":
		return n.scene_file_path.get_file().get_basename()
	for c in n.get_children():                           # a Breakable: the piece is its child
		if c.scene_file_path != "":
			return c.scene_file_path.get_file().get_basename()
	return ""


## What the build used to set up as it went, for a pre-built scene: crate loot, gates, door leaves, fan blades,
## palette tint, flickering lamps and string lights.
func _hook_baked() -> void:
	var props := get_node_or_null("Scenes")
	if props:
		for n in props.get_children():
			var lay: Dictionary = n.get_meta(&"layout", {})
			var tag := String(lay.get("tag", ""))
			var mod := String(lay.get("module", ""))
			if n.get_script() == BREAKABLE:
				n.loot = _loot if n.get_meta(&"loot", false) else null
				n.smashed.connect(func(_b): _update_boxes())
			if tag.begins_with("gate_"):
				if not _gates.has(tag):
					_gates[tag] = []
				_gates[tag].append(n)
			if mod == "door_leaf":
				_doors.append(n)
			if mod == "usa_hazard_fan_blades":
				_blades.append(n)
	if tint_kits:
		for gname in ["Geometry", "Scenes"]:
			var gn := get_node_or_null(gname)
			if gn:
				for c in gn.get_children():
					_tint(c)
	for nm in flicker_lights:
		var fl := find_child(nm, true, false)
		if fl is Light3D:
			_add_flicker(fl, null)
	var lights := get_node_or_null("Lights")
	if lights:
		for l in lights.get_children():
			if l.has_meta(&"string_light"):
				_string_lights.append(l)
			if l.get_meta(&"flicker", false) and l is Light3D:
				_add_flicker(l, get_node_or_null("Scenes/" + String(l.get_meta(&"pole", ""))))


# ───────────── areas, waves, gates ─────────────

func _setup_areas() -> void:
	var names := ["AREA_A", "AREA_B", "AREA_C", "AREA_D"]
	for i in names.size():
		var m: Dictionary = L.markers.get(names[i], {})
		if m.is_empty():
			continue
		var lo := _v(m.lo)
		var hi := _v(m.hi)
		var rect := Rect2(Vector2(minf(lo.x, hi.x), minf(lo.z, hi.z)), Vector2(absf(hi.x - lo.x), absf(hi.z - lo.z)))
		var letter := String(names[i]).right(1)
		var doors := []
		for k in L.markers:
			var d: Dictionary = L.markers[k]
			if String(k).begins_with("DOOR_") or String(k).begins_with("AMBUSH_"):
				var p := _v(d.pos)
				# a door belongs to the area its "area" field names (L02+ layouts); L01's doors: the ones in the rect
				var mine: bool = String(d.area) == letter if d.has("area") else rect.grow(0.6).has_point(Vector2(p.x, p.z))
				if mine:
					if String(k).begins_with("AMBUSH_"):
						d = d.duplicate()
						d["ambush"] = true
					doors.append(d)
		_areas.append({ name = names[i], rect = rect, floor = minf(lo.y, hi.y), doors = doors, wave = waves[mini(i, waves.size() - 1)],
			started = false, cleared = false, enemies = [], queue = [], boss = i == names.size() - 1 })


func _process(delta: float) -> void:
	KitBaker.warm_poll()
	_update_flicker(Fight.rdt)
	for b in _blades:
		b.rotate_object_local(Vector3.FORWARD, delta * 9.0)
	if _over or player == null:
		return
	_rescue_player()
	var pp := Vector2(player.global_position.x, player.global_position.z)
	for i in _areas.size():
		var ar: Dictionary = _areas[i]
		if i == 0 and L.markers.has("TRIGGER_A") and pp.y > _v(L.markers.TRIGGER_A.pos).z:
			continue                                 # area A starts when you cross the trigger line
		if ar.boss and (_intro or _boss_waiting) and pp.y > ar.rect.end.y - 1.8:
			continue                                 # the court: one step past the gate, so it can shut behind you
		if absf(player.global_position.y - float(ar.floor)) > 2.5:
			continue                                 # same XZ, other storey (L06: the street under the roofs)
		if not ar.started and ar.rect.has_point(pp) and (i == 0 or _areas[i - 1].cleared):
			_start_area(i)
	if _current < 0:
		return
	var a: Dictionary = _areas[_current]
	_contain_enemies(a)
	if a.boss and not a.cleared and is_instance_valid(_boss) and _boss.state == "dead":
		_boss_down(a)
	Fight.spawns_left = a.queue.size()             # "last goon standing" check for the parry cutaway
	_spawn_t -= delta
	if not a.queue.is_empty() and _spawn_t <= 0.0 and (a.queue[0] == "BOSS" or _alive(a) < max_alive):
		_spawn_t = randf_range(SPAWN_GAP_S.x, SPAWN_GAP_S.y)
		_spawn(a, a.queue.pop_front())
	if a.queue.is_empty() and not a.cleared:
		var alive := 0
		for e in a.enemies:
			if is_instance_valid(e) and e.state != "dead":
				alive += 1
		if alive == 0:
			_clear_area(_current)


## Dec 14: the boss's last mark ends the level (prototype bossDefeated). Before, the court also needed every crew
## goon down, and a goon knocked out of reach (through a doorway, off a perch) left you in an empty court forever.
## Whoever of the crew is still up goes down with him; nobody else walks out.
func _boss_down(a: Dictionary) -> void:
	a.queue.clear()
	var any := false
	for e in a.enemies:
		if is_instance_valid(e) and e != _boss and e.state != "dead":
			var d: Vector3 = e.global_position - player.global_position
			d.y = 0.0
			e.kill(d.normalized() if d.length() > 0.01 else Vector3.FORWARD, 4.0)
			any = true
	if any:
		Fight.readout("THE CREW DROPS WITH HIM", "good")


## Dec 14: keep this area's goons where you can reach them. A knockback, a throw or a shove could carry a goon
## through a gap in the boxes (a spawn doorway) to a spot outside the level, where the ground ray finds nothing and
## he stood in the void, alive, so the area never cleared. Anyone more than 1 m outside the area is put back inside.
func _contain_enemies(a: Dictionary) -> void:
	var r: Rect2 = a.rect
	var outer := r.grow(1.0)
	var inner := r.grow(-0.5)
	for e in a.enemies:
		if not is_instance_valid(e) or e.state in ["dead", "cs", "thrown", "grabbed"]:
			continue
		var p: Vector3 = e.global_position
		var bad_y: bool = p.y < float(a.floor) - 2.0
		if outer.has_point(Vector2(p.x, p.z)) and not bad_y:
			continue
		p.x = clampf(p.x, inner.position.x, inner.end.x)
		p.z = clampf(p.z, inner.position.y, inner.end.y)
		p.y = float(a.floor) if bad_y else p.y
		e.ground = Fight.ground_at(p.x, p.z, float(a.floor))
		p.y = e.ground
		e.global_position = p
		e.kv = Vector3.ZERO


## Dec 14: if the player ever ends up below the level (a gap in the walls, a physics tunnel), put them back on the
## last floor spot they stood on inside an area.
func _rescue_player() -> void:
	var gp: Vector3 = player.global_position
	if player.is_on_floor() and gp.y > _min_floor - 0.5:
		for ar in _areas:
			if (ar.rect as Rect2).grow(-0.3).has_point(Vector2(gp.x, gp.z)) and absf(gp.y - float(ar.floor)) < 2.5:
				_safe_pos = gp
				break
	if gp.y < _min_floor - 4.0 and _safe_pos != Vector3.INF:
		player.global_position = _safe_pos + Vector3.UP * 0.1
		player.velocity = Vector3.ZERO


## Dec 14: spawn doorways are open holes in the wall modules (the door leaf is only a picture), so you could walk
## through one and fall out of the level, and a knocked-back goon could be carried out the same way. Each DOOR_
## marker gets a solid box behind its wall face: its front sits on the door line, so goons, who appear 0.55 m inside
## the doorway (_spawn), never touch it. It is a normal collider, so it blocks the player (physics) and the enemy
## boxes (_update_boxes) alike.
func _block_spawn_doors() -> void:
	var holder := Node3D.new()
	holder.name = "DoorBlockers"
	add_child(holder)
	for k in L.markers:
		if not String(k).begins_with("DOOR_"):
			continue
		var d: Dictionary = L.markers[k]
		var p := _v(d.pos)
		var en := _v(d.get("entry", d.pos))
		var n := en - p
		n.y = 0.0
		if n.length() < 0.01:
			var f := deg_to_rad(float(d.get("facing_deg", 0.0)))
			n = Vector3(sin(f), 0.0, -cos(f))
		n = n.normalized()
		var body := StaticBody3D.new()
		body.name = "block_" + String(k)
		var cs := CollisionShape3D.new()
		var bs := BoxShape3D.new()
		bs.size = Vector3(2.0, 3.0, 0.5)             # across the doorway, height, depth behind the wall face
		cs.shape = bs
		body.add_child(cs)
		holder.add_child(body)
		body.global_transform = Transform3D(Basis.looking_at(n, Vector3.UP), p - n * 0.25 + Vector3.UP * 1.5)


## Goons of this area still standing (the boss doesn't count toward max_alive).
func _alive(a: Dictionary) -> int:
	var n := 0
	for e in a.enemies:
		if is_instance_valid(e) and e.state != "dead" and not e.is_boss:
			n += 1
	return n


## Retry from an area: earlier areas count as cleared, their gates are already up, you stand at the area's gate.
func _apply_checkpoint() -> void:
	checkpoint_area = clampi(start_area, 0, _areas.size() - 1)
	if checkpoint_area == 0:
		return
	for i in checkpoint_area:
		_areas[i].started = true
		_areas[i].cleared = true
		_open_gate("gate_%d" % (i + 1), true)
	var g: Dictionary = L.markers.get("GATE_%d" % checkpoint_area, {})
	if not g.is_empty():
		var at := _v(g.pos) + Vector3(0.0, 0.0, -1.6)
		at.y = maxf(at.y, float(_areas[checkpoint_area].floor))
		player.global_position = at + Vector3.UP * 0.05
		player.set_facing(0.0)
	Fight.banner("AREA %d" % (checkpoint_area + 1) if checkpoint_area < _areas.size() - 1 else "ROUND TWO", "%s · %s" % [title, subtitle])


func checkpoint_label() -> String:
	return "the boss" if checkpoint_area >= _areas.size() - 1 else "area %d" % (checkpoint_area + 1)


func _start_area(i: int) -> void:
	var a: Dictionary = _areas[i]
	a.started = true
	_current = i
	checkpoint_area = maxi(checkpoint_area, i)
	_spawn_t = 0.4
	if a.boss and _intro:                            # Ronnie and his crew are already here: roll the intro
		a.enemies = [_boss] + _crew
		_close_gate("gate_%d" % i)
		if _intro._done:
			_intro.release()
			Audio.music_boss_drop()
		else:
			_intro.finished.connect(func(): Audio.music_boss_drop(), CONNECT_ONE_SHOT)
			_intro.play()
		return
	if a.boss and _boss_waiting:                     # generic court: the boss was waiting, his crew walks out
		_boss_waiting = false
		_close_gate("gate_%d" % i)
		a.enemies = [_boss]
		_release_boss()
		for t in a.wave:
			for n in int(a.wave[t]):
				a.queue.append(t)
		a.queue.shuffle()
		Fight.banner(boss_name, boss_sub)
		Audio.music_boss_drop()
		if hazards:
			hazards.boss_started(_boss)
		return
	for t in a.wave:
		for n in int(a.wave[t]):
			a.queue.append(t)
	a.queue.shuffle()
	if a.boss:
		a.queue.push_front("BOSS")
		Fight.banner(boss_name, boss_sub)


func _boss_def() -> Dictionary:
	var d: Dictionary = EnemyDefs.SPAR.duplicate(true)
	d.erase("practice")
	d.name = boss_name.capitalize()
	d.sub = boss_sub
	d.hp = 160.0
	d.dmg = 13.0
	d.marks = 3
	d.speed = 2.9
	d.body = "#e63946"
	d.acc = "#ffd166"
	d.merge(EnemyDefs.BOSSES.get("%s_L%02d" % [country, level_number], {}), true)   # own model + fly-off items, if built
	return d


## Ronnie on the car and his crew in front of him, in cutscene state, from the level's start (you can see them
## through the last gate). A retry from the boss checkpoint puts them straight into the fight.
func _setup_boss_scene() -> void:
	if _areas.is_empty():
		return
	if not boss_intro or boss_seat_module == "":
		_setup_boss_waiting()
		return
	var car := Transform3D()
	var found := false
	for sc in L.scenes:
		if sc.module == boss_seat_module:
			car = Transform3D(Basis(Vector3.UP, deg_to_rad(float(sc.get("rot_deg", 0.0)))), _v(sc.pos))
			found = true
			break
	if not found:
		return
	_boss = Enemy.new()
	_boss.setup(_boss_def(), true)
	add_child(_boss)
	_crew = []
	var crew_n := int(waves[mini(_areas.size() - 1, waves.size() - 1)].get("goon", 3))
	for i in crew_n:
		var g := Enemy.new()
		var t2 := EnemyDefs.level_type(level_number, "goon")
		g.build_override = EnemyDefs.level_build(level_number, t2)
		g.melee = EnemyDefs.level_melee(level_number, t2) if i == 1 else ""
		g.horde = true
		g.setup(EnemyDefs.BY_TYPE[t2], false)
		add_child(g)
		_crew.append(g)
	_intro = preload("res://scripts/world/boss_intro.gd").new()
	_intro.name = "BossIntro"
	add_child(_intro)
	_intro.setup(self, _boss, _crew, car)
	if checkpoint_area >= _areas.size() - 1:        # retry at the boss: no intro this time
		_intro.skip_to_fight()


## Bosses without a cutscene (L02-L07): he stands at BOSS_spot from the start, facing the court's gate, out of the
## fight (state "cs") until you walk in. A retry from the boss checkpoint lets him go at once.
func _setup_boss_waiting() -> void:
	if not L.markers.has("BOSS_spot"):
		return
	_boss = Enemy.new()
	_boss.setup(_boss_def(), true)
	_boss.level_id = "%s_L%02d" % [country, level_number]
	add_child(_boss)
	var at := _v(L.markers.BOSS_spot.pos)
	_boss.ground = at.y
	_boss.global_position = at
	var g: Dictionary = L.markers.get("GATE_%d" % (_areas.size() - 1), {})
	var look_to := _v(g.pos) if not g.is_empty() else at + Vector3.BACK
	_boss.yaw = atan2(look_to.x - at.x, look_to.z - at.z)
	_boss.set_state("cs")
	_boss.cs_pose = _wait_pose
	_boss.cs_t0 = Fight.now
	_boss_waiting = true
	if checkpoint_area >= _areas.size() - 1:
		pass                                             # _start_area lets him go when the court starts


func _crouch_pose(_e, _t: float) -> Dictionary:
	return { lean = 0.35, legs = -0.9, knees = 1.2, L = Vector3(0.2, 0.3, 0.3), R = Vector3(-0.2, 0.3, 0.3), ks = 10.0 }


func _wait_pose(_e, t: float) -> Dictionary:
	var b := sin(t * 1.6) * 0.03
	return { lean = -0.04 + b, L = Vector3(-0.12, 0.42, 0.2), R = Vector3(0.12, 0.44, 0.2), ks = 6.0 }


func _release_boss() -> void:
	if not is_instance_valid(_boss):
		return
	_boss.cs_pose = Callable()
	_boss.y = 0.0
	_boss.set_state("stalk")
	_boss.next_atk_t = Fight.now + 1200.0


func _spawn(a: Dictionary, t: String) -> void:
	var e := Enemy.new()
	var at := Vector3.ZERO
	if t == "BOSS":
		e.setup(_boss_def(), true)
		Audio.music_boss_drop()
		at = _v(L.markers.BOSS_spot.pos)
		_boss = e
	else:
		var t2 := EnemyDefs.level_type(level_number, t)
		e.build_override = EnemyDefs.level_build(level_number, t2)
		e.melee = EnemyDefs.level_melee(level_number, t2)
		e.level_id = "%s_L%02d" % [country, level_number]
		if a.boss and t2 == "riot" and level_number == 6:
			e.role = "bodyguards"                        # Vic's riot goons wear the suits (goon kit level_looks)
		e.setup(EnemyDefs.BY_TYPE[t2], false)
		e.horde = true
		var doors: Array = a.doors
		var d: Dictionary = {} if doors.is_empty() else _pick_door(doors)
		if d.is_empty():
			at = Vector3(a.rect.get_center().x, float(a.floor), a.rect.get_center().y)
		elif d.get("ambush", false):                     # perched on a catwalk / fire escape: drops in (_drop_in)
			at = _v(d.pos)
			d["open_t"] = Fight.now
		else:
			var dp := _v(d.pos)
			var en := _v(d.get("entry", d.pos))
			at = dp + (en - dp).normalized() * 0.55             # just inside the doorway, then walk out to the entry
			e.entry = en
			_swing_door(dp)
			d["open_t"] = Fight.now
		if d.get("ambush", false):
			add_child(e)
			e.ground = at.y
			e.global_position = at
			a.enemies.append(e)
			_drop_in(e, _v(d.land), float(d.get("tell_s", 0.6)))
			return
	add_child(e)
	e.ground = at.y
	e.global_position = at
	a.enemies.append(e)


## Ambush (AMBUSH_ markers, L02 catwalks / L06 fire escapes): the goon crouches on his perch, his shadow grows on
## the landing spot for tell_s, then he jumps down and joins the fight. Out of the fight (state "cs") until he lands.
func _drop_in(e: Enemy, land: Vector3, tell: float) -> void:
	e.set_state("cs")
	e.cs_t0 = Fight.now
	e.cs_pose = _crouch_pose
	var to: Vector3 = player.global_position - e.global_position
	e.yaw = atan2(to.x, to.z)
	var shadow := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.9, 0.9)
	shadow.mesh = q
	var sm := StandardMaterial3D.new()
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.albedo_color = Color(0, 0, 0, 0.65)
	sm.albedo_texture = _shadow_tex()
	shadow.material_override = sm
	shadow.rotation.x = -PI / 2.0
	add_child(shadow)
	shadow.global_position = land + Vector3.UP * 0.03
	shadow.scale = Vector3.ONE * 0.2
	Fight.play("tell", [1, Fight.pan_for(e)])
	var tw := create_tween()
	tw.tween_property(shadow, "scale", Vector3.ONE, maxf(0.1, tell))
	tw.tween_callback(_drop_jump.bind(e, land, shadow))


func _drop_jump(e: Enemy, land: Vector3, shadow: Node3D) -> void:
	if not is_instance_valid(e) or e.state == "dead":
		shadow.queue_free()
		return
	if e.state != "cs":                              # Dec 14: knocked out of his crouch on the perch: he still drops,
		e.set_state("cs")                            # or he was left up on the catwalk where you can't reach him
		e.cs_pose = _crouch_pose
	var jt := create_tween()
	jt.tween_method(_drop_hop.bind(e, e.global_position, land), 0.0, 1.0, 0.45)
	jt.tween_callback(_drop_land.bind(e, land, shadow))


func _drop_hop(k: float, e: Enemy, from: Vector3, land: Vector3) -> void:
	if is_instance_valid(e) and e.state == "cs":
		e.global_position = from.lerp(land, k) + Vector3.UP * sin(k * PI) * 0.6


func _drop_land(e: Enemy, land: Vector3, shadow: Node3D) -> void:
	shadow.queue_free()
	if not is_instance_valid(e) or e.state != "cs":
		return
	e.ground = land.y
	e.global_position = land
	e.cs_pose = Callable()
	e.set_state("stagger")
	e.stagger_dur = 220.0
	Fight.play("step")
	Fight.shake(0.15)


static var _shadow_img: ImageTexture
static func _shadow_tex() -> ImageTexture:
	if _shadow_img == null:
		var img := Image.create(32, 32, false, Image.FORMAT_RGBA8)
		for yy in 32:
			for xx in 32:
				var d := Vector2(xx - 15.5, yy - 15.5).length() / 15.5
				img.set_pixel(xx, yy, Color(1, 1, 1, clampf(1.0 - d, 0.0, 1.0)))
		_shadow_img = ImageTexture.create_from_image(img)
	return _shadow_img


## Prototype spawnFromDoor(): prefer doors ahead of you, 2.5-15 m away, not the one that just opened.
func _pick_door(doors: Array) -> Dictionary:
	var best: Dictionary = doors[0]
	var bs := -1e9
	var pp: Vector3 = player.global_position
	var fwd := Vector3(-sin(player.yaw), 0.0, -cos(player.yaw))
	for d: Dictionary in doors:
		var dp := _v(d.get("land", d.pos))
		var to := dp - pp
		to.y = 0.0
		var dist := to.length()
		var s := (2.0 if to.dot(fwd) > 0.0 else 0.0) + (2.0 if dist > 2.5 and dist < 15.0 else -3.0) \
				+ (-2.5 if Fight.now - float(d.get("open_t", -1e9)) < 1200.0 else 0.0) + randf() * 1.5
		if s > bs:
			bs = s
			best = d
	return best


func _clear_area(i: int) -> void:
	var a: Dictionary = _areas[i]
	a.cleared = true
	_current = -1
	if a.boss:
		_win()
		return
	Fight.callout("AREA CLEAR", "parry")
	_open_gate("gate_%d" % (i + 1))


func _open_gate(tag: String, instant := false) -> void:
	if _gate_open.get(tag, false):
		return
	_gate_open[tag] = true
	for n in _gates.get(tag, []):
		for cs in n.find_children("*", "CollisionShape3D", true, false):
			(cs as CollisionShape3D).disabled = true
		if instant:
			n.position.y += 3.3
		else:
			create_tween().tween_property(n, "position:y", n.position.y + 3.3, 0.9).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	if not instant:
		Fight.play("gate")
	_update_boxes()


func _close_gate(tag: String) -> void:
	if not _gate_open.get(tag, false):
		return
	_gate_open[tag] = false
	for n in _gates.get(tag, []):
		for cs in n.find_children("*", "CollisionShape3D", true, false):
			(cs as CollisionShape3D).disabled = false
		create_tween().tween_property(n, "position:y", n.position.y - 3.3, 0.5).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
	Fight.play("gate")
	_update_boxes()


func _swing_door(at: Vector3) -> void:
	var best: Node3D = null
	var bd := 2.2
	for d in _doors:
		var dd := d.global_position.distance_to(at)
		if dd < bd:
			bd = dd
			best = d
	if best == null:
		return
	var r0 := best.rotation.y
	var tw := create_tween()
	tw.tween_property(best, "rotation:y", r0 + 1.5 * _door_swing(best), 0.25)
	tw.tween_interval(1.0)
	tw.tween_property(best, "rotation:y", r0, 0.6)


## Dec 16: which way a spawn-door leaf opens (-1 = out onto the street, as before; +1 = in, into the dark doorway).
## Leaves always swung out, and L05's area-B leaf swung into the platform stairs beside its doorway. The open leaf is
## tested once against the level's colliders (cached in meta "swing"); if anything is in the way it opens inwards
## and the level gets a warning, so a layout edit that puts a prop in a door's arc shows up in the log.
func _door_swing(leaf: Node3D) -> float:
	if leaf.has_meta(&"swing"):
		return float(leaf.get_meta(&"swing"))
	var dir := -1.0
	var space := get_world_3d().direct_space_state if is_inside_tree() else null
	if space:
		var box := BoxShape3D.new()
		box.size = Vector3(0.95, 1.9, 0.12)                # the 1.2 x 2.28 leaf, less the hinge end and the floor gap
		var q := PhysicsShapeQueryParameters3D.new()
		q.shape = box
		q.collide_with_areas = false
		var ex: Array[RID] = []
		for b in leaf.find_children("*", "CollisionObject3D", true, false):
			ex.append((b as CollisionObject3D).get_rid())
		if player:
			ex.append(player.get_rid())
		q.exclude = ex
		var xf := leaf.global_transform
		xf.basis = xf.basis * Basis(Vector3.UP, -1.5)
		q.transform = xf * Transform3D(Basis(), Vector3(0.68, 1.25, 0.03))
		var hits := space.intersect_shape(q, 4)
		if not hits.is_empty():
			dir = 1.0
			var what: Node = hits[0].collider
			var who := String(what.get_parent().name) if what and what.get_parent() else "?"
			leaf.set_meta(&"swing_blocker", who)
			push_warning("%s: door leaf %s would open into %s; it opens inwards" % [name, leaf.name, who])
	leaf.set_meta(&"swing", dir)
	return dir


## Enemies slide along XZ boxes (Fight.collide), not physics: walls, props and closed gates. Each box keeps its height
## band (Fight.box_y) so a body only bumps into what stands on its own floor (L06 roofs, stairs). Tilted boxes are
## ramps (stairs, deck steps): walked up, not bumped into. Floor slabs and moving set pieces (meta nn_dynamic) skip.
func _update_boxes() -> void:
	var boxes: Array[Rect2] = []
	var bands := PackedVector2Array()
	for cs in find_children("*", "CollisionShape3D", true, false):
		var c := cs as CollisionShape3D
		if c.disabled or not (c.shape is BoxShape3D) or _dynamic(c):
			continue
		var he: Vector3 = (c.shape as BoxShape3D).size * 0.5
		var x := c.global_transform
		if absf(x.basis.y.normalized().dot(Vector3.UP)) < 0.995:
			continue
		var lo := Vector3.INF
		var hi := -Vector3.INF
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var p := x * Vector3(he.x * sx, he.y * sy, he.z * sz)
					lo = lo.min(p)
					hi = hi.max(p)
		if hi.y - lo.y < 0.3:                       # floor slabs, kerbs
			continue
		boxes.append(Rect2(lo.x, lo.z, hi.x - lo.x, hi.z - lo.z))
		bands.append(Vector2(lo.y, hi.y))
	Fight.boxes = boxes
	Fight.box_y = bands


func _dynamic(n: Node) -> bool:
	while n != null and n != self:
		if n.has_meta(&"nn_dynamic"):
			return true
		n = n.get_parent()
	return false


## Public: rebuild the enemy boxes (LevelHazards calls it when a fence goes dead or a set piece parks).
func update_boxes() -> void:
	_update_boxes()


# ───────────── end ─────────────

## Dec 16: a downed goon sometimes drops a piece of what he wears (Closet.goon_drop). The drops ride in Fight.stats so
## a checkpoint retry keeps them; they go into the closet when the level is won.
func _on_enemy_killed_closet(e, _dir: Vector3) -> void:
	if _over or e == null or not is_instance_valid(e) or e.is_boss:
		return
	var b = e.get("body")
	if b == null or not ("look" in b):
		return
	var drops: Array = Fight.stats.get("drops", [])
	var k := Closet.goon_drop(b.look, drops)
	if k == "":
		return
	drops.append(k)
	Fight.stats["drops"] = drops
	Fight.readout("DROPPED · %s" % String(Closet.item(k).name).to_upper(), "good")


func _win() -> void:
	_over = true
	var old := GameData.record_win(country, level_number)
	# Dec 16: the boss's outfit and the goons' drops turn up in the hideout closet (to buy there)
	var keys: Array = Closet.boss_keys("%s_L%02d" % [country, level_number])
	keys.append_array(Fight.stats.get("drops", []))
	var loot: Array = Closet.add_found(keys).map(func(it): return String(it.name))
	Fight.banner("%s CLEARED" % title, "THIS BLOCK IS YOURS")
	Audio.music_end_boss()
	await get_tree().create_timer(3.5, false, false, true).timeout
	finished.emit({ country = country, level = level_number, won = true, old = old, loot = loot,
			title = "%s CLEARED" % title, sub = "%s IS DOWN · THIS BLOCK IS YOURS" % boss_name })


func _on_player_died() -> void:
	if _over:
		return
	_over = true
	Fight.slowmo(0.2, 1100.0)
	Fight.play("die")
	Audio.music_lowpass(160.0, 0.4)
	await get_tree().create_timer(1.3, false, false, true).timeout
	finished.emit({ country = country, level = level_number, won = false,
			retry_label = "back to the boss — no intro this time" if checkpoint_area >= _areas.size() - 1 else "back to area %d" % (checkpoint_area + 1) })


static func _v(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
