// NO NAME - globe C2 atmosphere halo. Only the back faces of a sphere slightly bigger than the globe draw, so the glow sits in the ring
// just outside the globe's silhouette and fades outwards; brighter on the sun side. Fade it out (strength -> 0) on the dive.
shader_type spatial;
render_mode unshaded, cull_front, blend_add, depth_draw_never, shadows_disabled;

uniform vec3 sun_dir = vec3(-0.62, 0.62, 0.48);
uniform vec3 tint : source_color = vec3(0.38, 0.66, 1.0);
uniform float strength = 0.7;

varying vec3 w_rad;

void vertex() {
	w_rad = normalize((MODEL_MATRIX * vec4(VERTEX, 0.0)).xyz);
}

void fragment() {
	float f = abs(dot(normalize(NORMAL), normalize(VIEW)));
	float inner = pow(clamp(f / 0.5, 0.0, 1.0), 2.0);
	float day = 0.15 + max(dot(normalize(w_rad), normalize(sun_dir)) + 0.3, 0.0) * 1.1;
	ALBEDO = tint * inner * day * strength;
}
