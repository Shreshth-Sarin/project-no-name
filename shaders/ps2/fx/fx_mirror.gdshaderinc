// Dec 16: the hideout mirror at full screen resolution.
// The 3D world renders at ~270 px, so a reflection drawn on the glass could never be sharper than the low-res image.
// Now the glass writes a key colour (pure magenta, shaders/ps2/mirror.gdshader with composite = true) into the
// low-res image, and this pass, which runs once per SCREEN pixel, swaps every key pixel for the reflection picture
// (PlanarMirror's camera), found by casting the screen pixel's view ray onto the glass plane.
// The outline of the glass (and anything in front of it, like your fists) keeps the low-res edge of the world; what
// you see inside the glass is smooth. PlanarMirror sets these uniforms each frame while the mirror is on screen.
// Every effect that reads the image goes through ps2_tex() so chroma, smear, blur and bloom see the reflection too.
// Dec 16, clear glass: no grime, no dark edge, no tint, and pixels inside the glass skip the analog noise (smear,
// chroma, bloom, dither, scanlines, grain): they get only the level's grade, contrast, tint and the screen vignette,
// so the reflection reads like a clean mirror (ps2_post.gdshader: ps2_in_mirror()).
group_uniforms mirror_composite;
uniform bool mirror_on = false;
uniform sampler2D mirror_tex : filter_linear, repeat_disable;
uniform mat4 mirror_inv_vp;                 // clip space -> world space of the view camera
uniform vec3 mirror_cam;                    // view camera position (world)
uniform vec3 mirror_center;
uniform vec3 mirror_right;                  // the viewer's right when facing the glass (unit)
uniform vec3 mirror_up;                     // unit
uniform vec2 mirror_size = vec2(0.62, 1.7); // metres along right / up
uniform vec3 mirror_tint = vec3(1.0);
uniform float mirror_exposure : hint_range(0.5, 2.0, 0.01) = 1.3;  // the glass is lit by the room: lift the reflection a little
uniform float mirror_grime : hint_range(0.0, 1.0, 0.01) = 0.0;     // Dec 16: clean glass (was 0.22)
uniform float mirror_edge_dark : hint_range(0.0, 1.0, 0.01) = 0.0; // Dec 16: no darkened edge (was 0.3)
group_uniforms;

bool ps2_is_mirror_key(vec3 c) { return c.r > 0.96 && c.b > 0.96 && c.g < 0.04; }

float ps2_mnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(ps2_hash(i), ps2_hash(i + vec2(1.0, 0.0)), f.x), mix(ps2_hash(i + vec2(0.0, 1.0)), ps2_hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

// The reflection seen through screen point uv (0..1, y down), with the old-mirror look (same as mirror.gdshader).
vec3 ps2_mirror_at(vec2 uv) {
	vec4 w = mirror_inv_vp * vec4(uv.x * 2.0 - 1.0, 1.0 - uv.y * 2.0, 0.5, 1.0);
	vec3 dir = w.xyz / w.w - mirror_cam;
	vec3 n = cross(mirror_right, mirror_up);
	float dn = dot(dir, n);
	if (abs(dn) < 1e-6) return vec3(0.02, 0.025, 0.03);
	vec3 d = mirror_cam + dir * (dot(mirror_center - mirror_cam, n) / dn) - mirror_center;
	vec2 g = clamp(vec2(dot(d, mirror_right) / mirror_size.x + 0.5, 0.5 - dot(d, mirror_up) / mirror_size.y), 0.0, 1.0);
	vec3 c = pow(texture(mirror_tex, vec2(1.0 - g.x, g.y)).rgb, vec3(2.2));     // the look is done in linear, like the glass shader
	// grime in 24 × 64 cells so it still reads as dirt on a PS2-era mirror
	vec2 q = floor(g * vec2(24.0, 64.0)) / vec2(24.0, 64.0);
	float blot = smoothstep(0.55, 0.85, ps2_mnoise(q * vec2(6.0, 9.0)));
	float streak = smoothstep(0.8, 1.0, ps2_mnoise(vec2(q.x * 40.0, q.y * 2.0))) * 0.6;
	float bottom = smoothstep(0.75, 1.0, g.y) * 0.6;
	float dirt = clamp(blot + streak + bottom, 0.0, 1.0) * mirror_grime;
	vec2 e = abs(g - 0.5) * 2.0;
	float vig = 1.0 - mirror_edge_dark * smoothstep(0.55, 1.0, max(e.x, e.y * 0.9));
	c = c * mirror_tint * vig * mirror_exposure;
	c = mix(c, vec3(0.16, 0.14, 0.11), dirt * 0.55);
	return pow(max(c, vec3(0.0)), vec3(1.0 / 2.2));
}

bool ps2_in_mirror(sampler2D tex, vec2 uv) {
	return mirror_on && ps2_is_mirror_key(texture(tex, uv).rgb);
}

// Read the low-res image; key pixels become the full-resolution reflection.
vec3 ps2_tex(sampler2D tex, vec2 uv) {
	vec3 c = texture(tex, uv).rgb;
	if (mirror_on && ps2_is_mirror_key(c)) {
		c = ps2_mirror_at(uv);
	}
	return c;
}
