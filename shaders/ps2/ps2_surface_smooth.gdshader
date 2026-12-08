// One-sided PS2 surface with smooth (bilinear) texture filtering: for models whose lighting is baked into a
// painted atlas (bosses). Same code as ps2_surface.gdshader; BossBody puts it on the boss's materials at runtime.
shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_disabled;
#define PS2_SMOOTH
#include "res://shaders/ps2/ps2_surface.gdshaderinc"
