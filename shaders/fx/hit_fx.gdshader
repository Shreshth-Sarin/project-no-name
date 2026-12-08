// Hit / parry flashes (Dec 7, HitFX): additive, unlit, drawn over everything for their few frames so a hit star
// inside an enemy's body still reads. Colour and fade come per instance (instance uniform), so one material per
// texture serves every flash in the pool.
shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, specular_disabled;

uniform sampler2D tex : source_color, filter_nearest;
instance uniform vec4 tint = vec4(1.0);

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb * tint.rgb * tint.a * t.a;
	ALPHA = 1.0;
}
