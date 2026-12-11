@tool
class_name SparArena
extends Node3D
## The Spar level: the prototype's practice arena (game.js buildArena(PALETTES[0]) + startPractice()).
## 26 × 26 m yard, 4.2 m walls with a door gap and a short dead-end alley on three sides, six dumpsters, wall lamps,
## fog, the practice colour grade, and the sparring partner (no damage, practice stats on screen).
##
## Prep room (Dec 10, not in the prototype): the +Z door leads to a 10 × 10 m room where you start. Every weapon
## floats along the left wall and every stim along the right wall, each under its name. Walk into one to take it
## (hands full: F swaps); a new one appears when you step away, so you can try everything as often as you like.
## Walking through the door into the yard shows the "SPAR" pop-up and brings the partner in; going back to the room
## sends the partner away.
## Geometry is built in code like the prototype (boxes), so it previews in the editor too (@tool). Swap in modelled
## art later; keep the box list as the collision for enemies (Fight.boxes).
##
## No overlapping geometry: the prototype's boxes touch and stack (wall corners, alley walls, dumpster lids) and its
## outer ground sat 2 cm under the floor. With PS2 vertex snapping those coplanar / near-coplanar faces flicker
## (dark patches that move with the camera). Here every box face that touches another box is cut away, faces on the
## ground are dropped, the outer ground is a ring around the floor instead of a plane under it, and big surfaces are
## split into ~1 m cells so the vertex wobble stays local. tests/arena_check.tscn verifies it.
##
## Scene: Spar (this) → Player (instance of scenes/player/player.tscn, at (0, 0, 4) facing -Z)

const H := 13.0           ## arena half-size (m)
const WH := 4.2           ## wall height
const T := 1.0            ## wall thickness
const D := 1.8            ## half door width
const FLOOR := Color("#e4572e")
const LINE := Color("#ffd166")
const WALL := Color("#141016")
const FOG := Color("#1d0f16")
const PROP := Color("#2b6f5e")
## Practice colour grade (game.js startPractice: sh #08131a, hi #d6f6ff, amt 0.5).
const GRADE := [Color("#08131a"), Color("#d6f6ff"), 0.5]
const PROPS := [[-8.0, -8.0, 2.3, 1.3], [8.5, 5.5, 1.3, 2.3], [-7.5, 7.5, 2.3, 1.3], [7.0, -8.5, 1.4, 1.4],
		[-10.6, 0.8, 1.2, 1.2], [3.5, 10.6, 1.3, 1.3]]
const SURFACE := preload("res://shaders/ps2/ps2_surface.gdshader")
const ROOM_W := 5.0       ## prep room half width (m)
const ROOM_L := 10.0      ## prep room length (m), from the yard wall's outer face
const ROOM_Z0 := H + T    ## where the room starts (outer face of the yard wall)
const RACK_Y := 1.05      ## height the rack items float at
const RACK_WEAPONS := ["knife", "bat", "katana", "pistol", "shotgun"]
const RACK_STIMS := ["shot", "patch", "rush", "iron"]
const RACK_WEAPON_SCALE := 1.5
const RACK_STIM_SCALE := 1.6
const ROOM_WALL := Color("#3a3340")
const RACK_RESPAWN_M := 1.7   ## a taken item comes back once you are this far from its spot

## Spawn an opponent when the level starts (off = empty arena for walking around).
@export var spawn_partner := true
## Who you spar with. The goon types use the modelled goon kit (a new look every spawn; parry kills them).
## "Sparring partner": the prototype's Spar opponent (box body, boss rules: adaptive guard, combos, feints,
## posture break + finisher).
## "Level mix": a random goon from that level's waves, with the level's armor upgrades and build odds (Mix level).
@export_enum("Goon", "Blocker", "Gunner", "Shotgunner", "Bruiser", "Armored goon", "Riot goon", "Random goon", "Level mix", "Sparring partner")
var partner := "Goon"
## Body build for the goon types (lean = fragile and fast, heavy = soaks hits, slow, big hooks). "Any" = random from
## what the type's kit allows (bruisers are always heavy, blockers never lean, gunners never heavy).
@export_enum("Any", "Lean", "Standard", "Heavy") var build := "Any"
## Level used by "Level mix" (1-5).
@export_range(1, 7) var mix_level := 3
## What a parry does to an armored goon, for comparing in Spar (not saved). "Setting" = use the saved game setting.
@export_enum("Setting", "Height", "All", "Piece") var armor_parry := "Setting"

