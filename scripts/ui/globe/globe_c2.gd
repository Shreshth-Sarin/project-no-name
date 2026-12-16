extends Node3D
## NO NAME - world map globe (version C2) controller.
## Put this on a Node3D, add the imported NN_ui_globe_c2.glb scene as its child (or call attach(root) with a runtime-loaded one).
## - Drag (mouse / touch) spins the globe with inertia.
## - Clouds sit on their own pivot that follows the spin through a spring, so they trail behind, overshoot and settle; each cloud
##   stretches along its velocity while it moves fast.
## - Water gets the spin speed / axis and a lagging "slosh" so its waves grow and pile up while you spin, then calm down.
## - select_country(id) aims a spotlight at the country and dims the sun; set_progress(id, p) drives the crew takeover (0..7).
## Every number below is a starting point for feel tuning.

const NAME := "NN_ui_globe_c2"
const SUN_DIR := Vector3(-0.62, 0.62, 0.48)          # world, towards the sun (camera looks -Z)

@export var tex_dir := "res://art/ui/globe_c2/"
@export var manifest_path := "res://art/ui/NN_ui_globe_c2.json"
@export var drag_sensitivity := 0.006                # radians per pixel
@export var inertia_damping := 1.6                   # 1/s: how fast a flick dies out
@export var max_spin := 4.0                          # rad/s
@export var cloud_stiffness := 14.0                  # spring pulling the clouds after the globe
@export var cloud_damping := 4.2                     # < 2*sqrt(stiffness) = a little overshoot
@export var cloud_stretch := 0.22                    # max extra length while moving fast
@export var slosh_amount := 0.0035                   # max tide offset (globe radius = 1)
@export var slosh_stiffness := 9.0
@export var slosh_damping := 3.0

var root: Node3D
var spin: Node3D
var cloud_pivot: Node3D
var clouds: Array[Node3D] = []
var water_mat: ShaderMaterial
var atmo_mat: ShaderMaterial
var country_mats := {}
var country_meshes := {}                             # country id -> its voxel MeshInstance3D (region takeover space)
var sun: DirectionalLight3D
var spot: SpotLight3D
var manifest := {}
var _pin_mat: StandardMaterial3D
var _overlays := {}                                  # country id -> Node3D (outline curtain + optional lock hologram)
var _locks := {}                                     # country id -> Node3D (the hologram, bobs)
var _overlay_mats: Array[StandardMaterial3D] = []
var _lock_tex: ImageTexture
var _t := 0.0

var omega := Vector3.ZERO                            # globe angular velocity (world, rad/s)
var cloud_omega := Vector3.ZERO
var slosh := Vector3.ZERO
var slosh_vel := Vector3.ZERO
var dragging := false
var last_drag_time := 0.0
var _sun_energy := 1.0
var input_enabled := true                            # off during the dive / country view
var auto_spin := Vector3.ZERO                        # idle drift (title screen); the globe eases back to it after a flick
var _turn_tween: Tween


