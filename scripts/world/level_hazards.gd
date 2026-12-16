extends Node3D
## The USA levels' set pieces (Dec 11), read from the layout JSON's markers and tagged scenes. NOT in the prototype:
## the design sheet (Dec 10) gives each level one signature hazard. LevelAlley adds this node and calls setup().
##   water   (L02) HAZARD_water + the usa_floor_water cells: a goon thrown off the pier edge is out ("OVERBOARD").
##   car     (L03) CAR_path_start: a sedan guns it down the alley every period_s while area B is live (headlights and
##                 horn warn_s before), brakes short of the next gate and reverses back. In its path: you take 30,
##                 goons die, a thrown goon is "ROADKILL".
##   blackout(L03) BREAKER + LIGHT_GROUP_shop: Sparks trips the breaker at the start of each mark: 8 s dark, his
##                 feints go up to curve.feints_blackout. Punch the breaker 3 times to bring the lights back.
##   train   (L05) TRAIN_C / TRAIN_D: every period_s the car crosses the court at speed_mps; bell_s before, the
##                 crossing arms come down and the lamps flash. Whatever is on the tracks is hit (you take 35).
##   fences  (L06) HAZARD_elec_fence_n + scenes tagged elec_fence_n / elec_box_n: live fences kill thrown goons and
##                 zap you (8) if you touch them; smash a box (3 punches) to kill its fence.
##   ledges  (L06) LEDGE_ markers: throw a goon at the parapet and he goes over ("OVER THE EDGE", a 12 m fall).
## Everything lethal is a Fight.hazards entry (kind, aabb, callout, vel); Enemy._hazard_kill_other plays the death.
## Moving set pieces carry meta nn_dynamic so LevelAlley leaves them out of the enemy wall boxes.
## Unity / Unreal: a level-specific manager MonoBehaviour / Level Blueprint, data-driven from the layout file.

const CAR_SPEED := 17.0              ## m/s down the alley
const CAR_BACK_SPEED := 6.0
const CAR_DMG := 30.0
const TRAIN_DMG := 35.0
const FENCE_DMG := 8.0
const BLACKOUT_S := 8.0
const BREAKER_HITS := 3

var level                            ## level_alley.gd
var L: Dictionary
var boss                             ## Enemy, once the court starts
var _trains: Array = []
var _car := {}
var _fences: Array = []
var _blackout := {}
var _boss_marks := -1
var _hurt_cd := 0.0                  ## real seconds until the level can hurt you again (no double hits)


func setup(lvl) -> void:
	level = lvl
	L = lvl.L
	_setup_fences()                  # before the ledges: a fence on the parapet line wins the hazard check
	_setup_ledges()
	_setup_water()
	_setup_trains()
	_setup_car()
	_setup_blackout()


## LevelAlley: the boss court started (generic bosses).
func boss_started(b) -> void:
	boss = b
	if not _blackout.is_empty() and is_instance_valid(b):
		_boss_marks = b.marks
		_trip.call_deferred()


func _process(delta: float) -> void:
	_hurt_cd = maxf(0.0, _hurt_cd - Fight.rdt)
	var dt := delta
	for trn in _trains:
		_update_train(trn, dt)
	if not _car.is_empty():
		_update_car(dt)
	if not _blackout.is_empty():
		_update_blackout(dt)
	for f in _fences:
		_update_fence(f, dt)


# ───────────── helpers ─────────────

static func _v(a) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


func _tagged(tag: String) -> Array:
	var out := []
	var props: Node = level.get_node_or_null("Scenes")
	if props == null:
		return out
	for n in props.get_children():
		if n.has_meta(&"layout") and String((n.get_meta(&"layout") as Dictionary).get("tag", "")) == tag:
			out.append(n)
	return out


## World AABB of a node's box colliders (falls back to its meshes).
static func _bounds(n: Node3D) -> AABB:
	var box := AABB()
	var first := true
	for cs in n.find_children("*", "CollisionShape3D", true, false):
		var c := cs as CollisionShape3D
		if not (c.shape is BoxShape3D):
			continue
		var he: Vector3 = (c.shape as BoxShape3D).size * 0.5
		for sx in [-1.0, 1.0]:
			for sy in [-1.0, 1.0]:
				for sz in [-1.0, 1.0]:
					var p: Vector3 = c.global_transform * Vector3(he.x * sx, he.y * sy, he.z * sz)
					if first:
						box = AABB(p, Vector3.ZERO)
						first = false
					else:
						box = box.expand(p)
	if first:
		for mi in ([n] if n is MeshInstance3D else []) + n.find_children("*", "MeshInstance3D", true, false):
			var m := mi as MeshInstance3D
			var b := m.global_transform * m.get_aabb()
			if first:
				box = b
				first = false
			else:
				box = box.merge(b)
	return box