## Largest cell when surfaces are split (m). Smaller = less vertex wobble, more triangles.
const CELL := 1.0

var _built: Node3D
var _rects: Array[Rect2] = []
var _solids: Array = []       ## [AABB, Material] per box, before the faces are merged
var _body: StaticBody3D


func _ready() -> void:
	_build()
	if Engine.is_editor_hint():
		return
	Fight.boxes = _rects.duplicate()
	Fight.mode = "practice"
	Fight.max_guns = 1
	var gfx: Node = preload("res://scripts/world/gore_fx.gd").new()
	gfx.name = "GoreFX"
	add_child(gfx)
	add_child(preload("res://scripts/world/hit_fx.gd").new())   # impact / parry flashes (Dec 7)
	if armor_parry != "Setting":
		GameData.cfg["armor_parry"] = armor_parry.to_lower()   # this session only (not saved)
	Fight.new_stats()
	var v := get_tree().get_first_node_in_group(&"ps2_view")
	if v:
		v.set_grade(GRADE[0], GRADE[1], GRADE[2])
	var p := get_node_or_null("Player") as FPPlayer
	if p:
		p.free_look = false
		p.global_position = Vector3(0, 0, ROOM_Z0 + ROOM_L - 2.0)     # in the prep room, facing the door to the yard
		p.set_facing(0.0)
	_loot = Loot.new()
	_loot.name = "Loot"                              # PlayerCombat finds it by this name (F = swap)
	add_child(_loot)
	if Fight.enemy_killed.is_connected(_loot._on_enemy_killed):
		Fight.enemy_killed.disconnect(_loot._on_enemy_killed)      # sparring pays nothing: no cash or stim drops
	_stock_racks()
	Fight.banner("PREP ROOM", "WEAPONS LEFT · STIMS RIGHT · WALK INTO ONE TO TAKE IT · THE YARD IS AHEAD")


## Spar: when the partner is knocked out (parry kill), a fresh one walks in a few seconds later.
const RESPAWN_S := 3.0
var _down_since := -1.0


var _loot: Loot
var _racks: Array = []        ## { kind, id, pos }
var _in_yard := false


## Where the rack items float: weapons along the left wall (-X), stims along the right wall (+X).
static func rack_spots() -> Array:
	var out := []
	for i in RACK_WEAPONS.size():
		out.append({ kind = "weapon", id = RACK_WEAPONS[i], pos = Vector3(-ROOM_W + 1.1, RACK_Y, ROOM_Z0 + 1.4 + i * 1.75) })
	for i in RACK_STIMS.size():
		out.append({ kind = "stim", id = RACK_STIMS[i], pos = Vector3(ROOM_W - 1.1, RACK_Y, ROOM_Z0 + 1.8 + i * 2.1) })
	return out


static func rack_name(spot: Dictionary) -> String:
	return String(WeaponDefs.WEAPONS[spot.id].name) if spot.kind == "weapon" else String(PlayerCombat.STIMS[spot.id].name)


func _stock_racks() -> void:
	_racks = rack_spots()
	for i in _racks.size():
		_stock(i)


func _stock(i: int) -> void:
	var r: Dictionary = _racks[i]
	_loot.drop(r.kind, r.id, r.pos, -1 if r.kind == "weapon" else 0, true)
	var it: Dictionary = _loot.items[-1]
	it["hover"] = RACK_Y
	it["rack"] = i
	var vis := (it.node as Node3D).get_node_or_null("Vis") as Node3D
	if vis:
		vis.scale *= RACK_WEAPON_SCALE if r.kind == "weapon" else RACK_STIM_SCALE     # bigger than life: reads in the low-res view


