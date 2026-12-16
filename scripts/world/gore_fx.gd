class_name GoreFX
extends Node3D
## Blood and sparks, ported from game.js: sparks(), bloodBurst() (cubes that fly, fall and leave small splats where
## they land), floorSplat(), wallSplat(), bloodPool() (grows under a body over 4 s). The level / gym adds one;
## Fight.gore points at it. Everything respects the "gore" setting (off: sparks only, no blood).
## Particles are one MultiMesh (a single draw call for up to MAX_PARTS cubes); splats are textured quads laid on the
## floor / wall (decals would not work on the web renderer), the oldest recycled past MAX_DECALS.
## Godot note: MultiMeshInstance3D = Unity's Graphics.DrawMeshInstanced / Unreal's instanced static mesh.

const MAX_PARTS := 320
const MAX_DECALS := 160
const BLOOD := [Color("#8a0b17"), Color("#b3121f"), Color("#5a0b14")]

var _mm: MultiMesh
var _parts: Array = []           ## { pos, vel, life, max, g, s, blood, landed, col }
var _decals: Array[MeshInstance3D] = []
var _grow: Array = []            ## { node, t0, to }
var _splat_mats: Array[StandardMaterial3D] = []
var _budget := 6


func _enter_tree() -> void:
	Fight.gore = self


func _exit_tree() -> void:
	if Fight.gore == self:
		Fight.gore = null


func _ready() -> void:
	var mmi := MultiMeshInstance3D.new()
	_mm = MultiMesh.new()
	_mm.transform_format = MultiMesh.TRANSFORM_3D
	_mm.use_colors = true
	var bm := BoxMesh.new()
	bm.size = Vector3.ONE * 0.045
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.vertex_color_use_as_albedo = true
	bm.material = m
	_mm.mesh = bm
	_mm.instance_count = MAX_PARTS
	_mm.visible_instance_count = 0
	mmi.multimesh = _mm
	mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mmi.custom_aabb = AABB(Vector3(-200, -10, -200), Vector3(400, 40, 400))
	add_child(mmi)
	for i in 4:
		var sm := StandardMaterial3D.new()
		sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		sm.albedo_texture = _splat_texture(i)
		sm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
		sm.cull_mode = BaseMaterial3D.CULL_DISABLED
		sm.render_priority = 1
		_splat_mats.append(sm)


## Prototype sparks(pos, color, n, spd, grav): hit / parry / block sparks.
func sparks(pos: Vector3, color: Color, n: int, spd := 3.0, grav := 9.0) -> void:
	var fy := Fight.ground_at(pos.x, pos.z, pos.y - 1.2) + 0.02
	for i in n:
		if _parts.size() >= MAX_PARTS:
			return
		var v := Vector3(randf_range(-1, 1), randf_range(-0.3, 1), randf_range(-1, 1)).normalized() * spd * randf_range(0.4, 1.2)
		var life := randf_range(0.25, 0.6)
		_parts.append({ pos = pos, vel = v, life = life, max = life, g = grav, s = randf_range(0.6, 1.6), blood = false, landed = false, col = color, fy = fy })


## Prototype bloodBurst(pos, dir, n, spd): blood that flies out along dir, falls and splats.
func burst(pos: Vector3, dir: Vector3, n: int, spd: float) -> void:
	if not GameData.cfg_get("gore"):
		@warning_ignore("integer_division")
		sparks(pos, Color("#f2ead8"), maxi(2, n / 3), spd)
		return
	var fy := Fight.ground_at(pos.x, pos.z, pos.y - 1.2) + 0.02
	for i in n:
		if _parts.size() >= MAX_PARTS:
			return
		var v := Vector3(dir.x * spd * randf_range(0.3, 1.2) + randf_range(-1.2, 1.2), randf_range(0.5, 3.5), dir.z * spd * randf_range(0.3, 1.2) + randf_range(-1.2, 1.2))
		var life := randf_range(0.6, 1.2)
		_parts.append({ pos = pos, vel = v, life = life, max = life, g = 14.0, s = randf_range(0.8, 1.8), blood = true, landed = false, col = BLOOD.pick_random(), fy = fy })


func floor_splat(x: float, z: float, size := 0.8) -> void:
	if not GameData.cfg_get("gore"):
		return
	var q := _quad(size * randf_range(1.0, 1.6), randi() % 3)
	q.rotation = Vector3(-PI / 2.0, 0.0, randf() * TAU)
	q.global_position = Vector3(x, _floor(x, z) + 0.017 + randf() * 0.004, z)