func attach(globe_root: Node3D) -> void:
	root = globe_root
	spin = root.find_child(NAME + "_spin", true, false)
	cloud_pivot = root.find_child(NAME + "_cloud_pivot", true, false)
	if FileAccess.file_exists(manifest_path):
		manifest = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	var atlas := _tex("NN_ui_globe_c2_atlas.png")
	var atlas_e := _tex("NN_ui_globe_c2_atlas_emit.png")
	var voxel_shader: Shader = load("res://art/ui/NN_ui_globe_voxel.gdshader")
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var m := mi as MeshInstance3D
		var n := String(m.name)
		if n.ends_with("_water"):
			water_mat = ShaderMaterial.new()
			water_mat.shader = load("res://art/ui/NN_ui_globe_water.gdshader")
			water_mat.set_shader_parameter("water_tex", _tex("NN_ui_globe_c2_water.png"))
			water_mat.set_shader_parameter("water_emit", _tex("NN_ui_globe_c2_water_emit.png"))
			m.material_override = water_mat
		elif n.ends_with("_atmosphere"):
			atmo_mat = ShaderMaterial.new()
			atmo_mat.shader = load("res://art/ui/NN_ui_globe_atmo.gdshader")
			m.material_override = atmo_mat
			m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		elif n.ends_with("_core") or "_pin_" in n:
			continue
		else:
			var sm := ShaderMaterial.new()
			sm.shader = voxel_shader
			sm.set_shader_parameter("atlas", atlas)
			sm.set_shader_parameter("atlas_emit", atlas_e)
			sm.set_shader_parameter("sun_dir", SUN_DIR)
			var is_cloud := "_cloud_" in n
			sm.set_shader_parameter("night_lights", not is_cloud and not n.ends_with("_seabed"))
			if "_country_" in n:
				var cid := n.substr(n.find("_country_") + 9)
				var info: Dictionary = manifest.get("countries", {}).get(cid, {})
				sm.set_shader_parameter("takeover", info.get("takeover", false))
				sm.set_shader_parameter("locked", 0.0 if info.get("state", "") == "playable" else 1.0)
				country_mats[cid] = sm
				country_meshes[cid] = m
			m.material_override = sm
			if is_cloud:
				clouds.append(m)
				m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	for p in root.find_children(NAME + "_pin_*", "MeshInstance3D", true, false):
		(p as Node3D).visible = false                                   # pin prototypes: instance them at PIN_* markers
	for c in clouds:
		c.set_meta("rest_basis", c.basis)
	spot = SpotLight3D.new()
	spot.light_energy = 0.0
	spot.spot_range = 3.0
	spot.spot_attenuation = 0.6
	spot.light_color = Color(1.0, 0.95, 0.85)
	spot.shadow_enabled = true
	add_child(spot)


func set_sun(light: DirectionalLight3D) -> void:
	sun = light
	_sun_energy = light.light_energy


func set_vertex_color_srgb(on: bool) -> void:
	for mi in root.find_children("*", "MeshInstance3D", true, false):
		var sm := (mi as MeshInstance3D).material_override as ShaderMaterial
		if sm and sm.shader and sm.shader.resource_path.ends_with("voxel.gdshader"):
			sm.set_shader_parameter("vertex_color_srgb", on)


func face(lon_deg: float, lat_deg: float) -> void:
	# turn the globe (and clouds) so lon/lat faces the camera, north up
	var b := Basis(Vector3.RIGHT, deg_to_rad(lat_deg)) * Basis(Vector3.UP, deg_to_rad(-lon_deg))
	spin.basis = b
	cloud_pivot.basis = b
	omega = Vector3.ZERO
	cloud_omega = Vector3.ZERO


## Smoothly turn the globe so lon/lat faces the camera (north up). The clouds follow through their spring, so they
## trail and settle on their own. Returns the tween (await .finished).
func turn_to(lon_deg: float, lat_deg: float, dur := 1.1) -> Tween:
	omega = Vector3.ZERO
	var q0 := spin.basis.get_rotation_quaternion()
	var q1 := (Basis(Vector3.RIGHT, deg_to_rad(lat_deg)) * Basis(Vector3.UP, deg_to_rad(-lon_deg))).get_rotation_quaternion()
	if _turn_tween: _turn_tween.kill()
	_turn_target = q1
	_turn_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_turn_tween.tween_method(func(t: float): spin.basis = Basis(q0.slerp(q1, t)), 0.0, 1.0, dur)
	return _turn_tween


var _turn_target := Quaternion.IDENTITY


## End a running turn_to() at its target now (a long frame can leave the last step for later).
func finish_turn() -> void:
	if _turn_tween and _turn_tween.is_running():
		_turn_tween.kill()
		spin.basis = Basis(_turn_target)
		omega = Vector3.ZERO


## Screen point -> [lon, lat] on the globe (spin space), or [] when the ray misses the globe.
func screen_to_lonlat(cam: Camera3D, screen: Vector2, radius := 1.03) -> Array:
	var o := cam.project_ray_origin(screen) - spin.global_position
	var d := cam.project_ray_normal(screen)
	var b := o.dot(d)
	var c := o.dot(o) - radius * radius
	var disc := b * b - c
	if disc < 0.0:
		return []
	var t := -b - sqrt(disc)
	if t < 0.0:
		return []
	var p := (spin.global_basis.inverse() * (o + d * t)).normalized()
	return [rad_to_deg(atan2(p.x, p.z)), rad_to_deg(asin(clampf(p.y, -1.0, 1.0)))]