## Taken rack items come back once the player has stepped away from the spot.
func _restock() -> void:
	var p := Fight.player as Node3D
	if p == null or _loot == null:
		return
	var have := {}
	for it in _loot.items:
		if it.has("rack"):
			have[it.rack] = true
	for i in _racks.size():
		if not have.has(i):
			var d: Vector3 = p.global_position - _racks[i].pos
			if Vector2(d.x, d.z).length() > RACK_RESPAWN_M:
				_stock(i)


## The door between the prep room and the yard: entering the yard = "SPAR" + the partner; back in the room = alone.
func _door_check() -> void:
	var p := Fight.player as Node3D
	if p == null or Fight.cinematic:
		return
	var z := p.global_position.z
	if not _in_yard and z < H - 0.4:
		_in_yard = true
		Fight.banner("SPAR", "NO DAMAGE · READ THE HEIGHT · GUARD ON IMPACT")
		if spawn_partner and get_node_or_null("SparPartner") == null:
			_spawn_partner(Vector3(0, 0, 1.6))
	elif _in_yard and z > ROOM_Z0 + 0.4:
		_in_yard = false
		_down_since = -1.0
		var e := get_node_or_null("SparPartner") as Enemy
		if e:
			Fight.pending.clear()
			e.name = "SparPartnerGone"
			e.queue_free()


func _process(_delta: float) -> void:
	if Engine.is_editor_hint():
		return
	_restock()
	_door_check()
	if not spawn_partner or Fight.cinematic or not _in_yard:
		return
	@warning_ignore("shadowed_variable")
	var partner := get_node_or_null("SparPartner") as Enemy
	if partner and partner.state == "dead":
		if _down_since < 0.0:
			_down_since = Fight.real_ms()
		elif Fight.real_ms() - _down_since > RESPAWN_S * 1000.0:
			_down_since = -1.0
			partner.name = "SparPartnerDown"
			partner.queue_free()
			_spawn_partner()
	elif partner == null:
		_spawn_partner()


func _spawn_partner(at := Vector3.INF) -> void:
	var e := Enemy.new()
	e.name = "SparPartner"
	if partner == "Sparring partner":
		e.setup(EnemyDefs.SPAR, true)
	else:
		var types := { "Goon": "goon", "Blocker": "blocker", "Gunner": "gunner", "Shotgunner": "shotgunner",
				"Bruiser": "bruiser", "Armored goon": "goon_armored", "Riot goon": "riot" }
		var t: String = types.get(partner, EnemyDefs.BY_TYPE.keys().pick_random())
		if partner == "Level mix":
			var r := EnemyDefs.level_roll(mix_level)
			t = r[0]
			e.build_override = r[1]
		elif build != "Any":
			e.build_override = build.to_lower()
		e.setup(EnemyDefs.BY_TYPE[t], false)
	add_child(e)
	if not e.is_boss:                            # say who walked in: build, type, health, armor
		var arm := []
		for p in e.armor:
			arm.append(Enemy._armor_name(p.id))
		Fight.readout("%s %s · %d HP%s" % [String(e.def.build).to_upper(), String(e.def.name).to_upper(), roundi(e.hp_max),
				(" · " + ", ".join(arm)) if arm.size() > 0 else ""], "warn")
	var pos := Vector3(0, 0, 1.6) if at == Vector3.INF else at
	var p := Fight.player as FPPlayer
	if p and at == Vector3.INF:
		pos = p.global_position + Basis(Vector3.UP, p.yaw) * Vector3(0, 0, -3.5)
		pos.x = clampf(pos.x, -H + 2.0, H - 2.0)
		pos.z = clampf(pos.z, -H + 2.0, H - 2.0)
	e.global_position = Vector3(pos.x, 0.0, pos.z)


func _exit_tree() -> void:
	if not Engine.is_editor_hint():
		Fight.boxes.clear()