## Floor height for a decal at (x, z): the floor the fight is on (multi-storey levels, Dec 11). 0 on flat levels.
func _floor(x: float, z: float) -> float:
	var ref: float = Fight.player.global_position.y if Fight.player else 0.0
	return Fight.ground_at(x, z, ref)


## Prototype wallSplat(pos, n, size): n = the wall's outward normal.
func wall_splat(pos: Vector3, n: Vector3, size := 0.9) -> void:
	if not GameData.cfg_get("gore"):
		return
	var q := _quad(size * randf_range(1.0, 1.5), randi() % 3)
	n = n.normalized()
	q.global_position = pos + n * 0.03
	var up := Vector3.UP if absf(n.dot(Vector3.UP)) < 0.9 else Vector3.FORWARD
	q.global_basis = Basis.looking_at(-n, up) * Basis(Vector3.BACK, randf() * TAU)


## A pool that grows under a body over 4 s (prototype bloodPool).
func pool(x: float, z: float, size := 1.1) -> void:
	if not GameData.cfg_get("gore"):
		return
	var q := _quad(1.0, 3)
	q.rotation = Vector3(-PI / 2.0, 0.0, randf() * TAU)
	q.global_position = Vector3(x, _floor(x, z) + 0.014, z)
	q.scale = Vector3.ONE * 0.05
	_grow.append({ node = q, t0 = Fight.now, to = size })


func _quad(size: float, kind: int) -> MeshInstance3D:
	var mi: MeshInstance3D
	if _decals.size() >= MAX_DECALS:
		mi = _decals.pop_front()
		mi.scale = Vector3.ONE
	else:
		mi = MeshInstance3D.new()
		var qm := QuadMesh.new()
		mi.mesh = qm
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
	(mi.mesh as QuadMesh).size = Vector2.ONE * size
	mi.material_override = _splat_mats[kind]
	_decals.append(mi)
	return mi


func _process(delta: float) -> void:
	_budget = 6
	var dt := delta
	var n := 0
	var keep: Array = []
	for p in _parts:
		p.life -= dt
		if p.life <= 0.0:
			continue
		p.vel.y -= p.g * dt
		p.pos += p.vel * dt
		if p.pos.y < p.fy:
			p.pos.y = p.fy
			p.vel *= 0.4
			if p.blood and not p.landed:
				p.landed = true
				_landed(p.pos)
		keep.append(p)
		var s: float = p.s * (p.life / p.max)
		_mm.set_instance_transform(n, Transform3D(Basis.from_scale(Vector3.ONE * s), p.pos))
		_mm.set_instance_color(n, p.col)
		n += 1
	_parts = keep
	_mm.visible_instance_count = n
	for g in _grow.duplicate():
		if not is_instance_valid(g.node):
			_grow.erase(g)
			continue
		var k := clampf((Fight.now - g.t0) / 4000.0, 0.0, 1.0)
		var e := 1.0 - pow(1.0 - k, 3.0)
		g.node.scale = Vector3.ONE * lerpf(0.05, g.to, e)
		if k >= 1.0:
			_grow.erase(g)


func _landed(pos: Vector3) -> void:
	if _budget <= 0:
		return
	_budget -= 1
	var q := _quad(randf_range(0.08, 0.24), randi() % 3)
	q.rotation = Vector3(-PI / 2.0, 0.0, randf() * TAU)
	q.global_position = Vector3(pos.x, pos.y - 0.02 + 0.016 + randf() * 0.002, pos.z)


## Splat textures: clusters of droplets (32 px, PS2 sized), the last one a round pool.
static func _splat_texture(kind: int) -> ImageTexture:
	var sz := 32
	var img := Image.create(sz, sz, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var r := RandomNumberGenerator.new()
	r.seed = 1000 + kind
	var col: Color = BLOOD[kind % 3]
	if kind == 3:
		for y in sz:
			for x in sz:
				var d := Vector2(x - 15.5, y - 15.5).length() / 15.5 + r.randf() * 0.08
				if d < 0.95:
					img.set_pixel(x, y, Color(BLOOD[2], 0.9))
		return ImageTexture.create_from_image(img)
	for i in 9:
		var c := Vector2(r.randf_range(8, 24), r.randf_range(8, 24))
		var rad := r.randf_range(2.0, 6.5) * (1.4 if i == 0 else 1.0)
		for y in sz:
			for x in sz:
				if Vector2(x, y).distance_to(c) < rad:
					img.set_pixel(x, y, Color(col, 0.92))
	for i in 10:
		var p := Vector2i(r.randi_range(1, sz - 2), r.randi_range(1, sz - 2))
		img.set_pixel(p.x, p.y, Color(col, 0.92))
	return ImageTexture.create_from_image(img)