## Country id under lon/lat (manifest outlines; Japan is drawn 1.6x and so is its outline), or "".
func country_at(lon: float, lat: float) -> String:
	for cid in manifest.get("countries", {}):
		var poly: Array = manifest.countries[cid].outline_lonlat
		var inside := false
		var n := poly.size()
		for i in n:
			var a: Array = poly[i]
			var b: Array = poly[(i + 1) % n]
			if (float(a[1]) > lat) != (float(b[1]) > lat) and lon < (float(b[0]) - float(a[0])) * (lat - float(a[1])) / (float(b[1]) - float(a[1]) + 1e-9) + float(a[0]):
				inside = not inside
		if inside:
			return cid
	return ""


func set_highlight(cid: String, amount: float) -> void:
	for k in country_mats:
		(country_mats[k] as ShaderMaterial).set_shader_parameter("highlight", amount if k == cid else 0.0)


## A pin mesh (level / boss / endless / spar / locked / done) standing on a PIN_* marker, icon facing north.
func make_pin(kind: String, marker_name: String, lonlat := Vector2.INF) -> Node3D:
	## lonlat (degrees) overrides the baked PIN_ marker, so pins can move without a Blender rebuild
	var proto: MeshInstance3D = root.find_child(NAME + "_pin_" + kind, true, false)
	var mk: Node3D = root.find_child(marker_name, true, false)
	if proto == null or (mk == null and lonlat == Vector2.INF):
		return null
	var pos: Vector3 = mk.position if mk else Vector3.ZERO
	if lonlat != Vector2.INF:
		pos = lonlat_dir(lonlat.x, lonlat.y) * (mk.position.length() if mk else 1.06)
	var p := proto.duplicate() as MeshInstance3D
	p.visible = true
	p.material_override = null
	if _pin_mat == null:
		_pin_mat = StandardMaterial3D.new()
		_pin_mat.albedo_texture = _tex("NN_ui_globe_ui.png")             # the pins' UVs point into the shared UI atlas
		_pin_mat.emission_enabled = true
		_pin_mat.emission_texture = _tex("NN_ui_globe_ui_emit.png")
		_pin_mat.emission_energy_multiplier = 1.2
		_pin_mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST_WITH_MIPMAPS
	p.material_override = _pin_mat
	spin.add_child(p)
	var n := pos.normalized()                                       # markers are children of spin: local = spin space
	var north := (Vector3.UP - n * n.dot(Vector3.UP)).normalized()
	var z := -north                                                 # the pin icon's "up" is its local -Z
	p.basis = Basis(n.cross(z).normalized(), n, z)
	p.position = pos
	return p


func flick(pixels_per_sec: Vector2) -> void:
	# what a drag release does: screen velocity -> angular velocity (camera looks -Z, so a sideways drag spins about Y)
	var w := Vector3(pixels_per_sec.y, pixels_per_sec.x, 0.0) * drag_sensitivity
	omega = w.limit_length(max_spin)


func set_progress(cid: String, p: float) -> void:
	if country_mats.has(cid):
		(country_mats[cid] as ShaderMaterial).set_shader_parameter("progress", p)


## Region takeover (Dec 15): one region per level city (lon/lat degrees, up to 8). Replaces the baked claim-time
## takeover for this country; set_region_claims() then says how much of each region is yours (0..1).
func set_regions(cid: String, lonlats: Array) -> void:
	if not country_mats.has(cid):
		return
	var mesh_xf := _spin_to_mesh(country_meshes[cid])
	var dirs := PackedVector3Array()
	for ll in lonlats:
		dirs.append((mesh_xf.basis * lonlat_dir(float(ll.x), float(ll.y))).normalized())
	while dirs.size() < 8:
		dirs.append(Vector3.UP)
	var sm := country_mats[cid] as ShaderMaterial
	sm.set_shader_parameter("takeover", true)
	sm.set_shader_parameter("region_dir", dirs)
	sm.set_shader_parameter("region_count", mini(lonlats.size(), 8))
	if sm.get_shader_parameter("region_claim") == null:
		set_region_claims(cid, [])


