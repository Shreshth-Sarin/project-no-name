// Hideout mirror glass (Dec 7). Shows the picture from PlanarMirror's reflection camera.
// The reflection camera's near plane is exactly the glass rectangle (off-axis frustum), so each point of the glass
// maps straight to the same point of the reflection picture: no screen-space maths, no oblique clipping.
// The picture is mirrored horizontally here (the reflection camera looks out of the wall, so its right is our left).
// Grime, a soft vignette and a cool tint keep it reading as an old bathroom mirror, not a window.
// Dec 16: inside the game (PS2View) the glass only writes a key colour (composite = true) and the post pass draws
// the reflection at full screen resolution (shaders/ps2/fx/fx_mirror.gdshaderinc). This shader's own drawing is
// the fallback for scenes without PS2View (tests, the hideout scene run on its own). The picture is filtered
// smoothly now (was nearest): no blocky pixels in the mirror.
shader_type spatial;
render_mode unshaded, cull_back, shadows_disabled, specular_disabled;

uniform sampler2D reflection : source_color, filter_linear, repeat_disable;
uniform vec3 mirror_center;
uniform vec3 mirror_right;            // the viewer's right when facing the glass (unit)
uniform vec3 mirror_up;               // unit
uniform vec2 mirror_size = vec2(0.62, 1.7);   // metres along right / up
uniform vec3 tint : source_color = vec3(1.0);
uniform float exposure : hint_range(0.5, 2.0) = 1.25;  // the glass is lit by the room: lift the dim reflection a little
uniform float grime : hint_range(0.0, 1.0) = 0.0;          // Dec 16: clean glass (was 0.22)
uniform float edge_dark : hint_range(0.0, 1.0) = 0.0;      // Dec 16: no dark edge (was 0.3)
uniform bool live = true;             // off: dark glass (the reflection stops rendering when nobody looks)
uniform bool composite = false;       // on: write the key colour; the PS2 post pass puts the reflection there

varying vec3 wpos;

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 d = wpos - mirror_center;
	vec2 uv = vec2(dot(d, mirror_right) / mirror_size.x + 0.5, 0.5 - dot(d, mirror_up) / mirror_size.y);
	vec3 c = live ? texture(reflection, vec2(1.0 - uv.x, uv.y)).rgb : vec3(0.02, 0.025, 0.03);
	// 32 px "texels" of grime so it matches the PS2 surfaces: blotches, a few vertical streaks, a dirty bottom edge
	vec2 g = floor(uv * vec2(24.0, 64.0)) / vec2(24.0, 64.0);
	float blot = smoothstep(0.55, 0.85, noise(g * vec2(6.0, 9.0)));
	float streak = smoothstep(0.8, 1.0, noise(vec2(g.x * 40.0, g.y * 2.0))) * 0.6;
	float bottom = smoothstep(0.75, 1.0, uv.y) * 0.6;
	float dirt = clamp(blot + streak + bottom, 0.0, 1.0) * grime;
	vec2 e = abs(uv - 0.5) * 2.0;
	float vig = 1.0 - edge_dark * smoothstep(0.55, 1.0, max(e.x, e.y * 0.9));
	c = c * tint * vig * exposure;
	c = mix(c, vec3(0.16, 0.14, 0.11), dirt * 0.55);
	ALBEDO = (live && composite) ? vec3(1.0, 0.0, 1.0) : c;   // key: fx_mirror.gdshaderinc ps2_is_mirror_key()
}
