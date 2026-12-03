// Vignette: darkens the corners. inner/outer are distances from the centre (aspect-corrected).
group_uniforms vignette;
uniform bool vignette_enabled = true;
uniform float vignette_inner : hint_range(0.0, 1.5, 0.01) = 0.25;      // fully bright inside this
uniform float vignette_outer : hint_range(0.0, 1.5, 0.01) = 0.85;      // fully dark outside this
uniform float vignette_darkest : hint_range(0.0, 1.0, 0.01) = 0.55;    // brightness multiplier at the edge
uniform float vignette_aspect : hint_range(0.5, 2.0, 0.01) = 1.25;     // >1 = wider than tall
group_uniforms;

vec3 fx_vignette(vec3 c, vec2 uv) {
	if (!vignette_enabled) return c;
	float vg = smoothstep(vignette_outer, vignette_inner, length((uv - 0.5) * vec2(vignette_aspect, 1.0)));
	return c * mix(vignette_darkest, 1.0, vg);
}