func set_region_claims(cid: String, claims: Array) -> void:
	if not country_mats.has(cid):
		return
	var c := PackedFloat32Array()
	for i in 8:
		c.append(float(claims[i]) if i < claims.size() else 0.0)
	(country_mats[cid] as ShaderMaterial).set_shader_parameter("region_claim", c)


## spin space -> the mesh's local space (the country meshes sit under spin, normally with no transform of their own)
func _spin_to_mesh(m: Node3D) -> Transform3D:
	var t := Transform3D.IDENTITY
	var n: Node = m
	while n != null and n != spin:
		if n is Node3D:
			t = (n as Node3D).transform * t
		n = n.get_parent()
	return t.affine_inverse()


func select_country(cid: String, on := true) -> void:
	var tw := create_tween().set_parallel()
	if not on or cid == "":
		tw.tween_property(spot, "light_energy", 0.0, 0.4)
		if sun: tw.tween_property(sun, "light_energy", _sun_energy, 0.4)
		if atmo_mat: tw.tween_method(func(v): atmo_mat.set_shader_parameter("strength", v), 0.0, 0.7, 0.4)
		for k in country_mats: (country_mats[k] as ShaderMaterial).set_shader_parameter("highlight", 0.0)
		return
	var sp: Node3D = root.find_child("SPOT_" + cid, true, false)
	var lk: Node3D = root.find_child("LOOK_" + cid, true, false)
	if sp == null or lk == null:
		push_warning("globe: no SPOT_/LOOK_ marker for " + cid)
		return
	spot.global_position = sp.global_position
	spot.look_at(lk.global_position, Vector3.UP)
	var ang: float = manifest.get("countries", {}).get(cid, {}).get("spot", {}).get("angle_deg", 40.0)
	spot.spot_angle = ang * 0.5                                         # Godot wants the half angle
	tw.tween_property(spot, "light_energy", 3.5, 0.5)
	if sun: tw.tween_property(sun, "light_energy", _sun_energy * 0.5, 0.5)
	if atmo_mat: tw.tween_method(func(v): atmo_mat.set_shader_parameter("strength", v), 0.7, 0.0, 0.5)
	if country_mats.has(cid): (country_mats[cid] as ShaderMaterial).set_shader_parameter("highlight", 1.0)


func _unhandled_input(event: InputEvent) -> void:
	if not input_enabled:
		dragging = false
		return
	# touch arrives as emulated mouse events (project default), so only the mouse path is needed
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		dragging = event.pressed
	elif event is InputEventMouseMotion and dragging:
		var rel: Vector2 = event.relative
		var dt: float = maxf(get_process_delta_time(), 1.0 / 120.0)
		var w := Vector3(rel.y, rel.x, 0.0) * drag_sensitivity / dt
		omega = omega.lerp(w.limit_length(max_spin), 0.6)               # finger owns the globe while dragging


func _process(delta: float) -> void:
	if spin == null:
		return
	delta = minf(delta, 1.0 / 20.0)
	_animate_overlays(delta)
	if not dragging and (_turn_tween == null or not _turn_tween.is_running()):
		omega = auto_spin + (omega - auto_spin) * exp(-inertia_damping * delta)
	if omega.length() > 1e-5:
		spin.global_rotate(omega.normalized(), omega.length() * delta)
	_update_clouds(delta)
	_update_water(delta)


