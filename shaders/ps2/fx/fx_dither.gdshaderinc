// Ordered (Bayer 4×4) dither + colour quantisation: the main "PS2" texture of the image.
// Runs in SCREEN pixels, like the prototype (gl_FragCoord), so the pattern is finer than the low-res pixels.
group_uniforms dither;
uniform bool dither_enabled = true;
uniform float dither_levels : hint_range(2.0, 64.0, 1.0) = 26.0;      // colour steps per channel
uniform float dither_cell_px : hint_range(1.0, 8.0, 0.5) = 2.0;       // screen px per Bayer cell (prototype: fragcoord × 0.5)
uniform float dither_strength : hint_range(0.0, 2.0, 0.05) = 0.9;
group_uniforms;

vec3 fx_dither(vec3 c, vec2 fragcoord) {
	if (!dither_enabled) return c;
	float d = ps2_bayer4(fragcoord / dither_cell_px) - 0.5;
	return floor(c * dither_levels + d * dither_strength + 0.5) / dither_levels;
}
