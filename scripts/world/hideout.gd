extends Node3D
## Hideout scene root. Puts the player on a marker from NN_env_hideout.glb and prints the lights for tuning.
## Marker facing: the current export (2026-12-03) has every marker empty rotated +90° on X, so the facing
## direction is the marker's local +Y and local +Z points down. marker_front() handles both that and the
## intended convention (+Z = Vector3.MODEL_FRONT, like characters), so it keeps working after a Blender fix.
## A camera looks down -Z, so the player's yaw is chosen to point -Z along the marker's front.
##
## Expected scene (scenes/hideout.tscn):
##   Hideout (Node3D, this script)
##   ├─ NN_env_hideout    (instance of res://art/env/NN_env_hideout.glb, not edited)
##   ├─ WorldEnvironment
##   └─ Player            (instance of res://scenes/player/player.tscn)

@export var spawn_marker := "SPAWN_intro"
@export var env_path: NodePath = ^"NN_env_hideout"
@export var player_path: NodePath = ^"Player"


func _ready() -> void:
	var env := get_node_or_null(env_path) as Node3D
	var player := get_node_or_null(player_path) as FPPlayer
	if env == null or player == null:
		push_error("hideout.gd: expected children '%s' and '%s'" % [env_path, player_path])
		return
	var m := env.find_child(spawn_marker, true, false) as Node3D
	if m == null:
		push_error("hideout.gd: marker '%s' not found in the hideout .glb" % spawn_marker)
		return
	var front := marker_front(m)
	player.global_position = m.global_position
	player.set_facing(atan2(-front.x, -front.z))
	print("HIDEOUT spawn %s at %s facing %s" % [spawn_marker, m.global_position, front.normalized()])
	for l in env.find_children("*", "OmniLight3D", true, false):
		var o := l as OmniLight3D
		print("HIDEOUT light %s energy=%.2f range=%.2f color=%s blender_W=%s" % [o.name, o.light_energy, o.omni_range, o.light_color.to_html(false), o.get_meta("blender_watts", "?")])


## Horizontal facing of a hideout marker (unit vector, y = 0). See the note at the top of this file.
static func marker_front(m: Node3D) -> Vector3:
	var b := m.global_basis
	var f := Vector3(b.z.x, 0.0, b.z.z)
	if f.length() < 0.5:          # +Z is vertical: current export, facing is local +Y
		f = Vector3(b.y.x, 0.0, b.y.z)
	return f.normalized()
