// Blood splash at the hit point (Dec 7, HitFX): like hit_fx.gdshader but alpha-blended, since dark red can't be
// drawn additively. Drawn on top for its few frames so it reads even inside the body.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, depth_test_disabled, cull_disabled, shadows_disabled, specular_disabled;

uniform sampler2D tex : source_color, filter_nearest;
instance uniform vec4 tint = vec4(1.0);

void fragment() {
	vec4 t = texture(tex, UV);
	ALBEDO = t.rgb * tint.rgb;
	ALPHA = t.a * tint.a;
}