func _set_dynamic(n: Node3D) -> void:
	n.set_meta(&"nn_dynamic", true)
	for cs in n.find_children("*", "CollisionShape3D", true, false):
		(cs as CollisionShape3D).disabled = true


## You, if you stand inside box (XZ, on its floor band): the push that gets you out along away.
func _player_in(box: AABB) -> bool:
	var p: Node3D = Fight.player
	if p == null:
		return false
	var pp := p.global_position + Vector3.UP * 0.9
	return box.grow(0.3).has_point(pp)


func _hurt_player(dmg: float, why: String, push: Vector3) -> void:
	if _hurt_cd > 0.0 or Fight.combat == null or not Fight.combat.has_method("take_env_hit"):
		return
	_hurt_cd = 1.0
	Fight.combat.take_env_hit(dmg, why, push)


## Kill an enemy that is standing in a moving set piece's path (not thrown: they don't dodge traffic).
func _run_over(box: AABB, vel: Vector3, callout: String) -> void:
	for e in Fight.enemies.duplicate():
		if not is_instance_valid(e) or e.state in ["dead", "cs"]:
			continue
		if not box.grow(0.2).has_point(e.global_position + Vector3.UP * 0.9):
			continue
		if e.is_boss:                                  # bosses get shoved clear, not killed
			e.kv += Vector3(vel.x, 0.0, vel.z).normalized() * 6.0 + Vector3(0, 0, signf(randf() - 0.5)) * 4.0
			e.add_posture(30.0)
			continue
		e._hazard_kill({ aabb = box, kind = "train", callout = callout, vel = vel }, e.global_position)


# ───────────── L02 water ─────────────

func _setup_water() -> void:
	if not L.markers.has("HAZARD_water"):
		return
	for c in L.cells:
		if String(c.item) != "usa_floor_water":
			continue
		var cell: Array = c.cell
		var x := float(cell[0]) * 2.0
		var y := float(cell[1]) * 3.0
		var z := float(cell[2]) * 2.0
		Fight.hazards.append({ aabb = AABB(Vector3(x, y - 1.0, z), Vector3(2.0, 3.0, 2.0)), kind = "water", callout = "OVERBOARD" })


# ───────────── L06 ledges ─────────────

func _setup_ledges() -> void:
	var sides := {}
	for k in L.markers:
		if not String(k).begins_with("LEDGE_"):
			continue
		var m: Dictionary = L.markers[k]
		var side := String(m.get("side", "west"))
		var p := _v(m.pos)
		if not sides.has(side):
			sides[side] = { x = p.x, y = p.y, z0 = p.z, z1 = p.z }
		sides[side].z0 = minf(sides[side].z0, p.z)
		sides[side].z1 = maxf(sides[side].z1, p.z)
	for side in sides:
		var s: Dictionary = sides[side]
		# the parapet line runs past the first / last marker: cover the whole roof edge between them, +-4 m
		var z0: float = s.z0 - 4.0
		var z1: float = s.z1 + 2.0
		var out := Vector3.LEFT if side == "west" else Vector3.RIGHT
		var x0: float = s.x - 0.1 if side == "west" else s.x - 0.8
		# live fences on the same line win: cut their stretch out of the ledge
		var cuts := []
		for f in _fences:
			var fb: AABB = f.hz.aabb
			if fb.position.x - 0.5 < x0 + 0.9 and fb.end.x + 0.5 > x0:
				cuts.append(Vector2(fb.position.z - 0.6, fb.end.z + 0.6))
		cuts.sort_custom(func(p, q): return p.x < q.x)
		var spans := []
		var zz := z0
		for ct in cuts:
			if ct.x > zz:
				spans.append(Vector2(zz, minf(ct.x, z1)))
			zz = maxf(zz, ct.y)
		if zz < z1:
			spans.append(Vector2(zz, z1))
		for sp in spans:
			Fight.hazards.append({ aabb = AABB(Vector3(x0, s.y, sp.x), Vector3(0.9, 1.6, sp.y - sp.x)), kind = "ledge_" + side,
					callout = "OVER THE EDGE", out = out })