func _update_clouds(delta: float) -> void:
	if cloud_pivot == null:
		return
	# spring on orientation: torque towards the globe's orientation, damped -> clouds trail behind and overshoot a little
	var q_err := (spin.global_basis.get_rotation_quaternion() * cloud_pivot.global_basis.get_rotation_quaternion().inverse()).normalized()
	if q_err.w < 0.0:
		q_err = -q_err
	var ang := 2.0 * acos(clampf(q_err.w, -1.0, 1.0))
	var axis := Vector3(q_err.x, q_err.y, q_err.z)
	var err := axis.normalized() * ang if axis.length() > 1e-6 else Vector3.ZERO
	cloud_omega += (err * cloud_stiffness - cloud_omega * cloud_damping) * delta
	if cloud_omega.length() > 1e-6:
		cloud_pivot.global_rotate(cloud_omega.normalized(), cloud_omega.length() * delta)
	# stretch each cloud along its own velocity
	var inv := cloud_pivot.global_basis.inverse()
	for c in clouds:
		var rest: Basis = c.get_meta("rest_basis")
		var vel := cloud_omega.cross(c.global_position)                 # world velocity of the cloud
		var speed := vel.length()
		var s := 1.0 + cloud_stretch * clampf(speed / 2.5, 0.0, 1.0)
		if speed < 1e-4:
			c.basis = rest
			continue
		var v := (inv * vel).normalized()                                # in the pivot's space (= the cloud's parent)
		var k := 1.0 / sqrt(s)
		var e := s - k                                                   # length s along v, 1/sqrt(s) across (volume kept)
		var M := Basis(Vector3(k, 0, 0) + v * (v.x * e), Vector3(0, k, 0) + v * (v.y * e), Vector3(0, 0, k) + v * (v.z * e))
		c.basis = M * rest


func _update_water(delta: float) -> void:
	if water_mat == null:
		return
	var inv := spin.global_basis.inverse()
	var speed := omega.length()
	water_mat.set_shader_parameter("spin_speed", speed)
	water_mat.set_shader_parameter("spin_axis", (inv * omega).normalized() if speed > 1e-4 else Vector3.UP)
	# tide: the water piles up on the side the spin is dragging away from, lags in and settles with a wobble
	var cam := get_viewport().get_camera_3d()
	var fwd := -cam.global_basis.z if cam else Vector3.FORWARD
	var side := omega.cross(fwd)
	var target := side.normalized() * slosh_amount * clampf(speed / 3.0, 0.0, 1.0) if side.length() > 1e-5 else Vector3.ZERO
	slosh_vel += ((target - slosh) * slosh_stiffness - slosh_vel * slosh_damping) * delta
	slosh += slosh_vel * delta
	water_mat.set_shader_parameter("slosh", inv * slosh)


# ───────────── country overlays: glowing border + hologram lock ─────────────

const OUTLINE_R := 1.052        ## border sits just above the playable countries' voxels (capped at 4 voxels = 1.05)
const OUTLINE_H := 0.03         ## height of the light curtain rising from the border

## Outline every game country; access: "open" (cyan), "locked" (amber + lock), "soon" (violet + lock).
func set_country_overlay(cid: String, access: String, label := "") -> void:
	if _overlays.has(cid) and is_instance_valid(_overlays[cid]):
		_overlays[cid].queue_free()
	_locks.erase(cid)
	var info: Dictionary = manifest.get("countries", {}).get(cid, {})
	if info.is_empty():
		return
	var col := Color("#4cc9f0") if access == "open" else (Color("#ffb000") if access == "locked" else Color("#a78bfa"))
	var node := Node3D.new()
	node.name = "Overlay_" + cid
	spin.add_child(node)
	node.add_child(_outline_mesh(info.outline_lonlat, col))
	if access != "open":
		var lk := _lock_holo(info, col, label)
		node.add_child(lk)
		_locks[cid] = lk
	_overlays[cid] = node


var _locks_on := true
var _locks_except := ""


func set_locks_visible(on: bool, except := "") -> void:
	_locks_on = on
	_locks_except = except
	for cid in _locks:
		(_locks[cid] as Node3D).visible = on and cid != except


static func lonlat_dir(lon: float, lat: float) -> Vector3:
	var lo := deg_to_rad(lon)
	var la := deg_to_rad(lat)
	return Vector3(cos(la) * sin(lo), sin(la), cos(la) * cos(lo))


