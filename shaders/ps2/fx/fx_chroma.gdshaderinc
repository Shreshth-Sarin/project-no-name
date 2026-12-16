// Chromatic aberration: red and blue split sideways, stronger toward the edges and during glitches.
// Needs fx_glitch included first (reads glitch_amount) and fx_mirror (ps2_tex).
group_uniforms chromatic_aberration;
uniform bool chroma_enabled = true;
uniform float chroma_base : hint_range(0.0, 0.01, 0.0001) = 0.0012;    // UV offset at rest
uniform float chroma_glitch : hint_range(0.0, 0.02, 0.0005) = 0.004;   // extra offset at glitch 1
group_uniforms;

vec3 fx_chroma(sampler2D tex, vec2 uv) {
	if (!chroma_enabled) return ps2_tex(tex, uv);
	float ca = (chroma_base + chroma_glitch * glitch_amount) * (0.5 + length(uv - 0.5));
	return vec3(ps2_tex(tex, uv + vec2(ca, 0.0)).r, ps2_tex(tex, uv).g, ps2_tex(tex, uv - vec2(ca, 0.0)).b);
}
