class_name ParryKill
extends Node
## Parry kill cinematic, goons only (bosses keep the prototype parry). NOT in the prototype (added 2026-12-03;
## GameData "parry_kill" turns it off, then every parry does the prototype's posture damage + recoil again).
##
## On a parry: the camera swings out to an over-the-shoulder third-person shot, time slows, the player throws the
## finisher punch, the enemy is launched (prototype killEnemy, force 13) and stays down, the camera follows it from
## the side, time comes back up, and the camera glides back into the player's eyes.
##
## Timing runs on the real clock (Fight.real_ms), so the camera moves smoothly through hitstop and slow motion; the
## punch and the flying body run on game time, so they are what slows down.
## Every number that shapes the shot is a constant below.

const CINE_FOV := 55.0
const IN_TIME := 0.45           ## s, FP → over-the-shoulder
const WINDUP_SCALE := 0.35      ## time scale while the punch winds up
const IMPACT_SCALE := 0.12      ## time scale right after the hit
const IMPACT_HOLD := 0.55       ## s at IMPACT_SCALE
const RAMP_TIME := 0.5          ## s back to normal speed
const TO_SIDE_TIME := 0.35      ## s, over-the-shoulder → side tracking shot
const OUT_DELAY := 0.25         ## s after the body lands (or MAX_FLIGHT) before the camera returns
const MAX_FLIGHT := 1.6         ## s after impact
const OUT_TIME := 0.6           ## s, back into first person
const LAUNCH_FORCE := 13.0      ## prototype finisher kill uses 12
## Over-the-shoulder shot, relative to the player: back along the line to the enemy, right, up.
const SHOULDER := Vector3(1.15, 1.75, 1.9)
## Side shot, relative to the midpoint between player and enemy at impact: right, up, toward the enemy.
const SIDE := Vector3(3.4, 1.1, 0.6)

var combat: PlayerCombat
var player: FPPlayer
var enemy: Enemy
var cam: Camera3D
var _t0 := 0.0
var _phase := "in"
var _phase_t0 := 0.0
var _from := Transform3D()
var _from_fov := 70.0
var _d := Vector3.FORWARD       ## flat direction player → enemy at the start
var _r := Vector3.RIGHT
var _impact_t := -1.0
var _landed_t := -1.0
var _side_origin := Vector3.ZERO
var _look := Vector3.ZERO


func start(c: PlayerCombat, e: Enemy, punch_hand: StringName) -> void:
	combat = c
	player = c.player
	enemy = e
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = 100                     # after the player and the enemy have moved this frame
	Fight.cinematic = true
	Fight.cine_scale = WINDUP_SCALE
	_t0 = Fight.real_ms() / 1000.0
	_phase_t0 = 0.0
	# freeze the fight: the enemy reels, nobody else's attack lands, the player stops guarding
	Fight.drop_pending(e)
	e.combo = []
	e.atk = {}
	e.set_state("recoil")
	e.recoil_dur = 1e6
	c.guard_held = false
	c.buffer = {}
	c.lock = null
	_d = e.global_position - player.global_position
	_d.y = 0.0
	_d = _d.normalized() if _d.length() > 0.01 else -player.global_basis.z
	_r = _d.cross(Vector3.UP).normalized()
	player.set_facing(atan2(-_d.x, -_d.z))
	# show the whole body (third person)
	var body := player.get_node_or_null("Body")
	if body:
		body.first_person = false
	# the punch: the prototype's finisher swing, its hit handled here (cine = true)
	c.action = {}
	c.begin_attack(&"finisher", punch_hand, e, false)
	c.action.cine = true
	# the cinematic camera starts exactly where the eyes are
	cam = Camera3D.new()
	cam.name = "ParryKillCam"
	cam.near = 0.05
	cam.far = 120.0
	player.get_parent().add_child(cam)
	cam.global_transform = player.camera.global_transform
	cam.fov = player.camera.fov
	cam.current = true
	_from = cam.global_transform
	_from_fov = cam.fov
	_look = (player.global_position + e.global_position) * 0.5 + Vector3.UP * 1.25


