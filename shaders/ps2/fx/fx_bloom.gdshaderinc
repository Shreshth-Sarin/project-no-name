// Cheap bloom: 8 taps in a ring; anything brighter than the threshold bleeds into its neighbours.
group_uniforms bloom;
uniform bool bloom_enabled = true;
uniform float bloom_threshold : hint_range(0.0, 1.0, 0.01) = 0.62;
uniform float bloom_radius_px : hint_range(0.5, 12.0, 0.5) = 3.0;   // ring radius in low-res pixels
uniform float bloom_strength : hint_range(0.0, 2.0, 0.01) = 0.35;
group_uniforms;

vec3 fx_bloom(vec3 c, sampler2D tex, vec2 uv, vec2 res) {
	if (!bloom_enabled) return c;
	vec3 bl = vec3(0.0);
	for (int i = 0; i < 8; i++) {
		float a = float(i) * 0.785398;
		vec3 s = texture(tex, uv + vec2(cos(a), sin(a)) * bloom_radius_px / res).rgb;
		bl += max(s - bloom_threshold, 0.0);
	}
	return c + bl * bloom_strength;
}
