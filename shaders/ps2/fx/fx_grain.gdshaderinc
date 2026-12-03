// Film grain: per low-res pixel noise, changes every frame.
group_uniforms grain;
uniform bool grain_enabled = true;
uniform float grain_amount : hint_range(0.0, 0.3, 0.005) = 0.06;
group_uniforms;

vec3 fx_grain(vec3 c, vec2 uv, vec2 res, float t) {
	if (!grain_enabled) return c;
	return c + (ps2_hash(uv * res + t) - 0.5) * grain_amount;
}
