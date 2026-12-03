// Box blur (5×5 taps). Event FX: the Shot stim and finishers. blur_amount is driven at runtime by PS2View.fx_blur().
group_uniforms blur;
uniform float blur_amount : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float blur_step_px : hint_range(0.5, 6.0, 0.5) = 2.0;   // tap spacing in low-res pixels
group_uniforms;

vec3 fx_blur(vec3 c, sampler2D tex, vec2 uv, vec2 res) {
	if (blur_amount <= 0.0) return c;
	vec3 b = vec3(0.0);
	for (int i = -2; i <= 2; i++)
		for (int j = -2; j <= 2; j++)
			b += texture(tex, uv + vec2(float(i), float(j)) * blur_step_px / res).rgb;
	return mix(c, b / 25.0, blur_amount);
}
