class_name KitBaker
extends RefCounted
## Recolour bake for character kits (goons and the player): a look's layer list → one atlas texture.
## Port of nn_kit_lib.bake(), matched exactly (checked against the Blender-baked presets, tests/goon_check):
##   start magenta (0.5, 0, 0.5) = nothing painted;
##   for each layer in order, pixels whose shade alpha > 0.5 are overwritten with shade.rgb × tint, where the tint
##   comes from the layer's _mask.png: white → skin colour; one of R/G/B high → that piece colour (if the look gives
##   one, else 1); black → 1. Values are the PNGs' stored sRGB values; no linear conversion.
##
## Speed: each layer is pre-processed once into its painted pixels only (index, shade rgb, mask bits) and cached, so a
## bake touches ~20-40 k pixels instead of 12 layers × 65 k. Baked atlases are cached by look, so identical goons share
## one texture.

static var _layer_cache := {}      ## "dir/rel" → {idx: PackedInt32Array, rgb: PackedFloat32Array, bits: PackedByteArray}
static var _atlas_cache := {}      ## key → ImageTexture
static var last_bake_ms := 0.0


static func hex_color(h: String) -> Vector3:
	var c := Color.html(h)
	return Vector3(c.r, c.g, c.b)


## Painted pixels of one layer (shade alpha > 0.5), with their shade colour and mask bits (R=1, G=2, B=4).
static func _layer(dir: String, rel: String, size: Vector2i) -> Dictionary:
	var key := dir + "/" + rel
	if _layer_cache.has(key):
		return _layer_cache[key]
	var shade: Texture2D = load("%s/%s.png" % [dir, rel])
	var mask: Texture2D = load("%s/%s_mask.png" % [dir, rel])
	var out := { idx = PackedInt32Array(), rgb = PackedFloat32Array(), bits = PackedByteArray() }
	if shade == null or mask == null:
		push_warning("KitBaker: missing layer %s" % key)
		_layer_cache[key] = out
		return out
	var si := shade.get_image()
	var mi := mask.get_image()
	si.convert(Image.FORMAT_RGBA8)
	mi.convert(Image.FORMAT_RGBA8)
	assert(si.get_size() == size and mi.get_size() == size, "KitBaker: %s is not %s" % [key, size])
	var s := si.get_data()
	var m := mi.get_data()
	for i in size.x * size.y:
		if s[i * 4 + 3] < 128:                   # alpha > 0.5
			continue
		out.idx.append(i)
		out.rgb.append(s[i * 4] / 255.0)
		out.rgb.append(s[i * 4 + 1] / 255.0)
		out.rgb.append(s[i * 4 + 2] / 255.0)
		out.bits.append(int(m[i * 4] >= 128) | (int(m[i * 4 + 1] >= 128) << 1) | (int(m[i * 4 + 2] >= 128) << 2))
	_layer_cache[key] = out
	return out


## Bake an atlas. layers = [[rel_path, {R: hex, G: hex, B: hex}], ...] in bake order; dir = the kit's layer folder
## (res://art/chr/goon_kit); size from the manifest (goon 256×256, player 256×128 — never hard-code).
static func bake_image(dir: String, size: Vector2i, layers: Array, skin_hex: String) -> Image:
	var t0 := Time.get_ticks_usec()
	var n := size.x * size.y
	var out := PackedFloat32Array()
	out.resize(n * 3)
	for i in n:
		out[i * 3] = 0.5
		out[i * 3 + 2] = 0.5
	var skin := hex_color(skin_hex)
	for l in layers:
		var rel: Variant = l[0]
		if not rel:
			continue
		var cols: Dictionary = l[1]
		var L := _layer(dir, rel, size)
		# tint per mask-bit combination (8 cases), resolved once per layer
		var tint: Array[Vector3] = []
		for bits in 8:
			var t := Vector3.ONE
			if bits == 7:
				t = skin
			else:
				for ci in 3:
					var ch: String = ["R", "G", "B"][ci]
					if bits & (1 << ci) and cols.get(ch):
						t = hex_color(cols[ch])
			tint.append(t)
		var idx: PackedInt32Array = L.idx
		var rgb: PackedFloat32Array = L.rgb
		var bits: PackedByteArray = L.bits
		for j in idx.size():
			var t: Vector3 = tint[bits[j]]
			var o := idx[j] * 3
			out[o] = rgb[j * 3] * t.x
			out[o + 1] = rgb[j * 3 + 1] * t.y
			out[o + 2] = rgb[j * 3 + 2] * t.z
	var bytes := PackedByteArray()
	bytes.resize(n * 3)
	for i in n * 3:
		bytes[i] = clampi(int(out[i] * 255.0 + 0.5), 0, 255)  # Blender's float → byte rounding
	last_bake_ms = (Time.get_ticks_usec() - t0) / 1000.0
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGB8, bytes)


## Cached bake: identical layer lists share one texture.
static func bake(dir: String, size: Vector2i, layers: Array, skin_hex: String) -> ImageTexture:
	var key := "%s|%s|%s" % [dir, skin_hex, JSON.stringify(layers)]
	if _atlas_cache.has(key):
		last_bake_ms = 0.0
		return _atlas_cache[key]
	var tex := ImageTexture.create_from_image(bake_image(dir, size, layers, skin_hex))
	_atlas_cache[key] = tex
	return tex


static func clear_cache() -> void:
	_atlas_cache.clear()