func _mat(c: Color) -> ShaderMaterial:
	var m := ShaderMaterial.new()
	m.shader = SURFACE
	m.set_shader_parameter("albedo_color", c)
	return m


## Record a box (prototype addBox): merged into one mesh per material later, colliders added now.
func _box(x0: float, x1: float, z0: float, z1: float, h: float, m: Material, solid := true, y0 := 0.0) -> void:
	var bb := AABB(Vector3(x0, y0, z0), Vector3(x1 - x0, h, z1 - z0))
	_solids.append([bb, m])
	if solid:
		_rects.append(Rect2(x0, z0, x1 - x0, z1 - z0))
		var cs := CollisionShape3D.new()
		var sh := BoxShape3D.new()
		sh.size = bb.size
		cs.shape = sh
		cs.position = bb.get_center()
		_body.add_child(cs)


func _build() -> void:
	if _built:
		_built.queue_free()
	_rects.clear()
	_solids.clear()
	_built = Node3D.new()
	_built.name = "Built"
	add_child(_built, false, Node.INTERNAL_MODE_FRONT)   # built by code, never saved in the scene
	_body = StaticBody3D.new()
	_body.name = "Walls"
	_built.add_child(_body)
	# environment: fog, background, lights (prototype scene.fog / hemisphere + sun)
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = FOG
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("#b4a29c")
	env.ambient_light_energy = 1.0
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_light_color = FOG
	env.fog_density = 1.0
	env.fog_depth_begin = 9.0
	env.fog_depth_end = 34.0
	env.fog_depth_curve = 1.0
	var we := WorldEnvironment.new()
	we.environment = env
	_built.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.light_energy = 1.1
	_built.add_child(sun)
	sun.look_at_from_position(Vector3(6, 12, 4), Vector3.ZERO)
	# floor: the textured yard, split into 1 m cells
	var fl := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.0 * H, 2.0 * H)
	pm.subdivide_width = int(2.0 * H / CELL) - 1
	pm.subdivide_depth = int(2.0 * H / CELL) - 1
	fl.mesh = pm
	var fm := _mat(Color.WHITE)
	fm.set_shader_parameter("albedo_tex", _floor_texture())
	fl.material_override = fm
	fl.name = "Floor"
	_built.add_child(fl)
	# outer ground (under the alleys and beyond): a ring AROUND the yard, never under it (prototype: a 90 m plane
	# 2 cm below the floor, which z-fights once vertices snap)
	var om := _mat(FLOOR * Color(0.45, 0.45, 0.45))
	var R := 45.0
	for r in [Rect2(-R, -R, 2.0 * R, R - H), Rect2(-R, H, 2.0 * R, R - H), Rect2(-R, -H, R - H, 2.0 * H), Rect2(H, -H, R - H, 2.0 * H)]:
		var g := MeshInstance3D.new()
		var gp := PlaneMesh.new()
		gp.size = r.size
		gp.subdivide_width = int(r.size.x / (2.0 * CELL)) - 1
		gp.subdivide_depth = int(r.size.y / (2.0 * CELL)) - 1
		g.mesh = gp
		g.material_override = om
		g.position = Vector3(r.get_center().x, 0.0, r.get_center().y)
		g.name = "Ground"
		_built.add_child(g)
	var fcs := CollisionShape3D.new()
	var fbox := BoxShape3D.new()
	fbox.size = Vector3(90, 1, 90)
	fcs.shape = fbox
	fcs.position.y = -0.5
	_body.add_child(fcs)
	# walls: each side has a door gap leading into a short closed alley (prototype buildArena)
	var wm := _mat(WALL)
	for s: float in [-1.0, 1.0]:
		var z0 := -H - T if s < 0.0 else H
		var z1 := z0 + T
		_box(-H - T, -D, z0, z1, WH, wm)
		_box(D, H + T, z0, z1, WH, wm)
		var c0 := -H - T - 8.0 if s < 0.0 else H + T
		var c1 := c0 + 8.0
		if s < 0.0:
			_box(-D - T, -D, c0, c1, WH, wm)
			_box(D, D + T, c0, c1, WH, wm)
			_box(-D, D, c0 - T, c0, WH, wm)
		else:                                        # +Z: the prep room instead of an alley
			var r1 := ROOM_Z0 + ROOM_L
			var rm := _mat(ROOM_WALL)
			_box(-ROOM_W - T, -ROOM_W, ROOM_Z0, r1, WH, rm)
			_box(ROOM_W, ROOM_W + T, ROOM_Z0, r1, WH, rm)
			_box(-ROOM_W - T, ROOM_W + T, r1, r1 + T, WH, rm)
			var plinth_m := _mat(PROP * Color(0.75, 0.75, 0.75))
			for spot in rack_spots():                 # a plinth under every rack item
				_box(spot.pos.x - 0.22, spot.pos.x + 0.22, spot.pos.z - 0.22, spot.pos.z + 0.22, 0.62, plinth_m)
		var x0 := -H - T if s < 0.0 else H
		var x1 := x0 + T
		_box(x0, x1, -H, -D, WH, wm)
		_box(x0, x1, D, H, WH, wm)
		_box(c0, c1, -D - T, -D, WH, wm)
		_box(c0, c1, D, D + T, WH, wm)
		_box(c0 - T if s < 0.0 else c1, c0 if s < 0.0 else c1 + T, -D, D, WH, wm)
	# dumpsters with lids
	var prop_m := _mat(PROP)
	var lid_m := _mat(PROP * Color(0.6, 0.6, 0.6))
	for p in PROPS:
		var x: float = p[0]
		var z: float = p[1]
		var w: float = p[2]
		var d: float = p[3]
		_box(x - w / 2, x + w / 2, z - d / 2, z + d / 2, 1.25, prop_m)
		_box(x - w / 2 - 0.05, x + w / 2 + 0.05, z - d / 2 - 0.05, z + d / 2 + 0.05, 0.1, lid_m, false, 1.25)
	_merge_boxes()
	# street lamps: glowing strips on the wall tops
	var lamp_m := StandardMaterial3D.new()
	lamp_m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lamp_m.albedo_color = Color("#ffe9b0")
	for lp in [[-9.0, -H + 0.3, 0], [9.0, -H + 0.3, 0], [-9.0, H - 0.3, 0], [9.0, H - 0.3, 0], [H - 0.3, -9.0, 1], [-H + 0.3, 9.0, 1]]:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.25, 0.12, 0.8) if lp[2] == 1 else Vector3(0.8, 0.12, 0.25)
		mi.mesh = bm
		mi.material_override = lamp_m
		mi.position = Vector3(lp[0], 4.0, lp[1])
		_built.add_child(mi)
	_build_room_dressing(lamp_m)


