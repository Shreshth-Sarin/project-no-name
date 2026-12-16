class_name Breakable
extends Node3D
## A prop you can punch apart (crates). NOT in the prototype (added Dec 5): the brief lists breakables as a level
## layer; these are the first, and they are where the player finds health between waves.
##   hp 20: two hooks (16) or three straights (9) smash it; each hit jolts it.
##   Smashed: the collider turns off, the mesh bursts into chunks, and it drops cash ($5-20) and, 35 % of the time,
##   a stim (shot, patch, patch: mostly health).
## The punch reaches it through PlayerCombat._resolve_hit (Fight.breakables), using the punch's own range and arc.
## Put the prop (a kit module) under this node at the origin.

signal smashed(b: Node3D)

@export var hp := 20.0
## Horizontal reach added to the punch range (about half the prop's width).
@export var radius := 0.5
@export var cash_range := Vector2(5, 20)
@export var stim_chance := 0.35
@export var stim_pool: Array[String] = ["shot", "patch", "patch"]
## Sound when it breaks (an SFX event name): crates "crash", glass "glass".
@export var sound := "crash"

var broken := false
var loot                       ## Loot node that receives the drops
var _chunks: Array = []        ## { node, vel, spin, t }
var _jolt := 0.0


func _ready() -> void:
	Fight.breakables.append(self)


func _exit_tree() -> void:
	Fight.breakables.erase(self)


func take_hit(a: Dictionary, data: AttackData) -> void:
	if broken:
		return
	hp -= data.damage
	_jolt = 1.0
	Fight.play("hit", [a.kind == &"hook", Fight.pan_for(self)])
	Fight.hitstop(30.0)
	Fight.shake(0.1)
	if hp <= 0.0:
		var dir := global_position - Fight.player.global_position
		dir.y = 0.0
		smash(dir.normalized())


func smash(dir: Vector3) -> void:
	broken = true
	Fight.play(sound, [0.2] if sound == "crash" else [Fight.pan_for(self)])
	Fight.shake(0.25)
	var mat: Material = null
	for mi in find_children("*", "MeshInstance3D", true, false):
		if mat == null:
			mat = (mi as MeshInstance3D).get_active_material(0)
		(mi as MeshInstance3D).visible = false
	for cs in find_children("*", "CollisionShape3D", true, false):
		(cs as CollisionShape3D).disabled = true
	for i in 12:                                            # planks and splinters, big enough to read at 270 px
		var m := MeshInstance3D.new()
		var b := BoxMesh.new()
		b.size = Vector3(randf_range(0.2, 0.5), randf_range(0.06, 0.12), randf_range(0.1, 0.25)) if i % 3 else Vector3.ONE * randf_range(0.1, 0.18)
		m.mesh = b
		if mat:
			m.material_override = mat
		add_child(m)
		m.top_level = true                                  # chunks fly in world space
		m.global_position = global_position + Vector3(randf_range(-0.3, 0.3), randf_range(0.2, 0.8), randf_range(-0.3, 0.3))
		var v := dir * randf_range(1.5, 4.0) + Vector3(randf_range(-2.0, 2.0), randf_range(2.0, 5.0), randf_range(-2.0, 2.0))
		_chunks.append({ node = m, vel = v, spin = Vector3(randf_range(-9, 9), randf_range(-9, 9), randf_range(-9, 9)), t = 0.0 })
	if loot:
		var at := global_position + Vector3.UP * 0.6
		loot.drop("cash", "", at, roundi(randf_range(cash_range.x, cash_range.y)))
		if randf() < stim_chance:
			loot.drop("stim", stim_pool.pick_random(), at)
	smashed.emit(self)


func _process(delta: float) -> void:
	if _jolt > 0.0:
		_jolt = maxf(0.0, _jolt - delta * 6.0)
		var vis := get_child(0) as Node3D
		if vis and not broken:
			vis.rotation.z = sin(_jolt * 20.0) * 0.06 * _jolt
			vis.scale = Vector3.ONE * (1.0 + 0.05 * _jolt)
	for c in _chunks.duplicate():
		var n: MeshInstance3D = c.node
		c.t += delta
		var fl: float = global_position.y + 0.04
		if n.position.y > fl or c.vel.y > 0.0:
			c.vel.y -= 16.0 * delta
			n.position += c.vel * delta
			n.rotation += c.spin * delta
			if n.position.y <= fl:
				n.position.y = fl
				c.vel *= 0.3
				c.vel.y = 0.0
				c.spin *= 0.2
		if c.t > 6.0:
			n.scale = Vector3.ONE * maxf(0.0, 1.0 - (c.t - 6.0))
			if c.t > 7.0:
				n.queue_free()
				_chunks.erase(c)
