// Hurt vignette (Dec 7), full-screen, drawn by DamageOverlay under the HUD.
//  flash: a hit. Red rushes in from all four edges (the front moves inward as "sweep" goes 0 → 1) and fades.
//  wound: missing health (0..1). A steady dark-red rim that grows as you get hurt and shrinks as you heal.
//  low:   low-health pulse (prototype: hp < 35 pulses the #hurt overlay).
// Veins: low-frequency noise breaks the edge up so it reads as blood, not a flat gradient.
shader_type canvas_item;

uniform float flash = 0.0;
uniform float sweep = 1.0;
uniform float wound = 0.0;
uniform float low = 0.0;
uniform float time = 0.0;
uniform vec2 screen = vec2(1280.0, 720.0);

float hash(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float noise(vec2 p) {
	vec2 i = floor(p), f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	// chunky 4 px blocks so the edge matches the PS2 image underneath
	vec2 px = floor(UV * screen / 4.0) * 4.0 / screen;
	vec2 p = (px - 0.5) * 2.0;
	vec2 q = abs(p);
	float e = max(q.x, q.y) * 0.6 + length(q * vec2(1.0, 0.9)) * 0.4;   // 0 centre, ~1 edges, more in the corners
	float n = noise(px * vec2(14.0, 8.0) + vec2(0.0, time * 0.05)) * 0.6 + noise(px * vec2(40.0, 22.0)) * 0.4;
	float ee = e + (n - 0.5) * 0.22;
	float front = mix(1.08, 0.42, sweep);                  // the hit's red front, travelling inward
	float hit = 0.8 * flash * smoothstep(front - 0.2, front + 0.03, ee) * (1.0 - 0.5 * sweep);
	float rim = (0.32 * wound + 0.3 * low) * smoothstep(0.62 - 0.18 * wound, 1.12, ee);
	float a = clamp(hit + rim, 0.0, 0.9);
	vec3 col = mix(vec3(0.62, 0.02, 0.06), vec3(0.22, 0.0, 0.02), smoothstep(0.85, 1.2, ee));
	COLOR = vec4(col, a);
}