## Prep room: lamps, a floor line to the door, a sign per wall and a name over every rack spot.
func _build_room_dressing(lamp_m: Material) -> void:
	for x: float in [-ROOM_W + 0.3, ROOM_W - 0.3]:
		for z: float in [ROOM_Z0 + 2.5, ROOM_Z0 + 7.5]:
			var mi := MeshInstance3D.new()
			var bm := BoxMesh.new()
			bm.size = Vector3(0.25, 0.12, 0.8)
			mi.mesh = bm
			mi.material_override = lamp_m
			mi.position = Vector3(x, 3.6, z)
			_built.add_child(mi)
	for z: float in [ROOM_Z0 + 2.6, ROOM_Z0 + 7.4]:      # the room is walled in: light it so the racks read
		var ol := OmniLight3D.new()
		ol.light_color = Color("#ffe9b0")
		ol.light_energy = 1.6
		ol.omni_range = 8.0
		ol.shadow_enabled = false
		ol.position = Vector3(0.0, 3.3, z)
		_built.add_child(ol)
	var sign_at := [[Vector3(-ROOM_W + 0.06, 2.75, ROOM_Z0 + ROOM_L * 0.5), PI * 0.5, "WEAPONS"],
			[Vector3(ROOM_W - 0.06, 2.75, ROOM_Z0 + ROOM_L * 0.5), -PI * 0.5, "CONSUMABLES"],
			[Vector3(0.0, 3.3, ROOM_Z0 + 0.06), 0.0, "SPAR"]]
	for sg in sign_at:
		var l := _label(sg[2], 0.55, LINE)
		l.billboard = BaseMaterial3D.BILLBOARD_DISABLED
		l.position = sg[0]
		l.rotation.y = sg[1]
		_built.add_child(l)
	for spot in rack_spots():
		var l := _label(rack_name(spot), 0.26, Color("#f2ead8") if spot.kind == "weapon" else PlayerCombat.STIMS[spot.id].color)
		l.position = spot.pos + Vector3(0.0, 0.85, 0.0)
		_built.add_child(l)


