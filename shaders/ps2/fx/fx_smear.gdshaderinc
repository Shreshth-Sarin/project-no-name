// Horizontal smear: blends in the pixel to the left, like a soft analog signal.
group_uniforms smear;
uniform bool smear_enabled = true;
uniform float smear_px : hint_range(0.0, 8.0, 0.5) = 2.0;       // low-res pixels to the left
uniform float smear_mix : hint_range(0.0, 1.0, 0.01) = 0.22;
group_uniforms;

vec3 fx_smear(vec3 c, sampler2D tex, vec2 uv, vec2 res) {
	if (!smear_enabled) return c;
	return mix(c, texture(tex, uv - vec2(smear_px / res.x, 0.0)).rgb, smear_mix);
}
