// Shared helpers for the PS2 post stack (ported from game.js, post-process "mode 3").
float ps2_hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
float ps2_lum(vec3 c) { return dot(c, vec3(0.299, 0.587, 0.114)); }
float ps2_bayer2(vec2 a) { a = floor(a); return fract(a.x / 2.0 + a.y * a.y * 0.75); }
float ps2_bayer4(vec2 a) { return ps2_bayer2(0.5 * a) * 0.25 + ps2_bayer2(a); }