# ───────────── L06 electric fences ─────────────

func _setup_fences() -> void:
	for k in L.markers:
		if not String(k).begins_with("HAZARD_elec_fence_"):
			continue
		var id := String(k).trim_prefix("HAZARD_elec_fence_")
		var nodes := _tagged("elec_fence_" + id)
		if nodes.is_empty():
			continue
		var box := _bounds(nodes[0])
		for n in nodes:
			box = box.merge(_bounds(n))
		var hz := { aabb = box.grow(0.15), kind = "elec", callout = "LIVE WIRE", off = false }
		Fight.hazards.append(hz)
		var f := { id = id, hz = hz, nodes = nodes, spark_t = randf_range(0.3, 1.2), light = null }
		var o := OmniLight3D.new()
		o.light_color = Color("#7fe8ff")
		o.light_energy = 0.0
		o.omni_range = 4.0
		add_child(o)
		o.global_position = box.get_center()
		f.light = o
		# the elec box: punch it apart to kill the fence (a Breakable without loot)
		for b in _tagged("elec_box_" + id):
			var lay: Dictionary = b.get_meta(&"layout")
			var br: Node3D = level._crate(String(lay.module), _v(lay.pos), float(lay.get("rot_deg", 0.0)), level.get_node("Scenes"), false, String(lay.get("kit", "")))
			b.queue_free()
			if br:
				br.hp = 25.0                              # 3 straights / 2 hooks
				br.radius = 0.6
				br.sound = "metal"
				br.smashed.connect(func(_b): _fence_dead(f))
		_fences.append(f)


func _update_fence(f: Dictionary, dt: float) -> void:
	if f.hz.off:
		return
	f.spark_t -= dt
	var o: OmniLight3D = f.light
	o.light_energy = Fight.damp(o.light_energy, 0.0, 12.0, dt)
	if f.spark_t <= 0.0:
		f.spark_t = randf_range(0.4, 1.6)
		var box: AABB = f.hz.aabb
		var at := box.position + Vector3(randf() * box.size.x, randf_range(0.4, 2.6), randf() * box.size.z)
		Fight.sparks(at, Color("#7fe8ff"), 6, 2.5)
		o.light_energy = 2.5
		if Fight.player and Fight.player.global_position.distance_to(at) < 9.0:
			Fight.play("zap", [])
	var box2: AABB = f.hz.aabb
	if _player_in(box2):
		var c := box2.get_center()
		var away: Vector3 = Fight.player.global_position - c
		away.y = 0.0
		var push := away.normalized() * 0.6 if away.length() > 0.01 else Vector3.ZERO
		Fight.sparks(Fight.player.global_position + Vector3.UP * 1.0, Color("#7fe8ff"), 16, 4.0)
		Fight.play("zap", [])
		_hurt_player(FENCE_DMG, "LIVE WIRE · stay off the fence", push)


func _fence_dead(f: Dictionary) -> void:
	f.hz.off = true
	(f.light as OmniLight3D).light_energy = 0.0
	Fight.sparks((f.hz.aabb as AABB).get_center(), Color("#7fe8ff"), 30, 5.0)
	Fight.play("zap", [])
	Fight.callout("FENCE DEAD", "parry")


# ───────────── L05 the El train ─────────────

