@tool
class_name PS2View
extends Control
## The PS2 render: draws its SubViewport child (the 3D world) at ~270 px tall, scales it up with hard pixels and
## runs the post stack (res://shaders/ps2/ps2_post.gdshader) over it. Port of game.js renderFrame().
##
## Scene layout (scenes/main.tscn):
##   Main (Node)
##   ├─ PS2View (Control, this script, full screen)
##   │  └─ SubViewport          ← the 3D world goes inside (the level scene, with the player camera)
##   │     └─ Hideout
##   └─ HUD (CanvasLayer)       ← crisp layer, drawn after the post stack (HUD, combat markers, tuning panel)
##
## Tweak the look: select PS2View → Inspector → Post Material (every effect is a group with an on/off switch).
## Works in the editor too (@tool): open main.tscn in the 2D view and the image updates as you change values.
## Runtime FX for gameplay code: fx_glitch(), fx_blur(), set_tint(), set_grade().

## Height of the low-res 3D image in pixels. Width follows the screen's aspect ratio.
@export_range(90, 1080, 1) var target_height := 270:
	set(v):
		target_height = v
		_resize()
## Scale up by a whole number (every low-res pixel the same size). Off = exactly target_height, like the prototype,
## which can make some pixel rows one screen pixel taller than others.
@export var integer_scale := false:
	set(v):
		integer_scale = v
		_resize()
## Vertex wobble grid in clip space (prototype: 180 × 101). Sets the ps2_snap_grid shader global. (0, 0) = off.
@export var snap_grid := Vector2(180, 101):
	set(v):
		snap_grid = v
		_apply_snap()
## Off = full resolution, no post stack, no wobble. For A/B checks.
@export var ps2_enabled := true:
	set(v):
		ps2_enabled = v
		_apply_enabled()
@export var post_material: ShaderMaterial = preload("res://shaders/ps2/ps2_post_material.tres"):
	set(v):
		post_material = v
		_apply_enabled()

## Prototype decay rates (game.js frame()): glitch -2.2 / s, blur -0.9 / s.
const GLITCH_DECAY := 2.2
const BLUR_DECAY := 0.9

var _display: TextureRect
var _glitch := 0.0
var _blur := 0.0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_display = TextureRect.new()
	_display.name = "Display"
	_display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_display.stretch_mode = TextureRect.STRETCH_SCALE
	_display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_display, false, Node.INTERNAL_MODE_FRONT)   # internal: built by code, never saved in the scene
	resized.connect(_resize)
	get_viewport().size_changed.connect(_resize)
	_apply_enabled()
	_apply_snap()
	if not Engine.is_editor_hint():
		add_to_group(&"ps2_view")     # Fight.glitch() and the combat HUD find the view through this group


## Where a world point lands on screen (this Control's space), through the camera inside the SubViewport.
## The HUD uses it to draw crisp markers over the low-res image (prototype overlayScene). Check is_behind first.
func world_to_screen(world: Vector3) -> Vector2:
	var sv := get_sub_viewport()
	var cam := sv.get_camera_3d() if sv else null
	if cam == null:
		return Vector2(-1e5, -1e5)
	return cam.unproject_position(world) / Vector2(sv.size) * size


func is_behind(world: Vector3) -> bool:
	var sv := get_sub_viewport()
	var cam := sv.get_camera_3d() if sv else null
	return cam == null or cam.is_position_behind(world)


func view_camera() -> Camera3D:
	var sv := get_sub_viewport()
	return sv.get_camera_3d() if sv else null


func get_sub_viewport() -> SubViewport:
	for c in get_children():
		if c is SubViewport:
			return c
	return null


func _get_configuration_warnings() -> PackedStringArray:
	return PackedStringArray() if get_sub_viewport() else PackedStringArray(["Add a SubViewport child and put the 3D level inside it."])


# ───────────── runtime FX API (called by gameplay code) ─────────────

## Block glitch + extra chromatic aberration; decays by itself. 0.9 = finisher, 0.5 = Rush stim, 0.15 = enemy gunshot.
func fx_glitch(amount: float) -> void:
	_glitch = maxf(_glitch, amount)

## Screen blur; decays by itself. 1.0 = Shot stim.
func fx_blur(amount: float) -> void:
	_blur = maxf(_blur, amount)

## Buff tint. Rush: Color("#2a8cff"), Iron: Color("#ffb000"), none: Color.BLACK.
func set_tint(c: Color) -> void:
	if post_material:
		post_material.set_shader_parameter("tint_color", c)

## Per-level grade (game.js LEVELS[].grade). Hideout: set_grade(Color("#1a0f08"), Color("#fff0d8"), 0.35).
func set_grade(shadow: Color, highlight: Color, amount: float) -> void:
	if post_material:
		post_material.set_shader_parameter("grade_shadow", shadow)
		post_material.set_shader_parameter("grade_highlight", highlight)
		post_material.set_shader_parameter("grade_amount", amount)


func _process(delta: float) -> void:
	if Engine.is_editor_hint() or post_material == null:
		return
	_glitch = maxf(0.0, _glitch - delta * GLITCH_DECAY)
	_blur = maxf(0.0, _blur - delta * BLUR_DECAY)
	post_material.set_shader_parameter("glitch_amount", _glitch)
	post_material.set_shader_parameter("blur_amount", _blur)


# The world lives in a SubViewport, which does not get input on its own: hand it every event the HUD didn't use.
func _unhandled_input(event: InputEvent) -> void:
	if Engine.is_editor_hint():
		return
	var sv := get_sub_viewport()
	if sv:
		sv.push_input(event, true)


# ───────────── internals ─────────────

func _resize() -> void:
	if not is_inside_tree() or _display == null:
		return
	var sv := get_sub_viewport()
	if sv == null:
		return
	# Real window pixels (the project uses canvas_items stretch, so Control sizes are not pixels).
	var px := Vector2(get_viewport().get_visible_rect().size) if Engine.is_editor_hint() else Vector2(get_window().size)
	if px.y < 1.0:
		return
	var h: float
	if not ps2_enabled:
		h = px.y
	elif integer_scale:
		h = floorf(px.y / maxf(1.0, roundf(px.y / target_height)))
	else:
		h = minf(target_height, floorf(px.y / 1.5))       # prototype: divisor never below 1.5
	sv.size = Vector2i(maxi(1, roundi(h * px.x / px.y)), maxi(1, int(h)))
	sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS   # it is not inside a SubViewportContainer, so "when visible" never fires
	_display.texture = sv.get_texture()


func _apply_enabled() -> void:
	if _display:
		_display.material = post_material if ps2_enabled else null
	_apply_snap()
	_resize()


func _apply_snap() -> void:
	# The global must exist in Project Settings → Shader Globals, or every PS2 surface fails to compile.
	if not ProjectSettings.has_setting("shader_globals/ps2_snap_grid"):
		if is_inside_tree():
			push_warning("PS2View: add the shader global 'ps2_snap_grid' (vec2) in Project Settings → Shader Globals")
		return
	RenderingServer.global_shader_parameter_set(&"ps2_snap_grid", snap_grid if ps2_enabled else Vector2.ZERO)
