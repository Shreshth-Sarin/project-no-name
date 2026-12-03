// Duotone colour grade: maps brightness onto a shadow → highlight gradient, then blends with the original.
// One grade per level (game.js LEVELS[].grade). Defaults = Level 1 / prototype default.
// Hideout in the prototype: shadow #1a0f08, highlight #fff0d8, amount 0.35. Code can call PS2View.set_grade().
group_uniforms grade;
uniform bool grade_enabled = true;
uniform vec3 grade_shadow : source_color = vec3(0.0235, 0.0627, 0.0863);     // #061016
uniform vec3 grade_highlight : source_color = vec3(0.7843, 0.9569, 1.0);     // #c8f4ff
uniform float grade_amount : hint_range(0.0, 1.0, 0.01) = 0.5;
uniform float grade_low : hint_range(0.0, 1.0, 0.01) = 0.02;    // brightness mapped to pure shadow colour
uniform float grade_high : hint_range(0.0, 1.0, 0.01) = 0.95;   // brightness mapped to pure highlight colour
group_uniforms;

vec3 fx_grade(vec3 c) {
	if (!grade_enabled) return c;
	vec3 graded = mix(grade_shadow, grade_highlight, smoothstep(grade_low, grade_high, ps2_lum(c)));
	return mix(c, graded, grade_amount);
}