func _setup_trains() -> void:
	for k in L.markers:
		if not String(k).begins_with("TRAIN_") or not L.markers[k].has("path_start"):
			continue
		var m: Dictionary = L.markers[k]
		var letter := String(k).trim_prefix("TRAIN_")
		var cars := _tagged("train_" + letter)
		var car: Node3D = cars[0] if not cars.is_empty() else level._place("usa_train_car", _v(m.path_start), 0.0, level.get_node("Scenes"))
		if car == null:
			continue
		_set_dynamic(car)
		car.visible = false
		var track_z: float = float(m.path_start[2])
		var arms := []
		for a in _tagged("train_arm"):
			if absf((a as Node3D).global_position.z - track_z) < 4.0:
				arms.append({ node = a, rest = (a as Node3D).transform })
		var lamps := []
		for b in _tagged("train"):
			if String((b.get_meta(&"layout") as Dictionary).module) == "usa_crossing_bell" and absf((b as Node3D).global_position.z - track_z) < 4.0:
				for i in 2:
					var o := OmniLight3D.new()
					o.light_color = Color(1.0, 0.15, 0.1)
					o.light_energy = 0.0
					o.omni_range = 5.0
					add_child(o)
					o.global_position = (b as Node3D).global_position + Vector3(0.0, 3.3, 0.0) + (b as Node3D).global_basis.x * (0.35 if i == 0 else -0.35)
					lamps.append(o)
		var head := SpotLight3D.new()
		head.light_color = Color(1.0, 0.95, 0.8)
		head.light_energy = 0.0
		head.spot_range = 26.0
		head.spot_angle = 22.0
		add_child(head)
		var period := float(m.get("period_s", 12.0))
		var trn := { name = String(k), car = car, a = _v(m.path_start), b = _v(m.path_end), period = period,
				bell = float(m.get("bell_s", 3.0)), speed = float(m.get("speed_mps", 28.0)), area = String(m.get("area", letter)),
				t = randf_range(0.0, period * 0.5), arms = arms, lamps = lamps, head = head, run = -1.0, hz = {}, rang = false }
		for a in arms:                                   # arms start up (no train)
			_arm_pose(a, 0.0)
		_trains.append(trn)


func _area_live(letter: String) -> bool:
	for ar in level._areas:
		if String(ar.name).right(1) == letter:
			return ar.started and not ar.cleared
	return false


func _area_reached(letter: String) -> bool:
	for ar in level._areas:
		if String(ar.name).right(1) == letter:
			return ar.started
	return false


func _arm_pose(a: Dictionary, down: float) -> void:
	var n: Node3D = a.node
	n.transform = (a.rest as Transform3D) * Transform3D(Basis(Vector3.BACK, deg_to_rad(82.0) * (1.0 - down)), Vector3.ZERO)


func _update_train(trn: Dictionary, dt: float) -> void:
	# the trains run once you reach their court (heard from the court before, seen from inside)
	if not _area_reached(trn.area):
		return
	trn.t += dt
	var to_run: float = trn.period - trn.t
	var running: bool = trn.run >= 0.0
	var down := 0.0
	if to_run <= trn.bell and not running:
		down = clampf((trn.bell - to_run) / 0.8, 0.0, 1.0)
		if not trn.rang:
			trn.rang = true
			Fight.play("bell", [])
			Fight.readout("TRAIN COMING · get off the tracks", "warn")
	if to_run <= 0.0 and not running:
		trn.run = 0.0
		trn.car.visible = true
		Fight.play("train", [])
	if trn.run >= 0.0:
		down = 1.0
		trn.run += dt
		var span: float = (trn.b - trn.a).length()
		var k: float = trn.run * trn.speed / span
		var dir: Vector3 = (trn.b - trn.a).normalized()
		var pos: Vector3 = trn.a.lerp(trn.b, clampf(k, 0.0, 1.0))
		trn.car.global_position = pos
		var hl: SpotLight3D = trn.head
		hl.light_energy = 6.0
		hl.look_at_from_position(pos + dir * 7.6 + Vector3.UP * 1.4, pos + dir * 20.0, Vector3.UP)
		var box := AABB(pos - Vector3(7.5, 0.0, 1.5), Vector3(15.0, 3.4, 3.0))
		var vel: Vector3 = dir * trn.speed
		if trn.hz.is_empty():
			trn.hz = { aabb = box, kind = "train", callout = "HIT BY THE EL", vel = vel }
			Fight.hazards.append(trn.hz)
		trn.hz.aabb = box
		_run_over(box, vel, "HIT BY THE EL")
		if _player_in(box):
			var side := Vector3(0, 0, 1) if Fight.player.global_position.z > pos.z else Vector3(0, 0, -1)
			var gap := (box.size.z * 0.5 + 0.6) - absf(Fight.player.global_position.z - pos.z)
			_hurt_player(TRAIN_DMG, "HIT BY THE TRAIN · the bell means move", side * maxf(gap, 0.0))
		Fight.shake(0.02)
		if k >= 1.0:
			trn.run = -1.0
			trn.t = 0.0
			trn.rang = false
			trn.car.visible = false
			hl.light_energy = 0.0
			Fight.hazards.erase(trn.hz)
			trn.hz = {}
	elif to_run > trn.bell:
		down = 0.0
	for a in trn.arms:
		_arm_pose(a, down)
	var flash := down > 0.0
	var ph := int(Fight.real_ms() / 450.0) % 2
	for i in trn.lamps.size():
		(trn.lamps[i] as OmniLight3D).light_energy = (2.2 if (i % 2) == ph else 0.0) if flash else 0.0


