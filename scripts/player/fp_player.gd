class_name FPPlayer
extends CharacterBody3D
## First-person player: movement, mouse look and the camera. Port of game.js updatePlayer() (movement parts),
## updateCamera() and the mousemove handler. Combat state lives in the PlayerCombat child.
##   walk 4.6 m/s, velocity damping k = 14, eye 1.62 m, yaw = sens × 0.0011 rad per px, head bob 0.028 m,
##   camera height per stance (+0.03 / 0 / -0.09), guard -0.03, slip dip and roll, screen shake, FOV kick.
## Flick mode (free_look off): vertical mouse = stance (PlayerCombat), pitch is automatic: it aims at the nearest
## opponent's chest and tilts a little with the stance. Free look (walking around the hideout): the mouse pitches.
##
## Scene: Player (this) → CollisionShape3D, Body (kit), PlayerCombat, FPArms, Head (y 1.62) → Camera3D → ArmTargets

const WALK_SPEED := 4.6
const ACCEL_K := 14.0
const EYE_HEIGHT := 1.62
const MOUSE_K := 0.0011
const PITCH_LIMIT := 1.2
const STANCE_CAM_Y := [0.03, 0.0, -0.09]
## Camera tilt per stance (high / mid / low), radians, on top of the automatic aim at the chest. The prototype had
## 0.05 / 0 / -0.07; raised Dec 11 2026 so the CAMERA carries the stance height: with an opponent 1.6 m away the head,
## chest and lower torso each sit a few degrees below the middle of the screen, and the two-handed weapon clips are
## authored nearly level in camera space (kit_v2_author.py CAM_HIT, kit_v2_animrig.py NN_STANCE_CAM use the same numbers).
const STANCE_PITCH := [0.08, 0.0, -0.14]
## Dec 16: on stairs and ramps the automatic pitch follows the slope you face, so the camera looks along the flight
## (up or down it) and the stance tilt above stays the same relative to the slope. Floor samples this far ahead / behind
## (under Fight.ground_at's 0.6 m step limit on the 37° L06 flights), the tilt limit, and how fast it settles.
const SLOPE_SAMPLE := 0.6
const SLOPE_MAX := 0.7
const SLOPE_K := 7.0
## How much of the aim at the target's chest is kept (prototype 0.6). Since Dec 16 it is measured from the slope
## and with the real height difference, so a goon on the same flight sits where he would on flat ground.
const AIM_K := 0.6

## Raw mouse motion in screen pixels while captured. PlayerCombat listens for the stance flick.
signal look_input(relative: Vector2)

## On: the mouse pitches the camera (walking around). Off: combat — vertical mouse is the stance stick.
@export var free_look := false

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D
@onready var combat: PlayerCombat = get_node_or_null("PlayerCombat")

var yaw := 0.0
var pitch := 0.0
var bob := 0.0
var move_amt := 0.0
var look_vx := 0.0             ## recent horizontal mouse motion, for the arm sway (prototype lookVX)
var look_vy := 0.0
var _walk_vel := Vector3.ZERO  ## prototype p.vel (walking only; slip and lunge are added on top)
var _st_y := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")
var _last_step := 0
var slope := 0.0               ## pitch of the floor in the facing direction, radians, damped (+ = going up)


func _ready() -> void:
	Fight.player = self
	head.position.y = EYE_HEIGHT
	camera.fov = GameData.cfg_get("fov")
	camera.near = 0.05
	camera.far = 120.0
	GameData.cfg_changed.connect(_on_cfg_changed)
	yaw = rotation.y
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func set_facing(yaw_rad: float) -> void:
	yaw = yaw_rad
	pitch = 0.0
	rotation.y = yaw


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var d: Vector2 = event.screen_relative
		look_input.emit(d)
		var k: float = GameData.cfg_get("sens") * MOUSE_K
		var mx := clampf(d.x, -250.0, 250.0)
		look_vx += mx
		var locked := combat != null and combat.lock != null and Fight.hittable(combat.lock)
		if not locked and not Fight.cinematic:
			yaw -= mx * k
		if free_look:
			pitch = clampf(pitch - d.y * k, -PITCH_LIMIT, PITCH_LIMIT)
			look_vy += d.y
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED \
			and not get_tree().paused:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dead := combat != null and combat.dead
	var speed := 0.0 if (dead or Fight.cinematic) else WALK_SPEED * (combat.speed_mult() if combat else 1.0)
	var wish := Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y) * speed
	var t := 1.0 - exp(-ACCEL_K * delta)
	_walk_vel.x = lerpf(_walk_vel.x, wish.x, t)
	_walk_vel.z = lerpf(_walk_vel.z, wish.z, t)
	var extra := (combat.dodge_velocity() + combat.lunge_velocity()) if combat else Vector3.ZERO
	velocity.x = _walk_vel.x + extra.x
	velocity.z = _walk_vel.z + extra.z
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= _gravity * delta
	move_and_slide()
	# prototype: player and enemies push each other apart (60 / 40)
	for e in Fight.enemies:
		if not is_instance_valid(e) or e.state in ["dead", "thrown", "grabbed"]:
			continue
		var d: Vector3 = global_position - e.global_position
		d.y = 0.0
		var dist: float = d.length()
		var m: float = 0.82 * e.scale_f
		if dist < m and dist > 0.001:
			var push: Vector3 = d * ((m - dist) / dist)
			global_position += push * 0.6
			e.global_position -= push * 0.4
	var sp := Vector2(velocity.x, velocity.z).length()
	move_amt = Fight.damp(move_amt, clampf(sp / WALK_SPEED, 0.0, 1.0), 10.0, delta)
	if sp > 1.0:
		bob += delta * sp * 2.2
		var st := floori(bob / PI)
		if st != _last_step:
			_last_step = st
			Fight.play("step")