## World text sized in metres (cap height), hard pixels, readable in the low-res view.
func _label(text: String, height_m: float, col: Color) -> Label3D:
	var l := Label3D.new()
	l.text = text
	l.font_size = 64
	l.outline_size = 12
	l.pixel_size = height_m / 64.0
	l.modulate = col
	l.outline_modulate = Color(0.04, 0.03, 0.05)
	l.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	l.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	l.shaded = false
	l.double_sided = true
	l.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return l


## Turn the recorded boxes into one mesh per material with no hidden or doubled faces:
##  - faces lying on the ground (y = 0, facing down) are dropped;
##  - where two boxes touch, the touching parts of both faces are cut away (rect subtraction), so walls that meet at
##    corners, alley walls against the yard walls and lids on dumpsters share no surface;
##  - every remaining face is split into cells of at most CELL metres.
func _merge_boxes() -> void:
	var by_mat := {}
	for i in _solids.size():
		var bb: AABB = _solids[i][0]
		var m: Material = _solids[i][1]
		for axis in 3:
			for sgn: float in [-1.0, 1.0]:
				var plane := bb.position[axis] + (bb.size[axis] if sgn > 0.0 else 0.0)
				if axis == 1 and sgn < 0.0 and plane <= 0.001:
					continue                                   # bottom on the ground: never seen
				var pieces: Array[Rect2] = [_face_rect(bb, axis)]
				for j in _solids.size():
					if j == i:
						continue
					var ob: AABB = _solids[j][0]
					# the other box must sit on the far side of this face and touch it
					var other_near := ob.position[axis] if sgn > 0.0 else ob.position[axis] + ob.size[axis]
					if absf(other_near - plane) > 0.0005:
						continue
					var cut := _face_rect(ob, axis)
					var next: Array[Rect2] = []
					for pc in pieces:
						next.append_array(_subtract(pc, cut))
					pieces = next
				if not by_mat.has(m):
					var st := SurfaceTool.new()
					st.begin(Mesh.PRIMITIVE_TRIANGLES)
					by_mat[m] = st
				for pc in pieces:
					_emit_face(by_mat[m], axis, sgn, plane, pc)
	for m in by_mat:
		var st: SurfaceTool = by_mat[m]
		var mi := MeshInstance3D.new()
		mi.mesh = st.commit()
		mi.material_override = m
		mi.name = "Boxes"
		_built.add_child(mi)


## The face of a box on an axis as a 2D rect in the other two axes (u, v) = (x, z), (x, z)... see _uv_axes().
func _face_rect(bb: AABB, axis: int) -> Rect2:
	var ua := _uv_axes(axis)
	return Rect2(bb.position[ua[0]], bb.position[ua[1]], bb.size[ua[0]], bb.size[ua[1]])


static func _uv_axes(axis: int) -> Array:
	return [[1, 2], [0, 2], [0, 1]][axis]