# ───────────── L03 the car through the alley ─────────────

func _setup_car() -> void:
	if not L.markers.has("CAR_path_start"):
		return
	var m: Dictionary = L.markers.CAR_path_start
	var a := _v(m.path_start if m.has("path_start") else m.pos)
	var b := _v(m.path_end)
	# stop short of the far gate (it stays shut until the area is clear): brake 2.4 m before the end
	var dir := (b - a).normalized()
	var stop := b - dir * 2.6
	var car: Node3D = level._place("usa_car", a, rad_to_deg(atan2(dir.x, dir.z)), level.get_node("Scenes"))
	if car == null:
		return
	car.name = "AlleyCar"
	_set_dynamic(car)
	car.visible = false
	var lights := []
	for sx in [-0.6, 0.6]:
		var sp := SpotLight3D.new()
		sp.light_color = Color(1.0, 0.93, 0.75)
		sp.light_energy = 0.0
		sp.spot_range = 18.0
		sp.spot_angle = 28.0
		car.add_child(sp)
		sp.position = Vector3(sx, 0.75, 2.35)                 # usa_car front = local +Z (Blender -Y)
		sp.look_at(car.global_position + car.global_basis.z * 12.0 + Vector3(sx, 0.2, 0.0), Vector3.UP)
		lights.append(sp)
	_car = { node = car, a = a, stop = stop, dir = dir, period = float(m.get("period_s", 10.0)), warn = float(m.get("warn_s", 1.5)),
			t = 0.0, phase = "park", lights = lights, hz = {}, honked = false }


func _update_car(dt: float) -> void:
	var c := _car
	var car: Node3D = c.node
	var gate_up: bool = level._gate_open.get("gate_1", false)
	if not gate_up:
		return
	car.visible = true
	var live := _area_live("B")
	if c.phase == "park":
		car.global_position = c.a
		if not live:
			_car_lights(0.0)
			return
		c.t += dt
		var to_go: float = c.period - c.t
		if to_go <= c.warn:
			_car_lights(5.0 if int(Fight.real_ms() / 140.0) % 2 == 0 else 1.0)
			if not c.honked:
				c.honked = true
				Fight.play("horn", [])
				Fight.readout("HEADLIGHTS · the car is coming", "warn")
		else:
			_car_lights(0.6)
		if to_go <= 0.0:
			c.phase = "run"
			c.honked = false
			Fight.play("engine", [])
	elif c.phase == "run":
		_car_lights(5.0)
		var pos: Vector3 = car.global_position + c.dir * CAR_SPEED * dt
		var vel: Vector3 = c.dir * CAR_SPEED
		var over: bool = (pos - c.a).length() >= (c.stop - c.a).length()
		if over:
			pos = c.stop
		car.global_position = pos
		var box := AABB(pos - Vector3(0.95, 0.0, 0.95) - c.dir.abs() * 1.4, Vector3(1.9, 1.5, 1.9) + c.dir.abs() * 2.8)
		if c.hz.is_empty():
			c.hz = { aabb = box, kind = "car", callout = "ROADKILL", vel = vel }
			Fight.hazards.append(c.hz)
		c.hz.aabb = box
		_run_over(box, vel, "ROADKILL")
		if _player_in(box):
			var side := Vector3(1, 0, 0) if Fight.player.global_position.x > pos.x else Vector3(-1, 0, 0)
			_hurt_player(CAR_DMG, "HIT BY THE CAR · slip to the side", side * 1.4 + c.dir * 0.5)
		if over:
			c.phase = "back"
			Fight.play("screech", [])
			Fight.hazards.erase(c.hz)
			c.hz = {}
	elif c.phase == "back":
		_car_lights(1.2)
		var pos2: Vector3 = car.global_position - c.dir * CAR_BACK_SPEED * dt
		if (pos2 - c.a).dot(c.dir) <= 0.0:
			pos2 = c.a
			c.phase = "park"
			c.t = 0.0
		car.global_position = pos2


