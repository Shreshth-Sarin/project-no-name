// Scanlines: every Nth screen row is darkened.
group_uniforms scanlines;
uniform bool scanlines_enabled = true;
uniform float scanline_period_px : hint_range(2.0, 12.0, 1.0) = 3.0;   // screen px between lines
uniform float scanline_width_px : hint_range(1.0, 6.0, 1.0) = 1.0;
uniform float scanline_brightness : hint_range(0.0, 1.0, 0.01) = 0.86; // multiplier on the dark rows
group_uniforms;

vec3 fx_scanlines(vec3 c, vec2 fragcoord) {
	if (!scanlines_enabled) return c;
	return mod(fragcoord.y, scanline_period_px) < scanline_width_px ? c * scanline_brightness : c;
}
