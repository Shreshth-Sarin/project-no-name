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
##
## Dec 16: no more pixelated mirror. In the game the world is drawn at ~270 px, so the glass itself can't be sharper
## than that. When a PS2View is running, the glass now writes a key colour and the PS2 post pass (which runs per
## screen pixel) draws the reflection there at full resolution (shaders/ps2/fx/fx_mirror.gdshaderinc); this node
## feeds it the reflection texture and the view camera every frame. The reflection's own resolution follows how big
## the glass is on screen (up to max_resolution), and it is sampled smoothly. Without a PS2View the glass draws the
## picture itself, as before, but filtered smoothly.

const MIRROR_ONLY_LAYER := 20                       ## render layer number (bit value 1 << 19)
## Dec 16: the glass itself sits on its own render layer, which the reflection camera leaves out. Its near plane is the
## glass plane, so it used to draw the glass now and then, and the glass samples the reflection texture it was
## rendering into ("same texture in framebuffer attachment and a uniform" error).
const GLASS_LAYER := 19
const SHADER := preload("res://shaders/ps2/mirror.gdshader")

## Smallest / largest reflection height in pixels. The real height follows the glass's height on screen.
@export var min_resolution := 240
@export var max_resolution := 1440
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
var _view                                           ## PS2View (group "ps2_view") when the game runs one, else null
var _composite := false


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
	_set_height(min_resolution)
	_sv.msaa_3d = Viewport.MSAA_2X                  # Dec 16: smooth edges inside the glass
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
	glass.layers = 1 << (GLASS_LAYER - 1)
	process_priority = 100                          # after the player has moved the camera this frame
	_view = get_tree().get_first_node_in_group(&"ps2_view")


func _exit_tree() -> void:
	_set_composite(false)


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
	_set_composite(on and _view != null and is_instance_valid(_view) and _view.ps2_enabled and _view.post_material != null)
	if not on:
		return
	# reflection resolution: about the glass's height on screen, in real window pixels
	var win_h := float(get_window().size.y)
	var on_screen := win_h * size.y / (2.0 * maxf(dn, 0.05) * tan(deg_to_rad(main.fov) * 0.5))
	var want := clampi(roundi(on_screen / 32.0) * 32, min_resolution, mini(max_resolution, maxi(min_resolution, roundi(win_h))))
	if absf(want - _sv.size.y) > _sv.size.y * 0.12:
		_set_height(want)
	var eye := main.global_position - 2.0 * dn * normal
	var z := -normal                                # the camera looks along -Z = out of the wall, into the room
	var b := Basis(up.cross(z).normalized(), up, z)
	_cam.global_transform = Transform3D(b, eye)
	var local := b.transposed() * (center - eye)    # glass centre in camera space; local.z = -distance to the plane
	_cam.set_frustum(size.y, Vector2(local.x, local.y), maxf(-local.z, 0.01), far)
	if _composite:
		var pm: ShaderMaterial = _view.post_material
		var vp := main.get_camera_projection() * Projection(main.get_camera_transform().affine_inverse())
		pm.set_shader_parameter(&"mirror_inv_vp", vp.inverse())
		pm.set_shader_parameter(&"mirror_cam", main.global_position)


func _set_height(h: int) -> void:
	_sv.size = Vector2i(maxi(16, roundi(h * size.x / size.y)), h)


## Composite on: the glass writes the key colour and the post pass draws the reflection (see the note at the top).
func _set_composite(on: bool) -> void:
	if on == _composite:
		return
	_composite = on
	if _mat:
		_mat.set_shader_parameter(&"composite", on)
	if _view == null or not is_instance_valid(_view) or _view.post_material == null:
		return
	var pm: ShaderMaterial = _view.post_material
	pm.set_shader_parameter(&"mirror_on", on)
	if on:
		pm.set_shader_parameter(&"mirror_tex", _sv.get_texture())
		pm.set_shader_parameter(&"mirror_center", center)
		pm.set_shader_parameter(&"mirror_right", right)
		pm.set_shader_parameter(&"mirror_up", up)
		pm.set_shader_parameter(&"mirror_size", size)
	else:
		pm.set_shader_parameter(&"mirror_tex", null)


func _on_screen(cam: Camera3D) -> bool:
	var hx := right * size.x * 0.5
	var hy := up * size.y * 0.5
	for c in [center, center + hx + hy, center - hx + hy, center + hx - hy, center - hx - hy]:
		if cam.is_position_in_frustum(c):
			return true
	return false
