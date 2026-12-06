// NO NAME - globe C country material: night voxel atlas + per-vertex AO + crew takeover.
// UV2.x = claim time T baked per voxel (0..7). progress 0..7 = levels beaten (fractions animate the spread).
// Assign to every country mesh of NN_ui_globe_c.glb; set atlas / emission to NN_ui_globe_c_atlas(_emit).png.
shader_type spatial;
render_mode cull_back;
uniform sampler2D atlas : source_color, filter_nearest_mipmap;
uniform sampler2D atlas_emit : source_color, filter_nearest_mipmap;
uniform float progress : hint_range(0.0, 7.0) = 0.0;
uniform vec3 crew_color : source_color = vec3(1.0, 0.176, 0.333);
uniform vec3 crew_dark : source_color = vec3(0.478, 0.063, 0.157);
uniform float front_width = 0.14;
uniform float locked = 0.0;          // 1 = coming soon (desaturate + dim)
void fragment() {
    vec3 base = texture(atlas, UV).rgb * COLOR.rgb;
    vec3 emis = texture(atlas_emit, UV).rgb;
    float claimed = step(UV2.x, progress + 0.0001);
    float front = claimed * clamp(1.0 - (progress - UV2.x) / front_width, 0.0, 1.0);
    float lum = dot(base, vec3(0.299, 0.587, 0.114));
    base = mix(base, crew_dark * lum * 1.7, claimed * 0.9);
    float elum = dot(emis, vec3(0.299, 0.587, 0.114));
    emis = mix(emis, crew_color * elum * 1.8, claimed) + crew_color * (front * 3.0 + claimed * 0.05);
    base = mix(base, vec3(lum) * 0.8, locked * 0.55); emis *= 1.0 - locked * 0.55;
    ALBEDO = base; EMISSION = emis; ROUGHNESS = 0.9; SPECULAR = 0.15;
}
