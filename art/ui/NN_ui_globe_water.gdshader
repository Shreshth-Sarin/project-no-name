// NO NAME - globe C2 water: smooth sphere, colour / opacity / shallow glow from the baked depth texture, plus waves that react to the
// player spinning the globe. globe_c2.gd feeds: spin_axis (angular velocity direction in the water's local space), spin_speed
// (rad/s), slosh (local-space tide offset that lags behind the spin) and sun_dir.
shader_type spatial;
render_mode blend_mix, cull_back, depth_draw_opaque;

uniform sampler2D water_tex : source_color, filter_linear_mipmap, repeat_enable;     // rgb + alpha (opacity grows with depth)
uniform sampler2D water_emit : source_color, filter_linear_mipmap, repeat_enable;    // shallow glow (night side only)
uniform vec3 sun_dir = vec3(-0.62, 0.62, 0.48);
uniform vec3 spin_axis = vec3(0.0, 1.0, 0.0);
uniform float spin_speed = 0.0;
uniform vec3 slosh = vec3(0.0);
uniform float wave_calm = 0.0006;        // wave height at rest (globe radius = 1)
uniform float wave_spin = 0.0045;        // extra wave height at full spin
uniform float spin_full = 3.0;           // rad/s that counts as "full spin"

varying vec3 l_n;
varying float v_spin;

float waves(vec3 n, vec3 flow, float t, out vec3 grad) {
	vec3 k1 = vec3(71.0, 37.0, 53.0), k2 = vec3(-43.0, 83.0, 61.0), k3 = vec3(127.0, -97.0, 113.0), k4 = vec3(-151.0, -71.0, 139.0);
	vec3 p3 = n + flow * t * 0.25;                                   // the fast ripples get pushed along the flow (water lags the spin)
	float a1 = dot(n, k1) + t * 1.6, a2 = dot(n, k2) - t * 2.1, a3 = dot(p3, k3) + t * 3.2, a4 = dot(p3, k4) - t * 2.7;
	grad = (k1 * cos(a1) * 0.4 + k2 * cos(a2) * 0.3 + k3 * cos(a3) * 0.18 + k4 * cos(a4) * 0.12) / 80.0;
	return sin(a1) * 0.4 + sin(a2) * 0.3 + sin(a3) * 0.18 + sin(a4) * 0.12;
}

void vertex() {
	vec3 n = normalize(VERTEX);
	float s = clamp(spin_speed / spin_full, 0.0, 1.0);
	vec3 flow = -cross(spin_axis, n);
	vec3 g;
	float w = waves(n, flow, TIME, g);
	float amp = wave_calm + wave_spin * s;
	VERTEX = n * (length(VERTEX) + amp * w + dot(n, slosh));
	l_n = n;
	v_spin = s;
}

void fragment() {
	vec4 c = texture(water_tex, UV);
	vec3 e = texture(water_emit, UV).rgb;
	vec3 n = normalize(l_n);
	vec3 flow = -cross(spin_axis, n);
	vec3 g;
	waves(n, flow, TIME, g);
	g -= n * dot(g, n);                                              // tangential slope
	float strength = 0.05 + 0.3 * v_spin;                             // slope scale (grad is normalised to ~1)
	vec3 nl = normalize(n - g * strength);
	NORMAL = normalize((VIEW_MATRIX * MODEL_MATRIX * vec4(nl, 0.0)).xyz);
	float shallow = 1.0 - smoothstep(0.45, 0.75, c.a);
	float foam = v_spin * shallow * (0.5 + 0.5 * sin(dot(n, vec3(140.0, 90.0, 120.0)) + TIME * 4.0));
	vec3 w_rad = normalize((MODEL_MATRIX * vec4(n, 0.0)).xyz);
	float night = smoothstep(0.2, -0.15, dot(w_rad, normalize(sun_dir)));
	ALBEDO = mix(c.rgb, vec3(0.85, 0.95, 1.0), foam * 0.35);
	ALPHA = clamp(c.a + foam * 0.2, 0.0, 1.0);
	EMISSION = e * night;
	ROUGHNESS = 0.22;
	SPECULAR = 0.55;
}
