// Contrast curve: pow(c, gamma) × gain. >1 gamma deepens shadows.
group_uniforms contrast;
uniform bool contrast_enabled = true;
uniform float contrast_gamma : hint_range(0.5, 2.0, 0.01) = 1.12;
uniform float contrast_gain : hint_range(0.5, 2.0, 0.01) = 1.06;
group_uniforms;

vec3 fx_contrast(vec3 c) {
	if (!contrast_enabled) return c;
	return pow(max(c, vec3(0.0)), vec3(contrast_gamma)) * contrast_gain;
}