## a minus b, as up to four rects.
static func _subtract(a: Rect2, b: Rect2) -> Array[Rect2]:
	var out: Array[Rect2] = []
	var i := a.intersection(b)
	if i.size.x <= 0.0005 or i.size.y <= 0.0005:
		out.append(a)
		return out
	if i.position.x - a.position.x > 0.0005:
		out.append(Rect2(a.position.x, a.position.y, i.position.x - a.position.x, a.size.y))
	if a.end.x - i.end.x > 0.0005:
		out.append(Rect2(i.end.x, a.position.y, a.end.x - i.end.x, a.size.y))
	if i.position.y - a.position.y > 0.0005:
		out.append(Rect2(i.position.x, a.position.y, i.size.x, i.position.y - a.position.y))
	if a.end.y - i.end.y > 0.0005:
		out.append(Rect2(i.position.x, i.end.y, i.size.x, a.end.y - i.end.y))
	return out


## One face piece, split into cells of at most CELL, clockwise seen from the front (Godot's front faces).
func _emit_face(st: SurfaceTool, axis: int, sgn: float, plane: float, r: Rect2) -> void:
	var ua := _uv_axes(axis)
	var n := Vector3.ZERO
	n[axis] = sgn
	var nu := maxi(1, ceili(r.size.x / CELL - 0.001))
	var nv := maxi(1, ceili(r.size.y / CELL - 0.001))
	for iu in nu:
		for iv in nv:
			var u0 := r.position.x + r.size.x * iu / nu
			var u1 := r.position.x + r.size.x * (iu + 1) / nu
			var v0 := r.position.y + r.size.y * iv / nv
			var v1 := r.position.y + r.size.y * (iv + 1) / nv
			var q: Array[Vector3] = []
			for uv: Vector2 in [Vector2(u0, v0), Vector2(u1, v0), Vector2(u1, v1), Vector2(u0, v1)]:
				var p := Vector3.ZERO
				p[axis] = plane
				p[ua[0]] = uv.x
				p[ua[1]] = uv.y
				q.append(p)
			if (q[1] - q[0]).cross(q[2] - q[0]).dot(n) > 0.0:
				q = [q[0], q[3], q[2], q[1]]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_normal(n)
				st.set_uv(Vector2(q[k][ua[0]], q[k][ua[1]]))
				st.add_vertex(q[k])


## Prototype floorTexture(): orange concrete, dark blotches, the yellow ring and dashed ring, cracks.
## Drawn small (256 px for 26 m) with nearest filtering, so it reads as PS2 texels.
func _floor_texture() -> ImageTexture:
	var n := 256
	var img := Image.create(n, n, false, Image.FORMAT_RGB8)
	img.fill(FLOOR)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in 80:
		var c := Vector2(rng.randf() * n, rng.randf() * n)
		var r := rng.randf_range(5.0, 32.0)
		var a := rng.randf_range(0.03, 0.08)
		for y in range(maxi(0, int(c.y - r)), mini(n, int(c.y + r) + 1)):
			for x in range(maxi(0, int(c.x - r)), mini(n, int(c.x + r) + 1)):
				if Vector2(x, y).distance_to(c) <= r:
					img.set_pixel(x, y, img.get_pixel(x, y).lerp(Color.BLACK, a))
	var ctr := Vector2(n, n) * 0.5
	for y in n:
		for x in n:
			var d := Vector2(x + 0.5, y + 0.5).distance_to(ctr)
			var ang := atan2(y - ctr.y, x - ctr.x)
			if absf(d - 62.5) < 2.0:
				img.set_pixel(x, y, img.get_pixel(x, y).lerp(LINE, 0.85))
			elif absf(d - 75.0) < 1.0 and fmod(ang * 75.0 + 1000.0, 21.0) < 12.5:
				img.set_pixel(x, y, img.get_pixel(x, y).lerp(LINE, 0.85))
	for i in 28:
		var p := Vector2(rng.randf() * n, rng.randf() * n)
		for j in 5:
			var q := p + Vector2(rng.randf_range(-10, 10), rng.randf_range(-10, 10))
			for k in 12:
				var s := p.lerp(q, k / 12.0)
				if s.x >= 0 and s.y >= 0 and s.x < n and s.y < n:
					img.set_pixelv(Vector2i(s), img.get_pixelv(Vector2i(s)).lerp(Color.BLACK, 0.2))
			p = q
	return ImageTexture.create_from_image(img)
