class_name Loot
extends Node3D
## World pickups: cash and stims. Port of game.js dropItem / updateItems / onEnemyKilled (cash, stims; guns and
## tapes come with their own systems). The level adds one of these; it listens to Fight.enemy_killed and drops loot,
## Breakable crates call drop() too.
##   Enemy drops (prototype onEnemyKilled): cash from the type's def.cash range, split into 1-3 stacks;
##   22 % chance of a stim (shot, patch, patch, rush, iron); a boss drops 2 random stims.
##   Pickups (prototype updateItems): 350 ms before anything can be picked up; cash is pulled in from 2.4 m at 7 m/s
##   and collected at 0.55 m; stims are collected at 0.95 m.
## Items pop up and bounce on game time (they freeze in hitstop), then hover with a light beam so they read in the
## low-res image.

const PICK_DELAY_MS := 350.0
const CASH_MAGNET := 2.4
const CASH_PULL := 7.0
const CASH_PICK := 0.55
const ITEM_PICK := 0.95
const GRAVITY := 16.0
const STIM_CHANCE := 0.22
const STIM_POOL := ["shot", "patch", "patch", "rush", "iron"]
const CASH_COLOR := Color("#7bd389")
const WEAPON_SCALE := 1.0        ## weapons are modelled at real size
const MESH := {
	tape = "res://art/itm/NN_itm_tape.glb",
	cash = "res://art/itm/NN_itm_cash.glb",
	shot = "res://art/itm/NN_itm_stim_shot.glb",
	patch = "res://art/itm/NN_itm_patch.glb",
	rush = "res://art/itm/NN_itm_stim_rush.glb",
	iron = "res://art/itm/NN_itm_stim_iron.glb",
}
## Items are small; scaled up so they read at 270 px.
const ITEM_SCALE := 1.7

var items: Array = []          ## { node, kind, id, vel, t0, amount, still, seed }
var _scenes := {}
var _beam_mats := {}


func _ready() -> void:
	Fight.enemy_killed.connect(_on_enemy_killed)
	Fight.weapon_dropped.connect(func(id, at, ammo): drop("weapon", id, at, ammo))
	for k in MESH:                    # load the item meshes now, not on the first drop mid-fight
		_scene(k)


func _exit_tree() -> void:
	if Fight.enemy_killed.is_connected(_on_enemy_killed):
		Fight.enemy_killed.disconnect(_on_enemy_killed)
	for c in Fight.weapon_dropped.get_connections():
		Fight.weapon_dropped.disconnect(c.callable)


## Prototype onEnemyKilled (loot part).
func _on_enemy_killed(e, _dir: Vector3) -> void:
	if e.def.get("practice", false):
		return
	var pos: Vector3 = e.global_position + Vector3.UP * 0.9
	var cash: Array = e.def.get("cash", [15, 40])
	var amt := roundi(randf_range(float(cash[0]), float(cash[1])))
	if e.is_boss:
		amt = roundi(randf_range(400.0, 600.0))         # prototype boss 1 (Sal) cash; L01's boss has no own range yet
	var n := 3 if amt > 100 else (2 if amt > 40 else 1)
	for i in n:
		drop("cash", "", pos, roundi(float(amt) / n))
	if e.gun != "":                                    # gunners drop their gun with what is left in it
		drop("weapon", e.gun, pos, e.gun_ammo)
		e.gun = ""
	if e.melee != "":
		drop("weapon", e.melee, pos, -1)
		e.melee = ""
	if e.is_boss:
		drop("stim", PlayerCombat.STIM_IDS.pick_random(), pos)
		drop("stim", PlayerCombat.STIM_IDS.pick_random(), pos)
	elif randf() < STIM_CHANCE:
		drop("stim", STIM_POOL.pick_random(), pos)


## Spawns a pickup. kind "cash" (amount = dollars), "stim" (id = shot / patch / rush / iron), "weapon" (id from
## WeaponDefs.WEAPONS; amount = rounds left in a gun, or durability for a melee weapon, -1 = full) or "tape".
## still = placed loot that hovers where it is (level fixed loot) instead of popping out.
func drop(kind: String, id: String, pos: Vector3, amount := 0, still := false) -> Node3D:
	var key := "cash" if kind == "cash" else ("tape" if kind == "tape" else id)
	var node := Node3D.new()
	node.name = "Pickup_" + key
	var ps: PackedScene = _scene(key) if kind != "weapon" else WeaponDefs.weapon_scene(id)
	if ps:
		var vis := ps.instantiate() as Node3D
		vis.scale = Vector3.ONE * (WEAPON_SCALE if kind == "weapon" else ITEM_SCALE)
		vis.name = "Vis"
		if kind == "weapon":
			vis.rotation = Vector3(0.0, 0.0, PI * 0.5)        # lying on its side, spinning
		node.add_child(vis)
	var col: Color = CASH_COLOR if kind == "cash" else (Color("#ffd166") if kind == "tape" else (Color("#f2ead8") if kind == "weapon" else PlayerCombat.STIMS[id].color))
	node.add_child(_beam(col))
	add_child(node)
	node.global_position = pos
	var vel := Vector3.ZERO if still else Vector3(randf_range(-1.5, 1.5), randf_range(3.0, 5.0), randf_range(-1.5, 1.5))
	items.append({ node = node, kind = kind, id = id, vel = vel, t0 = Fight.now, amount = amount, still = still, seed = randf() * 6.0,
			floor = Fight.ground_at(pos.x, pos.z, pos.y - 0.6) })
	return node


