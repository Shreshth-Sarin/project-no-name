class_name ShaderTuner
extends PanelContainer
## In-game tuning panel for the PS2 look (F1 = debug_toggle). The prototype's pause menu doubled as a tuning panel;
## this is the same idea for the render, and it works on a phone where there is no Inspector.
## The sliders are built from the post shader's own uniforms (their hint_range and groups), so a new uniform or a new
## fx_*.gdshaderinc shows up here with no code change.
## "Save to material" writes the values into res://shaders/ps2/ps2_post_material.tres (only when run from the editor).
##
## Place it under the HUD CanvasLayer in main.tscn and point "View" at the PS2View node.

@export var view: PS2View

## Uniforms that gameplay code drives every frame: shown nowhere, never saved from here.
## Set by code every frame (PS2View FX, PlanarMirror's full-res composite, Dec 16): no slider, never saved.
const RUNTIME_UNIFORMS := ["glitch_amount", "blur_amount", "tint_color", "mirror_on", "mirror_tex", "mirror_inv_vp",
		"mirror_cam", "mirror_center", "mirror_right", "mirror_up", "mirror_size"]

var _box: VBoxContainer


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	visible = false
	set_anchors_preset(Control.PRESET_RIGHT_WIDE)
	custom_minimum_size.x = 380
	offset_left = -380
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	add_child(scroll)
	_box = VBoxContainer.new()
	_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_box)
	_build()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("debug_toggle"):
		visible = not visible
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE if visible else Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


func _build() -> void:
	if view == null or view.post_material == null:
		_label("ShaderTuner: set 'View' to the PS2View node.", true)
		return
	var mat := view.post_material
	var rid := mat.shader.get_rid()
	_label("PS2 RENDER  ·  F1 to close", true)
	_check("ps2_enabled", view.ps2_enabled, func(v): view.ps2_enabled = v)
	_check("integer_scale", view.integer_scale, func(v): view.integer_scale = v)
	_slider("target_height", view.target_height, 90, 720, 1, func(v): view.target_height = int(v))
	_slider("snap_grid x", view.snap_grid.x, 0, 640, 1, func(v): view.snap_grid = Vector2(v, view.snap_grid.y))
	_slider("snap_grid y", view.snap_grid.y, 0, 360, 1, func(v): view.snap_grid = Vector2(view.snap_grid.x, v))
	for u in mat.shader.get_shader_uniform_list(true):
		var uname: String = u.name
		if u.usage & PROPERTY_USAGE_GROUP:
			_label(uname.replace("_", " ").to_upper(), true)
			continue
		if uname in RUNTIME_UNIFORMS:
			continue
		var value: Variant = mat.get_shader_parameter(uname)
		if value == null:
			value = RenderingServer.shader_get_parameter_default(rid, uname)
		var setter := func(v): mat.set_shader_parameter(uname, v)
		match u.type:
			TYPE_BOOL:
				_check(uname, value == true, setter)
			TYPE_FLOAT:
				var r: PackedStringArray = String(u.hint_string).split(",")
				if u.hint == PROPERTY_HINT_RANGE and r.size() >= 2:
					var lo := r[0].to_float()
					_slider(uname, float(value) if value != null else lo, lo, r[1].to_float(), r[2].to_float() if r.size() > 2 else 0.01, setter)
			TYPE_COLOR:
				_color(uname, value, setter)
	var save := Button.new()
	save.text = "Save to material" if OS.has_feature("editor") else "Save (editor runs only)"
	save.disabled = not OS.has_feature("editor")
	save.pressed.connect(_save)
	_box.add_child(save)


func _save() -> void:
	var mat := view.post_material
	for n in RUNTIME_UNIFORMS:          # don't bake a running glitch / tint into the file
		mat.set_shader_parameter(n, null)
	var err := ResourceSaver.save(mat)
	print("ShaderTuner: saved %s (%s)" % [mat.resource_path, error_string(err)])


func _label(text: String, header := false) -> void:
	var l := Label.new()
	l.text = text
	if header:
		l.add_theme_color_override("font_color", Color("#ffe14d"))
	_box.add_child(l)


func _check(key: String, value: bool, on_change: Callable) -> void:
	var c := CheckBox.new()
	c.text = key
	c.button_pressed = value
	c.toggled.connect(on_change)
	_box.add_child(c)


func _slider(key: String, value: float, lo: float, hi: float, step: float, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.custom_minimum_size.x = 170
	l.clip_text = true
	var s := HSlider.new()
	s.min_value = lo
	s.max_value = hi
	s.step = step
	s.value = value
	s.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var show_value := func(v: float): l.text = "%s  %s" % [key, str(snappedf(v, step))]
	show_value.call(value)
	s.value_changed.connect(func(v: float):
		show_value.call(v)
		on_change.call(v))
	row.add_child(l)
	row.add_child(s)
	_box.add_child(row)


func _color(key: String, value: Variant, on_change: Callable) -> void:
	var row := HBoxContainer.new()
	var l := Label.new()
	l.text = key
	l.custom_minimum_size.x = 170
	var p := ColorPickerButton.new()
	p.edit_alpha = false
	p.color = value if value is Color else Color(value.x, value.y, value.z) if value is Vector3 else Color.BLACK
	p.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	p.color_changed.connect(on_change)
	row.add_child(l)
	row.add_child(p)
	_box.add_child(row)
