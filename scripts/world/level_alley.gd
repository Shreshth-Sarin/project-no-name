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
## Scene: scenes/levels/usa_L01.tscn = this script on a Node3D (+ exported settings).

signal finished(result: Dictionary)

@export var level_json := "res://art/env/levels/usa_L01.json"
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
## The prop the boss sits on (a module name in the layout's scenes).
@export var boss_seat_module := "usa_car"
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
const LOOT := preload("res://scripts/world/loot.gd")
const BREAKABLE := preload("res://scripts/world/breakable.gd")
const W_PER_ENERGY := 40.0
const SPAWN_GAP_S := Vector2(0.5, 1.1)     ## prototype: next goon 500-1100 ms after the last one, if room
const DOOR_SPOT := { energy = 4.0, range = 9.0, angle = 55.0, down = 1.4, color = Color(1.0, 0.8, 0.55) }
const STRING_LIGHT := { energy = 1.3, range = 7.0, color = Color(1.0, 0.82, 0.55), y = 5.0 }
const POLE_LIGHT := { energy = 6.0, range = 11.0, angle = 62.0, color = Color(1.0, 0.62, 0.3), head = 1.1, y = 4.8 }

var L: Dictionary
var player                    # FPPlayer (untyped: the class_name may not be registered when run headless)
var _kit: Node
var _mods := {}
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


func _ready() -> void:
	L = JSON.parse_string(FileAccess.get_file_as_string(level_json))
	_kit = (load("res://art/env/kit/NN_env_kit_%s.glb" % L.region) as PackedScene).instantiate()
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
	_build_env()
	_build_geometry()
	_build_lights()
	_build_extra_lights()
	_setup_areas()
	player = (load(PLAYER) as PackedScene).instantiate()
	add_child(player)
	var sp: Dictionary = L.markers.SPAWN_player
	player.global_position = _v(sp.pos)
	player.free_look = false
	player.set_facing(deg_to_rad(float(sp.get("facing_deg", 0.0))))
	var pc = player.get_node_or_null("PlayerCombat")
	if pc:
		pc.stims = start_stims.duplicate()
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
	_kit.free()


func _exit_tree() -> void:
	Fight.boxes.clear()
	Fight.breakables.clear()
	Fight.hazards.clear()
	Fight.mode = "practice"


# ───────────── build ─────────────

@warning_ignore("shadowed_variable_base_class")
func _module(name: String) -> Node3D:
	if not _mods.has(name):
		_mods[name] = _kit.find_child("NN_env_kit_" + name, true, false)
		if _mods[name] == null:
			push_warning("level: kit has no module '%s'" % name)
	return _mods[name]


@warning_ignore("shadowed_variable_base_class")
func _place(name: String, pos: Vector3, rot_deg: float, parent: Node3D) -> Node3D:
	var m := _module(name)
	if m == null:
		return null
	var n := m.duplicate() as Node3D
	n.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(rot_deg)), pos)
	parent.add_child(n)
	return n


func _build_geometry() -> void:
	var geo := Node3D.new()
	geo.name = "Geometry"
	add_child(geo)
	for c in L.cells:
		var cell: Array = c.cell
		_place(c.item, Vector3(float(cell[0]) * 2.0 + 1.0, float(cell[1]) * 3.0, float(cell[2]) * 2.0 + 1.0), float(c.rot_deg), geo)
	var props := Node3D.new()
	props.name = "Scenes"
	add_child(props)
	for s in L.scenes:
		var n := _place(s.module, _v(s.pos), float(s.get("rot_deg", 0.0)), props)
		if n == null:
			continue
		if s.has("scale"):
			n.scale = Vector3.ONE * float(s.scale) if s.scale is float or s.scale is int else _v(s.scale)
		var tag: String = s.get("tag", "")
		if tag == "breakable" and ("crate" in String(s.module) or "barrel" in String(s.module)):
			n.queue_free()
			_crate(s.module, _v(s.pos), float(s.get("rot_deg", 0.0)), props)
			continue
		if tag == "breakable":                       # boards over the breach, glass shopfronts: break, no loot
			n.queue_free()
			_crate(s.module, _v(s.pos), float(s.get("rot_deg", 0.0)), props, false)
			continue
		if tag.begins_with("gate_"):
			if not _gates.has(tag): _gates[tag] = []
			_gates[tag].append(n)
		if s.module == "door_leaf":
			_doors.append(n)
		if s.module == "usa_hazard_fan_blades":
			_blades.append(n)
	for c in crates:
		_crate("usa_crate", Vector3(c.x, 0.0, c.y), c.z, props)


