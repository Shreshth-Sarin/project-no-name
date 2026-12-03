// Block glitch: random 8 px blocks jump sideways. Event FX (finishers, stims, gunshots).
// glitch_amount is driven at runtime by PS2View.fx_glitch(); it decays on its own. Leave it at 0 in the material.
group_uniforms glitch;
uniform float glitch_amount : hint_range(0.0, 1.0, 0.01) = 0.0;
uniform float glitch_block_px : hint_range(2.0, 32.0, 1.0) = 8.0;   // block size in low-res pixels
uniform float glitch_chance : hint_range(0.0, 1.0, 0.01) = 0.18;    // share of blocks hit at amount 1
uniform float glitch_shift : hint_range(0.0, 0.2, 0.005) = 0.03;    // max sideways jump (UV)
uniform float glitch_rate : hint_range(1.0, 60.0, 1.0) = 14.0;      // reshuffles per second
group_uniforms;

vec2 fx_glitch(vec2 uv, vec2 res, float t) {
	if (glitch_amount <= 0.0) return uv;
	vec2 blk = floor(uv * res / glitch_block_px);
	if (ps2_hash(blk + floor(t * glitch_rate)) < glitch_amount * glitch_chance)
		uv = (blk + 0.5) * glitch_block_px / res + vec2((ps2_hash(blk.yx) - 0.5) * glitch_shift * glitch_amount, 0.0);
	return uv;
}
