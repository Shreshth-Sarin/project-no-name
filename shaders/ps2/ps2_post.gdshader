// PS2 post stack — one full-screen pass. Port of game.js post-process "mode 3"; defaults are the prototype numbers.
//
// How to change it:
//  - Tweak: select the PS2View node, open its Post Material in the Inspector. Every effect is a group with its
//    own on/off switch. Changes show live in the editor's 2D view of main.tscn.
//  - Reorder: move the fx_ lines in fragment() below.
//  - Add an effect: copy any fx/*.gdshaderinc, rename its function and uniforms, #include it, call it below.
//  - Remove one for good: delete its #include and its call.
// One pass, not one node per effect: each extra full-screen pass costs a full read + write of the screen on a phone.
//
// Runs on the full-resolution screen, sampling the low-res 3D image (TEXTURE). res = low-res size in pixels.
shader_type canvas_item;

#include "res://shaders/ps2/fx/ps2_common.gdshaderinc"
#include "res://shaders/ps2/fx/fx_mirror.gdshaderinc"      // Dec 16: full-res mirror (ps2_tex, used by the reads below)
#include "res://shaders/ps2/fx/fx_glitch.gdshaderinc"
#include "res://shaders/ps2/fx/fx_chroma.gdshaderinc"
#include "res://shaders/ps2/fx/fx_smear.gdshaderinc"
#include "res://shaders/ps2/fx/fx_blur.gdshaderinc"
#include "res://shaders/ps2/fx/fx_bloom.gdshaderinc"
#include "res://shaders/ps2/fx/fx_grade.gdshaderinc"
#include "res://shaders/ps2/fx/fx_contrast.gdshaderinc"
#include "res://shaders/ps2/fx/fx_tint.gdshaderinc"
#include "res://shaders/ps2/fx/fx_dither.gdshaderinc"
#include "res://shaders/ps2/fx/fx_scanlines.gdshaderinc"
#include "res://shaders/ps2/fx/fx_grain.gdshaderinc"
#include "res://shaders/ps2/fx/fx_vignette.gdshaderinc"

void fragment() {
	vec2 res = 1.0 / TEXTURE_PIXEL_SIZE;
	vec2 uv = fx_glitch(UV, res, TIME);
	if (ps2_in_mirror(TEXTURE, uv)) {     // Dec 16: clear mirror glass, no analog noise (fx_mirror.gdshaderinc)
		vec3 m = fx_blur(ps2_mirror_at(uv), TEXTURE, uv, res);
		m = fx_grade(m);
		m = fx_contrast(m);
		m = fx_tint(m);
		COLOR = vec4(fx_vignette(m, UV), 1.0);
	} else {
		vec3 c = fx_chroma(TEXTURE, uv);      // first read of the image (plain read when chroma is off)
		c = fx_smear(c, TEXTURE, uv, res);
		c = fx_blur(c, TEXTURE, uv, res);
		c = fx_bloom(c, TEXTURE, uv, res);
		c = fx_grade(c);
		c = fx_contrast(c);
		c = fx_tint(c);
		c = fx_dither(c, FRAGCOORD.xy);
		c = fx_scanlines(c, FRAGCOORD.xy);
		c = fx_grain(c, uv, res, TIME);
		c = fx_vignette(c, UV);
		COLOR = vec4(c, 1.0);
	}
}
