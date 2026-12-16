// PS2 surface: textured, Lambert-lit (no specular, like the prototype's MeshLambertMaterial), with vertex snapping.
// The import plugin (addons/nn_import) switches every imported material to this, copying the texture, colour and
// emission over. Shared by ps2_surface.gdshader (one-sided) and ps2_surface_double.gdshader (cloth pile).
//
// Vertex snapping (game.js psxPatch): clip-space x/y snapped to a coarse grid = the PS1/PS2 wobble.
// The grid is one global for every material: Project Settings → Shader Globals → ps2_snap_grid (vec2).
// PS2View sets it at runtime from its "Snap Grid" property. (0, 0) = snapping off.

global uniform vec2 ps2_snap_grid;

uniform vec4 albedo_color : source_color = vec4(1.0);
// PS2_SMOOTH (defined by ps2_surface_smooth.gdshader): bilinear texture filtering for assets with lighting baked
// into a painted atlas (bosses, Dec 6). Everything else keeps hard pixels.
#ifdef PS2_SMOOTH
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable, hint_default_white;
#else
uniform sampler2D albedo_tex : source_color, filter_nearest_mipmap, repeat_enable, hint_default_white;
#endif
uniform bool use_vertex_color = false;
uniform float snap_amount : hint_range(0.0, 1.0, 0.05) = 1.0;   // per material: 0 = never wobbles
uniform float self_lit : hint_range(0.0, 1.0, 0.05) = 0.0;      // share of the texture colour that glows by itself (baked-light assets in dark scenes)

// Per mesh instance, set by code (PlayerBody): 1 = first-person arm ("viewmodel"). No vertex snapping (the
// prototype never snapped its arms) and depth squeezed against the near plane, so the arms always draw in front of
// the world and never clip into walls or enemies. The prototype got the same result with a second camera.
// Dec 14: only the *_vm shader variants (PS2_VIEWMODEL) have the instance uniform. An instance uniform reserves a
// slot in Godot's shader-instance buffer for EVERY mesh using the shader, and a level has thousands of meshes: the
// buffer ran out ("Too many instances using shader instance variables") and every new mesh printed errors. The
// player's body and held items switch to the _vm variants (scripts/render/ps2_vm.gd); the world never pays for it.
#ifdef PS2_VIEWMODEL
instance uniform float ps2_viewmodel = 0.0;
#else
const float ps2_viewmodel = 0.0;
#endif
const float VIEWMODEL_DEPTH = 0.02;   // share of the depth range the arms use, right at the near plane
const float VIEWMODEL_FOV = 72.0;     // degrees: the prototype's arm camera (armCam), whatever the world FOV is

group_uniforms emission;
uniform vec3 emission_color : source_color = vec3(0.0);
uniform float emission_energy : hint_range(0.0, 16.0, 0.05) = 1.0;
uniform sampler2D emission_tex : source_color, filter_nearest_mipmap, repeat_enable, hint_default_white;
group_uniforms;

void vertex() {
	// POSITION must be written on every path once a shader writes it, so compute both and mix.
	vec4 view = MODELVIEW_MATRIX * vec4(VERTEX, 1.0);
	vec4 q = PROJECTION_MATRIX * view;
	vec4 s = q;
	if (ps2_snap_grid.x > 0.0 && ps2_snap_grid.y > 0.0)
		s.xy = floor(q.xy / q.w * ps2_snap_grid + 0.5) / ps2_snap_grid * q.w;
	vec4 p = mix(q, s, snap_amount);
	if (ps2_viewmodel > 0.5) {
		// Arms: own FOV (like the prototype's arm camera), no snapping, and depth pulled against the near plane
		// (Godot 4 uses reversed Z: near plane = depth 1) so they always draw in front of the world.
		// Keep the signs: the renderer can bake a y flip into the projection (render targets).
		mat4 proj = PROJECTION_MATRIX;
		float f = 1.0 / tan(radians(VIEWMODEL_FOV) * 0.5);
		proj[0][0] *= f / abs(proj[1][1]);
		proj[1][1] = f * sign(proj[1][1]);
		p = proj * view;
		p.z = p.w - (p.w - p.z) * VIEWMODEL_DEPTH;
	}
	POSITION = p;
}

void fragment() {
	vec4 a = texture(albedo_tex, UV) * albedo_color;
	if (use_vertex_color) a *= COLOR;
	ALBEDO = a.rgb;
	EMISSION = emission_color * texture(emission_tex, UV).rgb * emission_energy + a.rgb * self_lit;
}
