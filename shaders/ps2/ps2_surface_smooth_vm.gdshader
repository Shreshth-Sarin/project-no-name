// Viewmodel variant (Dec 14): same as ps2_surface_smooth.gdshader plus the per-instance ps2_viewmodel switch. Used only by the
// player's body and held items (scripts/render/ps2_vm.gd), so the rest of the world reserves no instance slots.
shader_type spatial;
render_mode cull_back, diffuse_lambert, specular_disabled;
#define PS2_VIEWMODEL
#define PS2_SMOOTH
#include "res://shaders/ps2/ps2_surface.gdshaderinc"