func _additive(col: Color, energy: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(col.r * energy, col.g * energy, col.b * energy, 1.0)
	m.set_meta("base", m.albedo_color)
	_overlay_mats.append(m)
	return m


func _outline_mesh(poly: Array, col: Color) -> MeshInstance3D:
	# sample the outline every ~0.8 deg so it follows the sphere, then build a curtain (bright at the bottom, fading
	# upwards) and a flat bright ribbon on the ground line
	var pts: Array[Vector3] = []
	var n := poly.size()
	for i in n:
		var a: Array = poly[i]
		var b: Array = poly[(i + 1) % n]
		var steps := maxi(1, ceili(Vector2(float(b[0]) - float(a[0]), float(b[1]) - float(a[1])).length() / 0.8))
		for k in steps:
			var t := float(k) / steps
			pts.append(lonlat_dir(lerpf(float(a[0]), float(b[0]), t), lerpf(float(a[1]), float(b[1]), t)))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var m := pts.size()
	for i in m:
		var p0 := pts[i]
		var p1 := pts[(i + 1) % m]
		var b0 := p0 * OUTLINE_R
		var b1 := p1 * OUTLINE_R
		var t0 := p0 * (OUTLINE_R + OUTLINE_H)
		var t1 := p1 * (OUTLINE_R + OUTLINE_H)
		var lo := Color(1, 1, 1, 0.85)
		var hi := Color(1, 1, 1, 0.0)
		for v in [[b0, lo], [b1, lo], [t1, hi], [b0, lo], [t1, hi], [t0, hi]]:
			st.set_color(v[1])
			st.add_vertex(v[0])
		var side := (p1 - p0).cross(p0).normalized() * 0.0035     # ground ribbon, both sides of the line
		var r0 := p0 * (OUTLINE_R + 0.0008)
		var r1 := p1 * (OUTLINE_R + 0.0008)
		var full := Color(1, 1, 1, 1)
		for v in [r0 - side, r1 - side, r1 + side, r0 - side, r1 + side, r0 + side]:
			st.set_color(full)
			st.add_vertex(v)
	var mi := MeshInstance3D.new()
	mi.name = "Outline"
	mi.mesh = st.commit()
	mi.material_override = _additive(col, 1.6)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


func _lock_holo(info: Dictionary, col: Color, label: String) -> Node3D:
	var c: Array = info.center_lonlat
	var dir := lonlat_dir(float(c[0]), float(c[1]))
	var poly: Array = info.outline_lonlat
	var lons := poly.map(func(pt): return float(pt[0]))
	var lats := poly.map(func(pt): return float(pt[1]))
	var ext: float = maxf(lons.max() - lons.min(), lats.max() - lats.min())
	var size := clampf(ext * 0.0035, 0.1, 0.13)
	var h := 0.2 + size
	var holo := Node3D.new()
	holo.name = "Lock"
	holo.basis = Basis(Quaternion(Vector3.UP, dir))                  # local +Y = straight up out of the country
	holo.position = dir * OUTLINE_R
	# projection beam from the ground to the icon
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = size * 0.08
	cyl.bottom_radius = size * 0.25
	cyl.height = h
	cyl.radial_segments = 16
	cyl.cap_top = false
	cyl.cap_bottom = false
	beam.mesh = cyl
	beam.position = Vector3(0, h * 0.5, 0)
	var bm := _additive(col, 0.35)
	bm.vertex_color_use_as_albedo = false
	beam.material_override = bm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo.add_child(beam)
	# the padlock itself (billboard)
	var icon := MeshInstance3D.new()
	icon.name = "Icon"
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	icon.mesh = q
	var im := _additive(col, 2.2)
	im.vertex_color_use_as_albedo = false
	im.albedo_texture = _lock_texture()
	im.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	im.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.material_override = im
	icon.position = Vector3(0, h + size * 0.5, 0)
	icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo.add_child(icon)
	if label != "":
		var lb := Label3D.new()
		lb.text = label
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.font_size = 44
		lb.outline_size = 10
		lb.pixel_size = 0.00055
		lb.modulate = Color(col.r * 1.3, col.g * 1.3, col.b * 1.3)
		lb.outline_modulate = Color(0, 0, 0, 0.8)
		lb.position = icon.position                    # same anchor as the padlock ...
		lb.offset = Vector2(0, -(size * 0.62) / lb.pixel_size)   # ... pushed below it in screen space, so the tilt never overlaps them
		lb.no_depth_test = true
		lb.render_priority = 2
		lb.name = "Label"
		holo.add_child(lb)
	holo.set_meta("icon_y", icon.position.y)
	return holo


## Crown hologram for a country's finale pin (Dec 15): same beam + floating billboard as the country locks, sized for
## the country view. state: "locked" (dim gold, label says what is left), "open" (bright gold), "taken" (crew red).
## pin: the pin node it floats above (parented to it, so it follows the pin's pop-in scale).
func make_crown(pin: Node3D, state: String, label := "") -> Node3D:
	var col := Color("#ffd166")
	var energy := 2.4
	if state == "locked":
		energy = 1.1
	elif state == "taken":
		col = Color("#ff2d55")
	var mi := pin as MeshInstance3D
	var top := 0.03
	if mi and mi.mesh:
		var ab: AABB = mi.mesh.get_aabb()
		top = ab.position.y + ab.size.y
	var size := 0.04
	var h := 0.075
	var holo := Node3D.new()
	holo.name = "Crown"
	var beam := MeshInstance3D.new()
	var cyl := CylinderMesh.new()
	cyl.top_radius = size * 0.1
	cyl.bottom_radius = size * 0.3
	cyl.height = h
	cyl.radial_segments = 12
	cyl.cap_top = false
	cyl.cap_bottom = false
	beam.mesh = cyl
	beam.position = Vector3(0, top + h * 0.5, 0)
	var bm := _additive(col, 0.35)
	_overlay_mats.erase(bm)                              # crowns come and go with the country view: pulsed below instead
	bm.vertex_color_use_as_albedo = false
	beam.material_override = bm
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo.add_child(beam)
	var icon := MeshInstance3D.new()
	icon.name = "Icon"
	var q := QuadMesh.new()
	q.size = Vector2(size, size)
	icon.mesh = q
	var im := _additive(col, energy)
	_overlay_mats.erase(im)
	im.vertex_color_use_as_albedo = false
	im.albedo_texture = _crown_texture()
	im.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	im.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	icon.material_override = im
	icon.position = Vector3(0, top + h + size * 0.5, 0)
	icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	holo.add_child(icon)
	if label != "":
		var lb := Label3D.new()
		lb.name = "Label"
		lb.text = label
		lb.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lb.font_size = 40
		lb.outline_size = 10
		lb.pixel_size = 0.00026
		lb.modulate = Color(col.r * 1.3, col.g * 1.3, col.b * 1.3)
		lb.outline_modulate = Color(0, 0, 0, 0.85)
		lb.position = icon.position
		lb.offset = Vector2(0, (size * 0.75) / lb.pixel_size)      # above the crown
		lb.no_depth_test = true
		lb.render_priority = 2
		holo.add_child(lb)
	holo.set_meta("icon_y", icon.position.y)
	holo.set_meta("mats", [bm, im])
	holo.set_meta("pulse", state == "open")
	pin.add_child(holo)
	_crowns.append(holo)
	return holo


var _crowns: Array[Node3D] = []
var _crown_tex: ImageTexture


func _crown_texture() -> ImageTexture:
	if _crown_tex:
		return _crown_tex
	var s := 128
	var img := Image.create(s, s, true, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	var tips := [[22.0, 40.0], [43.0, 30.0], [64.0, 20.0], [85.0, 30.0], [106.0, 40.0]]
	for y in s:
		for x in s:
			var fx := float(x)
			var fy := float(y)
			var band := x >= 20 and x <= 108 and y >= 92 and y <= 110
			var body := false
			if x >= 20 and x <= 108 and y >= 40 and y < 92:
				var top := 92.0                                 # zig-zag top edge through the five tips
				for i in 4:
					var a: Array = tips[i]
					var b: Array = tips[i + 1]
					var ax: float = a[0]
					var ay: float = a[1]
					var bx: float = b[0]
					var by: float = b[1]
					if fx >= ax and fx <= bx:
						var mid := (ax + bx) * 0.5
						var dip := 70.0
						top = lerpf(ay, dip, (fx - ax) / (mid - ax)) if fx <= mid else lerpf(dip, by, (fx - mid) / (bx - mid))
				body = fy >= top
			var jewel := false
			for t in tips:
				if Vector2(fx - float(t[0]), fy - (float(t[1]) - 6.0)).length() <= 6.5:
					jewel = true
			var gem_hole := Vector2(fx - 64.0, fy - 101.0).length() <= 5.0 or Vector2(fx - 38.0, fy - 101.0).length() <= 4.0 \
				or Vector2(fx - 90.0, fy - 101.0).length() <= 4.0
			var a2 := 0.0
			if ((band and not gem_hole) or body or jewel):
				a2 = 1.0 if y % 4 != 0 else 0.55               # scanlines, like the lock
			if band and not gem_hole and (y <= 94 or y >= 108 or x <= 22 or x >= 106):
				a2 = 1.0
			if a2 > 0.0:
				img.set_pixel(x, y, Color(1, 1, 1, a2))
	img.generate_mipmaps()
	_crown_tex = ImageTexture.create_from_image(img)
	return _crown_tex


func _lock_texture() -> ImageTexture:
	if _lock_tex:
		return _lock_tex
	var s := 128
	var img := Image.create(s, s, true, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	for y in s:
		for x in s:
			var a := 0.0
			var body := x >= 30 and x <= 98 and y >= 58 and y <= 114
			var dx := float(x) - 64.0
			var dy := float(y) - 58.0
			var r := sqrt(dx * dx + dy * dy)
			var shackle := y <= 60 and r >= 17.0 and r <= 27.0
			var hole := (sqrt(pow(x - 64.0, 2) + pow(y - 80.0, 2)) <= 7.0) or (x >= 61 and x <= 67 and y >= 80 and y <= 98)
			if (body and not hole) or shackle:
				a = 1.0 if y % 4 != 0 else 0.55               # scanlines: reads as a projection
			if body and not hole and (x <= 33 or x >= 95 or y <= 61 or y >= 111):
				a = 1.0
			if a > 0.0:
				img.set_pixel(x, y, Color(1, 1, 1, a))
	img.generate_mipmaps()
	_lock_tex = ImageTexture.create_from_image(img)
	return _lock_tex


func _animate_overlays(delta: float) -> void:
	_t += delta
	var pulse := 0.8 + 0.2 * sin(_t * 2.4)
	for m in _overlay_mats:
		var b: Color = m.get_meta("base")
		m.albedo_color = Color(b.r * pulse, b.g * pulse, b.b * pulse, b.a)
	var cam := get_viewport().get_camera_3d()
	for cid in _locks:
		var lk: Node3D = _locks[cid]
		if cam:                                     # fold the hologram away as its country turns to the far side
			var to_cam := (cam.global_position - lk.global_position).normalized()
			var k := clampf((lk.global_basis.y.normalized().dot(to_cam) - 0.15) / 0.3, 0.0, 1.0)
			lk.visible = _locks_on and cid != _locks_except and k > 0.02
			lk.scale = Vector3.ONE * maxf(k, 0.001)
		var ic := lk.get_node_or_null("Icon") as Node3D
		if ic:
			ic.position.y = float(lk.get_meta("icon_y")) + sin(_t * 1.8 + float(cid.hash() % 7)) * 0.008
			var lb := lk.get_node_or_null("Label") as Node3D
			if lb:
				lb.position.y = ic.position.y
	var live: Array[Node3D] = []
	for cr in _crowns:
		if not is_instance_valid(cr):
			continue
		live.append(cr)
		var ci := cr.get_node_or_null("Icon") as Node3D
		var dy := sin(_t * 1.8) * 0.004
		ci.position.y = float(cr.get_meta("icon_y")) + dy
		var cl := cr.get_node_or_null("Label") as Node3D
		if cl:
			cl.position.y = ci.position.y
		var k := (0.75 + 0.25 * sin(_t * 3.0)) if cr.get_meta("pulse") else 1.0
		for m in cr.get_meta("mats"):
			var b: Color = (m as StandardMaterial3D).get_meta("base")
			(m as StandardMaterial3D).albedo_color = Color(b.r * k, b.g * k, b.b * k, b.a)
	_crowns = live


func _tex(file: String) -> Texture2D:
	var p := tex_dir.path_join(file)
	if ResourceLoader.exists(p):
		return load(p)
	var img := Image.load_from_file(ProjectSettings.globalize_path(p))       # before the editor has imported it
	if img == null:
		push_warning("globe: missing texture " + p)
		return null
	img.generate_mipmaps()
	return ImageTexture.create_from_image(img)
