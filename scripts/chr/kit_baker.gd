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
static var _base := {}             ## size → unpainted atlas bytes (magenta), built once
static var _pending := {}          ## key → [Callable] waiting for a background bake (bake_async)
static var last_bake_ms := 0.0


static func hex_color(h: String) -> Vector3:
	var c := Color.html(h)
	return Vector3(c.r, c.g, c.b)


## Painted pixels of one layer (shade alpha > 0.5), with their shade colour and mask bits (R=1, G=2, B=4).
## Loads on first use (main thread); after warm() has finished, every layer is already here.
static func _layer(dir: String, rel: String, size: Vector2i) -> Dictionary:
	var key := dir + "/" + rel
	if _layer_cache.has(key):
		return _layer_cache[key]
	var px := _layer_bytes(dir, rel, size)
	var out := { idx = PackedInt32Array(), rgb = PackedFloat32Array(), bits = PackedByteArray() }
	if not px.is_empty():
		_painted(px[0], px[1], size.x * size.y, out)
	_layer_cache[key] = out
	return out


## A layer's shade and mask as raw RGBA8 bytes: [shade, mask], or [] if a file is missing.
## Dec 14: the goon_kit layer PNGs are imported as Image (not Texture2D): they are bake sources, never drawn. An Image
## loads straight from disk, with no GPU read-back (that cost ~4.6 ms per file) and no VRAM, and can be loaded on a
## worker thread. A Texture2D still works (read back through the RenderingServer: main thread only).
static func _layer_bytes(dir: String, rel: String, size: Vector2i) -> Array:
	var si := _rgba(load("%s/%s.png" % [dir, rel]))
	var mi := _rgba(load("%s/%s_mask.png" % [dir, rel]))
	if si == null or mi == null:
		push_warning("KitBaker: missing layer %s/%s" % [dir, rel])
		return []
	if si.get_size() != size or mi.get_size() != size:
		push_warning("KitBaker: %s/%s is not %s" % [dir, rel, size])
		return []
	return [si.get_data(), mi.get_data()]


static func _rgba(r: Resource) -> Image:
	var im: Image = null
	if r is Image:
		im = r as Image
		if im.get_format() == Image.FORMAT_RGBA8:
			return im                                # read-only use: the cached resource is fine
		im = im.duplicate()
	elif r is Texture2D:
		im = (r as Texture2D).get_image()
	if im:
		im.convert(Image.FORMAT_RGBA8)
	return im


## The per-pixel part of a layer: fills out.idx / rgb / bits. Pure (reads only its arguments), so warm() runs it on
## worker threads.
static func _painted(s: PackedByteArray, m: PackedByteArray, n: int, out: Dictionary) -> void:
	var idx := PackedInt32Array()
	var rgb := PackedFloat32Array()
	var bits := PackedByteArray()
	for i in n:
		if s[i * 4 + 3] < 128:                   # alpha > 0.5
			continue
		idx.append(i)
		rgb.append(s[i * 4] / 255.0)
		rgb.append(s[i * 4 + 1] / 255.0)
		rgb.append(s[i * 4 + 2] / 255.0)
		bits.append(int(m[i * 4] >= 128) | (int(m[i * 4 + 1] >= 128) << 1) | (int(m[i * 4 + 2] >= 128) << 2))
	out.idx = idx
	out.rgb = rgb
	out.bits = bits


## Every paint layer in a kit folder (recursive), as bake paths ("face/eyes_round_angry"): a shade PNG that has a
## matching _mask.png. (Items whose own name ends in _mask, like hockey_mask, are why both files must exist.)
static func list_layers(dir: String, sub := "") -> PackedStringArray:
	var out := PackedStringArray()
	var files := ResourceLoader.list_directory(dir + "/" + sub if sub != "" else dir)
	for f in files:
		if f.ends_with("/"):
			out.append_array(list_layers(dir, sub + f))
		elif f.ends_with("_mask.png") and files.has(f.trim_suffix("_mask.png") + ".png"):
			out.append(sub + f.trim_suffix("_mask.png"))
	return out


## Dec 14: pre-process every layer of a kit folder once per session, so a goon's bake never loads a layer mid-fight
## (the first new hat, mood or blood layer used to cost ~5-10 ms each on the main thread, up to 158 ms for a look).
## Loading and the per-pixel work run as one group task on every core; the main thread only lists the folder.
## Returns at once; call warm_poll() each frame to install the results. Layers already cached are skipped, so later
## levels pay nothing. A bake that needs a layer before the warm-up is done loads it the old way.
## If the layers are still imported as textures (read-back only works on the main thread), nothing is warmed.
static var _warm_task := -1
static var _warm_jobs := []
static var warm_main_ms := 0.0                 ## main-thread part of the last warm()
static var warm_count := 0


static func warm(dir: String, size: Vector2i) -> void:
	if _warm_task != -1:
		return
	var t0 := Time.get_ticks_usec()
	var jobs := []
	for rel in list_layers(dir):
		var key := dir + "/" + rel
		if not _layer_cache.has(key):
			jobs.append([key, dir, rel, size, {}])
	warm_count = 0
	if not jobs.is_empty() and not (load("%s/%s.png" % [dir, jobs[0][2]]) is Image):
		push_warning("KitBaker.warm: %s layers are imported as textures; reimport them as Image to warm them up" % dir)
		jobs.clear()
	warm_main_ms = (Time.get_ticks_usec() - t0) / 1000.0
	warm_count = jobs.size()
	if jobs.is_empty():
		return
	_warm_jobs = jobs
	_warm_task = WorkerThreadPool.add_group_task(Callable(KitBaker, "_warm_one").bind(jobs), jobs.size(), -1, false, "KitBaker.warm")