## A kit prop you can punch apart (Breakable), dropping loot into _loot.
func _crate(module: String, pos: Vector3, rot_deg: float, parent: Node3D, loot := true) -> void:
	var m := _module(module)
	if m == null:
		return
	var b: Node3D = BREAKABLE.new()
	b.name = "Crate" if loot else "Breakable_" + module
	b.position = pos
	b.rotation.y = deg_to_rad(rot_deg)
	b.loot = _loot if loot else null
	if not loot:
		b.radius = 1.1                                # a whole wall cell: reach it from anywhere in front
		b.sound = "glass" if "glass" in module else "crash"
	var vis := m.duplicate() as Node3D
	vis.transform = Transform3D.IDENTITY
	b.add_child(vis)
	parent.add_child(b)
	b.smashed.connect(func(_b): _update_boxes())


## The layout's fixed loot (LOOT_ markers: stims and weapons), the hidden tape and the hazards.
func _place_fixed_loot() -> void:
	for k in L.markers:
		var m: Dictionary = L.markers[k]
		if String(k).begins_with("LOOT_"):
			var item: String = m.get("item", "")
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
			Fight.hazards.append({ aabb = box, kind = String(k).trim_prefix("HAZARD_"), callout = "FAN'D" if "fan" in String(k) else "LIGHTS OUT" })


func _build_lights() -> void:
	for l in L.lights:
		var o := OmniLight3D.new()
		o.name = l.name
		o.position = _v(l.pos)
		o.light_color = Color(l.color[0], l.color[1], l.color[2])
		o.light_energy = float(l.get("watts_blender", 60)) / W_PER_ENERGY
		o.omni_range = float(l.get("range", 6))
		o.omni_attenuation = 1.2
		add_child(o)
		if String(l.name).begins_with("LIGHT_door"):
			_door_spot(o)
		if String(l.name) in flicker_lights:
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
	add_child(sp)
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
			add_child(o)
			_string_lights.append(o)
	for p in poles:
		var yaw := deg_to_rad(p.z)
		var n := _place("usa_streetlight", Vector3(p.x, 0.0, p.y), p.z, props)
		var arm := Basis(Vector3.UP, yaw) * Vector3.BACK         # the lamp arm points along the module's local +Z
		var sp := SpotLight3D.new()
		sp.name = "LIGHT_pole_%d" % roundi(-p.y)
		sp.light_color = POLE_LIGHT.color
		sp.light_energy = POLE_LIGHT.energy
		sp.spot_range = POLE_LIGHT.range
		sp.spot_angle = POLE_LIGHT.angle
		sp.spot_attenuation = 1.0
		sp.spot_angle_attenuation = 1.0
		add_child(sp)
		var head := Vector3(p.x, POLE_LIGHT.y, p.y) + arm * POLE_LIGHT.head
		sp.look_at_from_position(head, head + Vector3.DOWN + arm * 0.35, Vector3.FORWARD)
		if p.w > 0.5:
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
	add_child(env)
	var moon := DirectionalLight3D.new()
	moon.light_color = Color(0.55, 0.62, 0.9)
	moon.light_energy = 0.25
	add_child(moon)
	moon.look_at_from_position(Vector3.ZERO, Vector3(0.3, -1.0, -0.4), Vector3.UP)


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
		var doors := []
		for k in L.markers:
			if String(k).begins_with("DOOR_"):
				var d: Dictionary = L.markers[k]
				var p := _v(d.pos)
				if rect.grow(0.6).has_point(Vector2(p.x, p.z)):
					doors.append(d)
		_areas.append({ name = names[i], rect = rect, doors = doors, wave = waves[mini(i, waves.size() - 1)], started = false,
			cleared = false, enemies = [], queue = [], boss = i == names.size() - 1 })