func _scene(key: String) -> PackedScene:
	if not _scenes.has(key):
		_scenes[key] = load(MESH[key]) if MESH.has(key) and ResourceLoader.exists(MESH[key]) else null
	return _scenes[key]


## Two crossed additive planes, 1 m tall (prototype item beam).
func _beam(col: Color) -> Node3D:
	var key := col.to_html()
	if not _beam_mats.has(key):
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.no_depth_test = false
		m.albedo_color = Color(col, 0.22)
		_beam_mats[key] = m
	var b := Node3D.new()
	b.name = "Beam"
	for r in [0.0, PI * 0.5]:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(0.1, 1.0)
		mi.mesh = q
		mi.material_override = _beam_mats[key]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position.y = 0.5
		mi.rotation.y = r
		b.add_child(mi)
	return b


func _process(delta: float) -> void:
	var dt := delta                    # Engine.time_scale follows Fight: items freeze in hitstop like the prototype
	var p := Fight.player
	var c := Fight.combat
	for it in items.duplicate():
		var n: Node3D = it.node
		if not is_instance_valid(n):
			items.erase(it)
			continue
		var pos := n.global_position
		if not it.still:
			it.vel.y -= GRAVITY * dt
			pos += it.vel * dt
			if pos.y < float(it.floor) + 0.18:
				pos.y = float(it.floor) + 0.18
				it.vel *= 0.4
				it.vel.y = absf(it.vel.y) * 0.3
				if it.vel.length() < 0.4:
					it.still = true
			pos = Fight.collide(pos, 0.15, float(it.floor))
		else:
			pos.y = float(it.floor) + float(it.get("hover", 0.2)) + sin(Fight.now * 0.004 + it.seed) * 0.05   # "hover": rack items float higher (Spar prep room)
		var vis := n.get_node_or_null("Vis") as Node3D
		if vis:
			vis.rotation.y += dt * 2.0
		n.global_position = pos
		if p == null or c == null or c.dead or Fight.now - it.t0 < PICK_DELAY_MS:
			continue
		var to := p.global_position - pos
		to.y = 0.0
		var d := to.length()
		if it.kind == "cash":
			if d < CASH_MAGNET and d > 0.001:
				n.global_position += to / d * minf(d, dt * CASH_PULL)
			if d < CASH_PICK:
				_collect_cash(it)
		elif it.kind == "weapon":
			if d < ITEM_PICK and it.still:
				if c.weapon.is_empty() and c.grabbed == null:   # empty hands: picked up automatically
					c.equip_weapon(it.id, it.amount if WeaponDefs.is_gun(it.id) else -1, it.amount if WeaponDefs.is_melee(it.id) else -1)
					_remove(it)
				elif Fight.now - _hint_full_t > 3000.0:
					_hint_full_t = Fight.now
					Fight.readout("hands full · F swaps · F again throws what you hold", "warn")
		elif it.kind == "tape":
			if d < ITEM_PICK:
				_collect_tape(it)
		elif d < ITEM_PICK:
			_collect_stim(it)


var _hint_full_t := -1e9


## The nearest weapon on the floor within reach (prototype nearWeaponItem: 1.4 m), or {}.
func near_weapon(pos: Vector3, reach := 1.4) -> Dictionary:
	var best := {}
	var bd := reach
	for it in items:
		if it.kind != "weapon" or not it.still or not is_instance_valid(it.node):
			continue
		var d := Vector2(it.node.global_position.x - pos.x, it.node.global_position.z - pos.z).length()
		if d < bd:
			bd = d
			best = it
	return best


func take(it: Dictionary) -> void:
	_remove(it)


## The level's hidden tape (TAPE marker): saved, playable on the hideout tape player.
func _collect_tape(it: Dictionary) -> void:
	var tapes: Dictionary = GameData.save.get("tapes", {})
	tapes[str(it.amount)] = true
	GameData.save["tapes"] = tapes
	GameData.save_soon()
	Fight.callout("TAPE FOUND", "parry")
	Fight.readout("a new tape for the hideout's tape player", "good")
	Fight.picked_up.emit("+ TAPE", Color("#ffd166"))
	Fight.play("pickup")
	Fight.play("scratch")
	_remove(it)


func _collect_cash(it: Dictionary) -> void:
	var amt: int = it.amount
	GameData.save["cash"] = int(GameData.save.get("cash", 0)) + amt
	GameData.save_soon()
	Fight.stats["cash"] = int(Fight.stats.get("cash", 0)) + amt
	Fight.picked_up.emit("+$%d" % amt, CASH_COLOR)
	Fight.play("cash")
	_remove(it)


func _collect_stim(it: Dictionary) -> void:
	var id: String = it.id
	var s: Dictionary = PlayerCombat.STIMS[id]
	Fight.combat.add_stim(id)
	Fight.callout("+ %s" % s.name, "parry")
	Fight.readout("%s · %s · press %s" % [s.name, s.desc, s.key], "good")
	Fight.picked_up.emit("+ %s" % s.name, s.color)
	Fight.play("pickup")
	_remove(it)


func _remove(it: Dictionary) -> void:
	items.erase(it)
	if is_instance_valid(it.node):
		it.node.queue_free()