static func _warm_one(i: int, jobs: Array) -> void:
	var j: Array = jobs[i]
	var size: Vector2i = j[3]
	var px := _layer_bytes(j[1], j[2], size)
	if not px.is_empty():
		_painted(px[0], px[1], size.x * size.y, j[4])


## Installs the warm-up's layers once the workers are done. Returns true when nothing is pending.
static func warm_poll() -> bool:
	if _warm_task == -1:
		return true
	if not WorkerThreadPool.is_group_task_completed(_warm_task):
		return false
	WorkerThreadPool.wait_for_group_task_completion(_warm_task)
	for j in _warm_jobs:
		if not _layer_cache.has(j[0]) and not (j[4] as Dictionary).is_empty():
			_layer_cache[j[0]] = j[4]
	_warm_jobs = []
	_warm_task = -1
	return true


## Bake an atlas. layers = [[rel_path, {R: hex, G: hex, B: hex}], ...] in bake order; dir = the kit's layer folder
## (res://art/chr/goon_kit); size from the manifest (goon 256×256, player 256×128 — never hard-code).
static func bake_image(dir: String, size: Vector2i, layers: Array, skin_hex: String) -> Image:
	var t0 := Time.get_ticks_usec()
	var img := _bake_core(size, _inputs(dir, size, layers), skin_hex)
	last_bake_ms = (Time.get_ticks_usec() - t0) / 1000.0
	return img


## Everything one bake reads, gathered on the main thread: [blank atlas bytes, [[layer data, colours], ...]]. The
## worker thread gets only this (no shared caches), so a bake can't race a cache write.
static func _inputs(dir: String, size: Vector2i, layers: Array) -> Array:
	var bk := "%dx%d" % [size.x, size.y]
	if not _base.has(bk):
		var b := PackedByteArray()
		b.resize(size.x * size.y * 3)
		for i in size.x * size.y:
			b[i * 3] = 128                           # int(0.5 * 255 + 0.5): the magenta "nothing painted"
			b[i * 3 + 2] = 128
		_base[bk] = b
	var lays := []
	for l in layers:
		if l[0]:
			lays.append([_layer(dir, String(l[0]), size), (l[1] as Dictionary).duplicate()])
	return [_base[bk], lays]


## The bake itself. Dec 14: writes bytes directly (the same rounding as before: int(v * 255 + 0.5) per channel,
## later layers overwrite earlier ones), instead of a float buffer plus two passes over all 65 k pixels: about 3×
## faster. Reads only its inputs (_inputs), so bake_async can run it on a worker thread.
static func _bake_core(size: Vector2i, inputs: Array, skin_hex: String) -> Image:
	var bytes: PackedByteArray = (inputs[0] as PackedByteArray).duplicate()
	var skin := hex_color(skin_hex)
	for pair in inputs[1]:
		var L: Dictionary = pair[0]
		var cols: Dictionary = pair[1]
		if L.is_empty() or (L.idx as PackedInt32Array).is_empty():
			continue
		# tint per mask-bit combination (8 cases), resolved once per layer, pre-scaled to bytes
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
			tint.append(t * 255.0)
		var idx: PackedInt32Array = L.idx
		var rgb: PackedFloat32Array = L.rgb
		var bits: PackedByteArray = L.bits
		for j in idx.size():
			var t: Vector3 = tint[bits[j]]
			var o := idx[j] * 3
			var k := j * 3
			bytes[o] = mini(int(rgb[k] * t.x + 0.5), 255)
			bytes[o + 1] = mini(int(rgb[k + 1] * t.y + 0.5), 255)
			bytes[o + 2] = mini(int(rgb[k + 2] * t.z + 0.5), 255)
	return Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGB8, bytes)


static func key_for(dir: String, skin_hex: String, layers: Array) -> String:
	return "%s|%s|%s" % [dir, skin_hex, JSON.stringify(layers)]


## Dec 14: bake off the main thread. done(texture) is called on the main thread: at once if the look is cached,
## otherwise a frame or two later when the worker finishes. Goons used to bake on spawn and on every damage look
## (~25 ms each on a desktop CPU, far more on a phone): the spawn hitch.
static func bake_async(dir: String, size: Vector2i, layers: Array, skin_hex: String, done: Callable) -> void:
	var key := key_for(dir, skin_hex, layers)
	if _atlas_cache.has(key):
		done.call(_atlas_cache[key])
		return
	if _pending.has(key):
		(_pending[key] as Array).append(done)
		return
	_pending[key] = [done]
	var inputs := _inputs(dir, size, layers)
	var finish := Callable(KitBaker, "_finish")
	WorkerThreadPool.add_task(func():
		var img := _bake_core(size, inputs, skin_hex)
		finish.call_deferred(key, img))


static func _finish(key: String, img: Image) -> void:
	var tex := ImageTexture.create_from_image(img)
	_atlas_cache[key] = tex
	for cb: Callable in _pending.get(key, []):
		if cb.is_valid():
			cb.call(tex)
	_pending.erase(key)


## Cached bake: identical layer lists share one texture.
static func bake(dir: String, size: Vector2i, layers: Array, skin_hex: String) -> ImageTexture:
	var key := key_for(dir, skin_hex, layers)
	if _atlas_cache.has(key):
		last_bake_ms = 0.0
		return _atlas_cache[key]
	var tex := ImageTexture.create_from_image(bake_image(dir, size, layers, skin_hex))
	_atlas_cache[key] = tex
	return tex


static func clear_cache() -> void:
	_atlas_cache.clear()
