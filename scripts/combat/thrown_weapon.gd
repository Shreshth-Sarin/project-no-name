extends Node3D
## A weapon the player threw (prototype throwWeapon / updateThrownItem): flies 17 m/s, spins, hits the first enemy
## in its path ("BONK": melee 22 / gun 12 damage, 30 posture, stagger) or clatters against a wall / the floor.
## Spawned by PlayerCombat.throw_weapon(); not a pickup any more.

var id := ""
var vel := Vector3.ZERO
var spin := 16.0
var t0 := 0.0
var _vis: Node3D


func setup(wid: String, from: Vector3, dir: Vector3) -> void:
	id = wid
	var ps := WeaponDefs.weapon_scene(wid)
	if ps:
		_vis = ps.instantiate()
		add_child(_vis)
	position = from
	vel = dir * 17.0 + Vector3.UP * 1.2
	spin = randf_range(14.0, 20.0)
	t0 = Fight.now
	look_at_from_position(from, from + dir, Vector3.UP)


func _process(delta: float) -> void:
	var dt := delta
	vel.y -= 9.0 * dt
	var pos := global_position + vel * dt
	if _vis:
		_vis.rotate_x(spin * dt)
	for e in Fight.enemies:
		if not Fight.hittable(e):
			continue
		if Vector2(e.global_position.x - pos.x, e.global_position.z - pos.z).length() < 0.75 * e.scale_f and pos.y < 2.1 * e.scale_f:
			var kd := Vector3(vel.x, 0.0, vel.z).normalized()
			var melee := WeaponDefs.is_melee(id)
			e.hp -= 22.0 if melee else 12.0
			e.add_posture(30.0)
			e.flash_t = Fight.now
			e.kv += kd * 4.0
			if not e.is_boss and not e.def.get("armor", false):
				Fight.drop_pending(e)
				e.combo = []
				e.atk = {}
				e.aim = {}
				e.release()
				e.set_state("stagger")
				e.stagger_dur = 600.0
			Fight.play("hit", [true, Fight.pan_for(e)])
			Fight.hitstop(60.0)
			Fight.shake(0.25)
			Fight.callout("BONK")
			Fight.burst(e.global_position + Vector3.UP * 1.5, kd, 8, 3.0)
			Fight.impact(e.global_position + Vector3.UP * 1.5, kd, "heavy")
			Fight.combo_add("BONK")
			if e.hp <= 0.0 and not e.is_boss:
				e.kill(kd, 6.0)
			elif e.posture >= e.posture_max:
				e.break_enemy()
			queue_free()
			return
	var pushed := Fight.collide(pos, 0.1, pos.y - 1.0)
	if pos.y < 0.1 or pushed.distance_to(pos) > 0.0001 or Fight.now - t0 > 2500.0:
		Fight.play("block", [Fight.pan_for(self)])
		queue_free()
		return
	global_position = pos
