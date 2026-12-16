// NO NAME - globe C2 voxel material (land, seabed, clouds, countries). Matches the Blender preview materials of NN_ui_globe_c2.blend.
// Vertex data from NN_ui_globe_c2.glb:
//   UV    = face-plane coordinates in voxel units -> the 16 px tile repeats with fract()
//   COLOR = r: ambient occlusion, g: claim time / 8 (takeover), b: tile id / 255 (atlas 256 px = 16 x 16 tiles of 16 px)
// City lights (emission) only show on the night side (away from sun_dir). Countries: takeover = true, progress = levels beaten (0..7).
shader_type spatial;
render_mode cull_back;

uniform sampler2D atlas : source_color, filter_nearest_mipmap, repeat_disable;
uniform sampler2D atlas_emit : source_color, filter_nearest_mipmap, repeat_disable;
uniform vec3 sun_dir = vec3(-0.62, 0.62, 0.48);      // world space, pointing TO the sun (same as the DirectionalLight's -forward)
uniform bool night_lights = true;                    // land / countries: lights fade in past the terminator
uniform bool jitter = true;                          // per-voxel shade variation (hash of the voxel cell)
uniform float voxel = 0.0125;
uniform bool vertex_color_srgb = false;              // set true if the importer stored COLOR as sRGB (the check scene reports it)
uniform bool takeover = false;
uniform float progress : hint_range(0.0, 7.0) = 0.0;
uniform vec3 crew_color : source_color = vec3(1.0, 0.176, 0.333);
uniform vec3 crew_dark : source_color = vec3(0.478, 0.063, 0.157);
uniform float front_width = 0.14;
uniform float locked : hint_range(0.0, 1.0) = 0.0;   // 1 = coming soon (desaturated, dim lights)
uniform float highlight : hint_range(0.0, 1.0) = 0.0; // selection lift (adds a little light of its own)
// Region takeover (Dec 15): each voxel belongs to the nearest level city; a level's region turns crew-coloured when
// that level is taken, spreading out from the city while region_claim animates 0 -> 1. region_count = 0 keeps the
// baked claim-time takeover above (COLOR.g), which follows the old one-route level order.
uniform int region_count = 0;
uniform vec3 region_dir[8];                          // level cities, unit vectors in this mesh's local space
uniform float region_claim[8];                       // 0 = not yours .. 1 = all of the region is yours
uniform float region_reach = 0.42;                   // radians the spread covers by region_claim = 1
uniform float region_front = 0.035;                  // radians of glowing front while it spreads

varying vec3 l_pos;
varying vec3 l_nrm;
varying vec3 w_rad;

vec3 srgb_to_linear(vec3 c) {
	return mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
}

void vertex() {
	l_pos = VERTEX;
	l_nrm = NORMAL;
	w_rad = normalize((MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz - NODE_POSITION_WORLD);
}

void fragment() {
	vec3 vc = COLOR.rgb;
	if (vertex_color_srgb) { vc = srgb_to_linear(vc); }
	float tid = floor(vc.b * 255.0 + 0.5);
	vec2 tile = vec2(mod(tid, 16.0), floor(tid / 16.0));
	vec2 f = vec2(fract(UV.x), 1.0 - fract(UV.y));                       // glTF flips V; this is Blender's fract(v)
	vec2 uv_a = vec2((tile.x * 16.0 + 0.5 + f.x * 15.0) / 256.0, (tile.y * 16.0 + 15.5 - f.y * 15.0) / 256.0);
	vec2 gx = dFdx(UV) * (15.0 / 256.0);
	vec2 gy = dFdy(UV) * (15.0 / 256.0);
	vec3 base = textureGrad(atlas, uv_a, gx, gy).rgb;
	vec3 emis = textureGrad(atlas_emit, uv_a, gx, gy).rgb;
	float shade = vc.r;
	if (jitter) {
		vec3 cell = floor((l_pos - l_nrm * 0.5 * voxel) / voxel);
		float h = fract(sin(dot(cell, vec3(12.9898, 78.233, 37.719))) * 43758.5453);
		shade *= 0.93 + h * 0.14;
	}
	base *= shade;
	if (night_lights) {
		float d = dot(normalize(w_rad), normalize(sun_dir));
		emis *= smoothstep(0.2, -0.15, d);
	}
	if (takeover) {
		float claimed = 0.0;
		float front = 0.0;
		if (region_count > 0) {
			vec3 cell = floor((l_pos - l_nrm * 0.5 * voxel) / voxel);
			vec3 blk = floor(cell / 3.0);                                   // ragged, voxel-sized borders between regions
			vec3 jit = fract(sin(vec3(dot(blk, vec3(127.1, 311.7, 74.7)), dot(blk, vec3(269.5, 183.3, 246.1)),
				dot(blk, vec3(113.5, 271.9, 124.6)))) * 43758.5453) - 0.5;
			vec3 d = normalize((cell + 0.5) * voxel + jit * voxel * 2.5);
			float best = -2.0;
			float claim = 0.0;
			for (int i = 0; i < 8; i++) {
				if (i >= region_count) { break; }
				float c = dot(d, region_dir[i]);
				if (c > best) { best = c; claim = region_claim[i]; }
			}
			float ang = acos(clamp(best, -1.0, 1.0));
			float r = claim * region_reach;
			claimed = (claim >= 0.999) ? 1.0 : step(ang, r) * step(0.001, claim);
			front = claimed * step(claim, 0.999) * clamp(1.0 - (r - ang) / region_front, 0.0, 1.0);
		} else {
			float T = vc.g * 8.0;
			claimed = step(T, progress + 0.0001);
			front = claimed * clamp(1.0 - (progress - T) / front_width, 0.0, 1.0);
		}
		float lum = dot(base, vec3(0.299, 0.587, 0.114));
		base = mix(base, crew_dark * (0.55 + lum), claimed * 0.85);
		float elum = dot(emis, vec3(0.299, 0.587, 0.114));
		emis = mix(emis, crew_color * elum * 1.8, claimed) + crew_color * (front * 3.0 + claimed * 0.05);
	}
	float l2 = dot(base, vec3(0.299, 0.587, 0.114));
	base = mix(base, vec3(l2) * 0.8, locked * 0.55);
	emis *= 1.0 - locked * 0.55;
	ALBEDO = base;
	EMISSION = emis + base * highlight * 0.25;
	ROUGHNESS = 0.9;
	SPECULAR = 0.15;
}