func _process(delta: float) -> void:
	var rdt := Fight.rdt
	# ── yaw assists (prototype updatePlayer) ──
	if combat and not combat.dead and not Fight.cinematic:
		var lock: Node3D = combat.lock
		if lock and Fight.hittable(lock):
			yaw += Fight.ang_to(lock) * minf(1.0, delta * 12.0)
		elif GameData.cfg_get("soft_lock"):
			var boss := _boss()
			if boss and Fight.hittable(boss):
				var a := Fight.ang_to(boss)
				if absf(a) < 0.7 and Fight.dist_to(boss) < 7.0:
					yaw += a * minf(1.0, delta * 2.2)
		# automatic pitch in flick mode: follow the slope, aim at the nearest opponent's chest, tilt with the stance
		if not free_look:
			slope = Fight.damp(slope, _floor_slope(), SLOPE_K, delta)
			var tgt: Node3D = lock if lock else Fight.find_target(4.5, 0.9)
			var tp := slope
			if tgt:
				var dy: float = tgt.global_position.y + 1.3 * tgt.scale_f - (global_position.y + EYE_HEIGHT)
				var aim := atan2(dy, maxf(0.9, Fight.dist_to(tgt)))
				tp += (aim - slope) * AIM_K
			tp += STANCE_PITCH[combat.stance]
			pitch = Fight.damp(pitch, tp, 9.0, delta)
	look_vx = Fight.damp(look_vx, 0.0, 10.0, rdt)
	look_vy = Fight.damp(look_vy, 0.0, 10.0, rdt)
	# ── camera (prototype updateCamera, first-person branch) ──
	var tt := Fight.real_ms() * 0.001
	@warning_ignore("shadowed_variable_base_class")
	var tr := Fight.trauma * Fight.trauma
	var sy := (sin(tt * 37.1) + sin(tt * 23.7 + 1.3)) * 0.5 * tr * 0.045
	var spt := (sin(tt * 41.3 + 2.1) + sin(tt * 29.9)) * 0.5 * tr * 0.045
	var sr := sin(tt * 31.7 + 0.7) * tr * 0.06
	var dodge_roll := 0.0
	var dodge_dip := 0.0
	var stance := 1
	var guarding := false
	if combat:
		stance = combat.stance
		guarding = combat.is_guarding()
		if not combat.dodge.is_empty():
			var k: float = (Fight.now - combat.dodge.t0) / combat.dodge.dur
			dodge_roll = -combat.dodge.mr * 0.07 * sin(k * PI)
			dodge_dip = -0.08 * sin(k * PI)
	_st_y = Fight.damp(_st_y, STANCE_CAM_Y[stance], 22.0, rdt)
	head.position.y = EYE_HEIGHT + _st_y + sin(bob * 2.0) * 0.028 * move_amt + (-0.03 if guarding else 0.0) + dodge_dip
	rotation.y = yaw
	head.rotation = Vector3(pitch + spt + Fight.pitch_kick, sy, Fight.roll + sr + dodge_roll)
	camera.fov = float(GameData.cfg_get("fov")) + Fight.fov_kick


## Slope of the floor along the facing direction (radians, + = up). The floor is sampled behind, under and ahead of
## the player; a tilt only counts when both halves rise (or both fall) the same way, so a kerb, a ledge or a single step
## doesn't nod the camera, but a flight of stairs or a ramp does. 0 off the floor and on flat levels.
func _floor_slope() -> float:
	if not is_on_floor() or not Fight.ground_fn.is_valid():
		return 0.0
	var fwd := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var p := global_position
	var h0 := Fight.ground_at(p.x, p.z, p.y)
	var a := p + fwd * SLOPE_SAMPLE
	var b := p - fwd * SLOPE_SAMPLE
	var up := Fight.ground_at(a.x, a.z, h0) - h0
	var dn := h0 - Fight.ground_at(b.x, b.z, h0)
	if up * dn <= 0.0:
		return 0.0
	var rise := signf(up) * minf(absf(up), absf(dn))
	return clampf(atan2(rise, SLOPE_SAMPLE), -SLOPE_MAX, SLOPE_MAX)


func _boss() -> Node3D:
	for e in Fight.enemies:
		if is_instance_valid(e) and e.is_boss:
			return e
	return null


func _on_cfg_changed(key: String, value: Variant) -> void:
	if key == "fov":
		camera.fov = value