func _car_lights(e: float) -> void:
	for sp in _car.lights:
		(sp as SpotLight3D).light_energy = e


# ───────────── L03 blackout (Sparks) ─────────────

func _setup_blackout() -> void:
	if not (L.markers.has("BREAKER") and L.markers.has("LIGHT_GROUP_shop")):
		return
	var names: Array = L.markers.LIGHT_GROUP_shop.get("lights", [])
	var lights := []
	for n in names:
		var l: Node = level.find_child(String(n), true, false)   # Dec 14: lights live under the level's Lights node
		if l is Light3D:
			lights.append({ node = l, base = (l as Light3D).light_energy })
	# the breaker panel: a punch target (not a Breakable: it doesn't fall apart, it just resets)
	var bp := _BreakerTarget.new()
	bp.name = "BreakerTarget"
	add_child(bp)
	bp.global_position = _v(L.markers.BREAKER.pos)
	bp.hit.connect(_breaker_hit)
	_blackout = { lights = lights, on = false, t = 0.0, target = bp, hits = 0, env = null }


func _trip() -> void:
	var b := _blackout
	if b.on:
		return
	b.on = true
	b.t = BLACKOUT_S
	b.hits = 0
	b.target.armed = true
	for l in b.lights:
		(l.node as Light3D).light_energy = 0.0
	for n in level.get_children():
		if n is WorldEnvironment:
			b.env = n
			(n as WorldEnvironment).environment.ambient_light_energy = 0.25
	Fight.play("breaker", [])
	Fight.callout("BLACKOUT", "big")
	Fight.readout("PUNCH THE BREAKER · 3 hits bring the lights back", "warn")
	if is_instance_valid(boss):
		var fb: float = float(boss.def.get("feint_blackout", boss.def.get("feint", 0.0)))
		boss.def["feint_base"] = boss.def.get("feint_base", boss.def.get("feint", 0.0))
		boss.def["feint"] = fb


func _restore(punched: bool) -> void:
	var b := _blackout
	if not b.on:
		return
	b.on = false
	b.target.armed = false
	for l in b.lights:
		(l.node as Light3D).light_energy = l.base
	if b.env:
		(b.env as WorldEnvironment).environment.ambient_light_energy = 1.0
	if is_instance_valid(boss) and boss.def.has("feint_base"):
		boss.def["feint"] = boss.def.feint_base
	Fight.play("breaker", [])
	if punched:
		Fight.callout("LIGHTS ON", "parry")


func _breaker_hit() -> void:
	var b := _blackout
	if not b.on:
		return
	b.hits += 1
	Fight.sparks(b.target.global_position, Color("#ffe08a"), 10, 3.0)
	Fight.play("metal")
	if b.hits >= BREAKER_HITS:
		_restore(true)
	else:
		Fight.readout("BREAKER %d / %d" % [b.hits, BREAKER_HITS], "warn")


func _update_blackout(dt: float) -> void:
	var b := _blackout
	if b.on:
		b.t -= dt
		var flick := sin(Fight.real_ms() * 0.05) > 0.97      # a stray flicker now and then
		for l in b.lights:
			(l.node as Light3D).light_energy = l.base * 0.4 if flick else 0.0
		if b.t <= 0.0:
			_restore(false)
	# Sparks trips it again at the start of each new mark
	if is_instance_valid(boss) and boss.state != "dead" and _boss_marks >= 0 and boss.marks < _boss_marks:
		_boss_marks = boss.marks
		_trip()


## The breaker panel as a punch target: PlayerCombat punches Fight.breakables (take_hit, broken, radius).
class _BreakerTarget extends Node3D:
	signal hit
	@warning_ignore("unused_signal")              # kept so it matches Breakable's interface; the breaker never emits it
	signal smashed(b)
	var broken := false
	var radius := 0.6
	var armed := false

	func _ready() -> void:
		Fight.breakables.append(self)

	func _exit_tree() -> void:
		Fight.breakables.erase(self)

	func take_hit(a: Dictionary, _data) -> void:
		Fight.play("hit", [a.get("kind", &"") == &"hook", Fight.pan_for(self)])
		Fight.hitstop(30.0)
		if armed:
			hit.emit()

	func smash(_dir: Vector3) -> void:
		pass