func _process(delta: float) -> void:
	_update_flicker(Fight.rdt)
	for b in _blades:
		b.rotate_object_local(Vector3.FORWARD, delta * 9.0)
	if _over or player == null:
		return
	var pp := Vector2(player.global_position.x, player.global_position.z)
	for i in _areas.size():
		var ar: Dictionary = _areas[i]
		if i == 0 and L.markers.has("TRIGGER_A") and pp.y > _v(L.markers.TRIGGER_A.pos).z:
			continue                                 # area A starts when you cross the trigger line
		if ar.boss and _intro and pp.y > ar.rect.end.y - 1.8:
			continue                                 # the court: one step past the gate, so it can shut behind you
		if not ar.started and ar.rect.has_point(pp) and (i == 0 or _areas[i - 1].cleared):
			_start_area(i)
	if _current < 0:
		return
	var a: Dictionary = _areas[_current]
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
		player.global_position = _v(g.pos) + Vector3(0.0, 0.0, -1.6)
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
	if not boss_intro or _areas.is_empty():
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
		e.setup(EnemyDefs.BY_TYPE[t2], false)
		e.horde = true
		var doors: Array = a.doors
		if doors.is_empty():
			at = Vector3(a.rect.get_center().x, 0.0, a.rect.get_center().y)
		else:
			var d: Dictionary = _pick_door(doors)
			var dp := _v(d.pos)
			var en := _v(d.get("entry", d.pos))
			at = dp + (en - dp).normalized() * 0.55             # just inside the doorway, then walk out to the entry
			e.entry = en
			_swing_door(dp)
			d["open_t"] = Fight.now
	add_child(e)
	e.global_position = Vector3(at.x, 0.0, at.z)
	a.enemies.append(e)


## Prototype spawnFromDoor(): prefer doors ahead of you, 2.5-15 m away, not the one that just opened.
func _pick_door(doors: Array) -> Dictionary:
	var best: Dictionary = doors[0]
	var bs := -1e9
	var pp: Vector3 = player.global_position
	var fwd := Vector3(-sin(player.yaw), 0.0, -cos(player.yaw))
	for d: Dictionary in doors:
		var dp := _v(d.pos)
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
	tw.tween_property(best, "rotation:y", r0 - 1.5, 0.25)
	tw.tween_interval(1.0)
	tw.tween_property(best, "rotation:y", r0, 0.6)


## Enemies slide along XZ boxes (Fight.collide), not physics: walls, props and closed gates at ground level.
func _update_boxes() -> void:
	var boxes: Array[Rect2] = []
	for cs in find_children("*", "CollisionShape3D", true, false):
		var c := cs as CollisionShape3D
		if c.disabled or not (c.shape is BoxShape3D):
			continue
		var he: Vector3 = (c.shape as BoxShape3D).size * 0.5
		var x := c.global_transform
		var lo := Vector3.INF
		var hi := -Vector3.INF
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var p := x * Vector3(he.x * sx, he.y * sy, he.z * sz)
					lo = lo.min(p)
					hi = hi.max(p)
		if hi.y < 0.35 or lo.y > 1.8:               # floors, kerbs, upper storeys
			continue
		boxes.append(Rect2(lo.x, lo.z, hi.x - lo.x, hi.z - lo.z))
	Fight.boxes = boxes


# ───────────── end ─────────────

func _win() -> void:
	_over = true
	var old := GameData.record_win(country, level_number)
	Fight.banner("%s CLEARED" % title, "THIS BLOCK IS YOURS")
	Audio.music_end_boss()
	await get_tree().create_timer(3.5, false, false, true).timeout
	finished.emit({ country = country, level = level_number, won = true, old = old,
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