func _process(_delta: float) -> void:
	if cam == null:
		return
	var t := Fight.real_ms() / 1000.0 - _t0
	var valid := is_instance_valid(enemy)
	# the punch connects at the start of its active phase
	if _impact_t < 0.0 and valid:
		var a: Dictionary = combat.action
		if a.is_empty() or combat.act_phase(a)[0] >= PlayerCombat.Phase.ACTIVE:
			_impact(t)
	# time scale: slow wind-up → very slow after impact → back to normal
	if _impact_t >= 0.0:
		var k := t - _impact_t - IMPACT_HOLD
		Fight.cine_scale = IMPACT_SCALE if k < 0.0 else lerpf(IMPACT_SCALE, 1.0, _smooth(k / RAMP_TIME))
	if valid and _impact_t >= 0.0 and _landed_t < 0.0 and (enemy.landed or t - _impact_t > MAX_FLIGHT):
		_landed_t = t
	# camera
	var target: Transform3D
	var fov := CINE_FOV
	match _phase:
		"in":
			target = _shoulder_shot()
			var k := _smooth((t - _phase_t0) / IN_TIME)
			_apply(_from.interpolate_with(target, k), lerpf(_from_fov, CINE_FOV, k))
			if _impact_t >= 0.0:
				_next("side", t)
		"side":
			target = _side_shot()
			var k := _smooth((t - _phase_t0) / TO_SIDE_TIME)
			_apply(_from.interpolate_with(target, k), lerpf(_from_fov, CINE_FOV, k))
			if _landed_t >= 0.0 and t - _landed_t > OUT_DELAY:
				_next("out", t)
		"out":
			var k := _smooth((t - _phase_t0) / OUT_TIME)
			target = player.camera.global_transform
			fov = player.camera.fov
			_apply(_from.interpolate_with(target, k), lerpf(_from_fov, fov, k))
			if k > 0.8:
				var body := player.get_node_or_null("Body")
				if body and not body.first_person:
					body.first_person = true          # arms-only view again, just before the cut back
					cam.cull_mask = player.camera.cull_mask
			if k >= 1.0:
				_finish()


func _impact(t: float) -> void:
	_impact_t = t
	var dir := enemy.global_position - player.global_position
	dir.y = 0.0
	dir = dir.normalized() if dir.length() > 0.01 else _d
	enemy.kill(dir, LAUNCH_FORCE)
	_side_origin = (player.global_position + enemy.global_position) * 0.5
	Fight.hitstop(140.0)
	Fight.shake(0.8)
	Fight.flash = 0.7
	Fight.fov_kick += 6.0
	Fight.glitch(0.9)
	Fight.play("finisher")
	Fight.stats.finishers += 1
	Fight.callout("LIGHTS OUT", "big")


func _shoulder_shot() -> Transform3D:
	var p := player.global_position
	var pos := p - _d * SHOULDER.z + _r * SHOULDER.x + Vector3.UP * SHOULDER.y
	var look := (p + (enemy.global_position if is_instance_valid(enemy) else p + _d * 2.0)) * 0.5 + Vector3.UP * 1.25
	_look = look
	return Transform3D(Basis.looking_at(look - pos), pos)


func _side_shot() -> Transform3D:
	var pos := _side_origin + _r * SIDE.x + Vector3.UP * SIDE.y + _d * SIDE.z
	if is_instance_valid(enemy):
		var body := enemy.global_position + Vector3.UP * (enemy.y + 0.9)
		_look = _look.lerp(body, 1.0 - exp(-Fight.rdt * 8.0))   # follow the flying body, slightly behind
	return Transform3D(Basis.looking_at(_look - pos), pos)


func _apply(xf: Transform3D, fov: float) -> void:
	cam.global_transform = xf
	cam.fov = fov


func _next(phase: String, t: float) -> void:
	_phase = phase
	_phase_t0 = t
	_from = cam.global_transform
	_from_fov = cam.fov


func _finish() -> void:
	player.camera.current = true
	cam.queue_free()
	cam = null
	Fight.cine_scale = 1.0
	Fight.cinematic = false
	queue_free()


func _exit_tree() -> void:
	if cam:                         # level unloaded mid-shot: never leave the game slowed or input locked
		Fight.cine_scale = 1.0
		Fight.cinematic = false


static func _smooth(k: float) -> float:
	k = clampf(k, 0.0, 1.0)
	return k * k * (3.0 - 2.0 * k)
