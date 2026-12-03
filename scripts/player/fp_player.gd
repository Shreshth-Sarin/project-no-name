class_name FPPlayer
extends CharacterBody3D
## First-person walker: WASD + mouse look. Used in the hideout now; the combat player builds on it later.
## Numbers from game.js (updatePlayer / updateCamera / mousemove):
##   walk 4.6 m/s, velocity damping k = 14, eye height 1.62 m, collision radius 0.4 m,
##   yaw = sens × 0.0011 rad per mouse pixel, head bob 0.028 m at bob += dt × speed × 2.2.
##
## Expected scene (scenes/player/player.tscn):
##   Player (CharacterBody3D, this script)
##   ├─ CollisionShape3D  (CapsuleShape3D r 0.4, h 1.8, at y 0.9)
##   └─ Head (Node3D)     (y is set from EYE_HEIGHT at runtime)
##      └─ Camera3D

const WALK_SPEED := 4.6
const ACCEL_K := 14.0       # prototype: vel = damp(vel, target, 14, dt)
const EYE_HEIGHT := 1.62
const MOUSE_K := 0.0011     # rad per pixel per sensitivity unit
const PITCH_LIMIT := 1.2    # rad, prototype free-look clamp
const BOB_AMP := 0.028
const BOB_RATE := 2.2

## Hideout: the mouse pitches the camera. Combat in "flick" mode turns this off:
## vertical mouse motion becomes the stance stick and pitch is automatic (aim at the nearest opponent's chest).
@export var free_look := true

@onready var head: Node3D = $Head
@onready var camera: Camera3D = $Head/Camera3D

var yaw := 0.0
var pitch := 0.0
var _bob := 0.0
var _move_amt := 0.0
var _gravity: float = ProjectSettings.get_setting("physics/3d/default_gravity")


func _ready() -> void:
	head.position.y = EYE_HEIGHT
	camera.fov = GameData.cfg_get("fov")
	camera.near = 0.05      # prototype camera near / far
	camera.far = 120.0
	GameData.cfg_changed.connect(_on_cfg_changed)
	yaw = rotation.y
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## Face a world yaw (radians, Godot convention: 0 = looking down -Z).
func set_facing(yaw_rad: float) -> void:
	yaw = yaw_rad
	pitch = 0.0
	rotation.y = yaw


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# screen_relative = raw screen pixels, not scaled by window stretch: closest match to the browser's movementX.
		var d: Vector2 = event.screen_relative
		var k: float = GameData.cfg_get("sens") * MOUSE_K
		yaw -= d.x * k
		if free_look:
			pitch = clampf(pitch - d.y * k, -PITCH_LIMIT, PITCH_LIMIT)
	elif event.is_action_pressed("pause"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE   # placeholder until the pause menu exists
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED  # click back into the game
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	# Look is applied every rendered frame (not per physics tick) so the mouse never feels stepped.
	rotation.y = yaw
	head.rotation.x = pitch
	# Head bob, prototype updateCamera: sin(bob × 2) × 0.028 × moveAmt.
	var speed := Vector2(velocity.x, velocity.z).length()
	_move_amt = lerpf(_move_amt, clampf(speed / WALK_SPEED, 0.0, 1.0), 1.0 - exp(-10.0 * delta))
	if speed > 1.0:
		_bob += delta * speed * BOB_RATE
	head.position.y = EYE_HEIGHT + sin(_bob * 2.0) * BOB_AMP * _move_amt


func _physics_process(delta: float) -> void:
	# get_vector returns a circle-clamped 2D input; forward is -y, which maps to -Z (Godot's forward).
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var wish := Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y) * WALK_SPEED
	var t := 1.0 - exp(-ACCEL_K * delta)
	velocity.x = lerpf(velocity.x, wish.x, t)
	velocity.z = lerpf(velocity.z, wish.z, t)
	if is_on_floor():
		velocity.y = 0.0
	else:
		velocity.y -= _gravity * delta
	move_and_slide()


func _on_cfg_changed(key: String, value: Variant) -> void:
	if key == "fov":
		camera.fov = value
