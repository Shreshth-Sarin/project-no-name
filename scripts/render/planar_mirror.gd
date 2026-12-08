class_name PlanarMirror
extends Node3D
## A real-time mirror (Dec 7) for a flat, vertical glass mesh. A second camera renders the room into a small
## SubViewport and shaders/ps2/mirror.gdshader shows that picture on the glass.
##
## How it works: the reflection camera sits at the viewer's position mirrored through the glass plane and looks out
## of the wall, square to it. Its frustum is "off-axis" (Camera3D.set_frustum with an offset) so that its near plane
## is exactly the glass rectangle. Everything behind the glass is clipped, and every point on the glass maps 1:1 to
## the same point of the picture, so the shader only needs the glass's centre / axes / size.
## (Unity / Unreal: the same idea as a planar reflection probe, built by hand.)
##
## Cost: one extra low-res render (default 360 px tall, PS2-crunchy) only while the glass is on screen and the viewer
## is within max_distance in front of it; otherwise the SubViewport stops updating.
##
## What it shows: render layer 1 (world) + layer 20 (MirrorDouble: your body as seen from outside). It leaves out
## layer 2 (the first-person body) and layer 3 (first-person arms + held weapon), which only make sense from your eyes.

const MIRROR_ONLY_LAYER := 20                       ## render layer number (bit value 1 << 19)
const SHADER := preload("res://shaders/ps2/mirror.gdshader")

@export var resolution_height := 360
@export var max_distance := 9.0
@export var far := 40.0

var glass: MeshInstance3D
var center: Vector3
var normal: Vector3                                 ## out of the glass, into the room
var right: Vector3                                  ## the viewer's right when facing the glass
var up := Vector3.UP
var size: Vector2                                   ## metres along right / up
var active := false

var _sv: SubViewport
var _cam: Camera3D
var _mat: ShaderMaterial


## glass: the mirror's glass mesh (thin box or quad, vertical). room_point: any point in front of the glass (decides
## which side is the reflective one).
func setup(glass_mesh: MeshInstance3D, room_point: Vector3) -> void:
	glass = glass_mesh
	var box: AABB = glass.global_transform * glass.get_aabb()
	center = box.get_center()
	# the thinnest world axis is the normal (the hideout glass is axis-aligned)
	var ext := box.size
	var axis := Vector3.RIGHT if ext.x <= ext.z else Vector3.BACK
	normal = axis if (room_point - center).dot(axis) > 0.0 else -axis
	right = up.cross(normal).normalized()
	size = Vector2(absf(ext.dot(right.abs())), ext.y)
	_sv = SubViewport.new()
	_sv.name = "MirrorView"
	_sv.size = Vector2i(maxi(16, roundi(resolution_height * size.x / size.y)), resolution_height)
	_sv.msaa_3d = Viewport.MSAA_DISABLED
	_sv.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_sv.audio_listener_enable_3d = false
	add_child(_sv)
	_cam = Camera3D.new()
	_cam.name = "MirrorCam"
	_cam.projection = Camera3D.PROJECTION_FRUSTUM
	_cam.cull_mask = 1 | (1 << (MIRROR_ONLY_LAYER - 1))
	_cam.current = true
	_sv.add_child(_cam)
	_mat = ShaderMaterial.new()
	_mat.shader = SHADER
	_mat.set_shader_parameter(&"reflection", _sv.get_texture())
	_mat.set_shader_parameter(&"mirror_center", center)
	_mat.set_shader_parameter(&"mirror_right", right)
	_mat.set_shader_parameter(&"mirror_up", up)
	_mat.set_shader_parameter(&"mirror_size", size)
	_mat.set_shader_parameter(&"live", false)
	glass.material_override = _mat
	process_priority = 100                          # after the player has moved the camera this frame


func _process(_delta: float) -> void:
	if glass == null:
		return
	var main := get_viewport().get_camera_3d()
	var on := false
	var dn := 0.0
	if main and main != _cam:
		var p := main.global_position
		dn = (p - center).dot(normal)
		on = dn > 0.03 and p.distance_to(center) < max_distance and _on_screen(main)
	if on != active:
		active = on
		_sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS if on else SubViewport.UPDATE_DISABLED
		_mat.set_shader_parameter(&"live", on)
	if not on:
		return
	var eye := main.global_position - 2.0 * dn * normal
	var z := -normal                                # the camera looks along -Z = out of the wall, into the room
	var b := Basis(up.cross(z).normalized(), up, z)
	_cam.global_transform = Transform3D(b, eye)
	var local := b.transposed() * (center - eye)    # glass centre in camera space; local.z = -distance to the plane
	_cam.set_frustum(size.y, Vector2(local.x, local.y), maxf(-local.z, 0.01), far)


func _on_screen(cam: Camera3D) -> bool:
	var hx := right * size.x * 0.5
	var hy := up * size.y * 0.5
	for c in [center, center + hx + hy, center - hx + hy, center + hx - hy, center - hx - hy]:
		if cam.is_position_in_frustum(c):
			return true
	return false
