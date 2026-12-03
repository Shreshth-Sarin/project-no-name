// Additive screen tint for buffs: Rush #2a8cff, Iron #ffb000. Driven at runtime by PS2View.set_tint(); black = off.
group_uniforms tint;
uniform vec3 tint_color : source_color = vec3(0.0);
uniform float tint_strength : hint_range(0.0, 1.0, 0.01) = 0.12;
group_uniforms;

vec3 fx_tint(vec3 c) {
	return c + tint_color * tint_strength;
}
