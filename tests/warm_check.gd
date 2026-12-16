extends Node
## KitBaker.warm() check (Dec 14): every goon paint layer pre-processed on worker threads, identical to the
## main-thread path, and later bakes never load a layer. Log: res://tests/_out/warm_check.txt
## Run: godot --path . res://tests/warm_check.tscn

var _lines := PackedStringArray()
var fails := 0


func _p(t: String) -> void:
	print(t)
	_lines.append(t)


func _ready() -> void:
	var m := GoonGen.manifest()
	var size := Vector2i(m.atlas.size[0], m.atlas.size[1])
	var dir := GoonBody.LAYER_DIR
	var listed := KitBaker.list_layers(dir)
	_p("WARM layers listed %d" % listed.size())
	var t0 := Time.get_ticks_usec()
	KitBaker.warm(dir, size)
	var t_main := (Time.get_ticks_usec() - t0) / 1000.0
	var frames := 0
	while not KitBaker.warm_poll():
		frames += 1
		await get_tree().process_frame
	var t_all := (Time.get_ticks_usec() - t0) / 1000.0
	_p("WARM %d layers: main thread %.1f ms (texture reads), done after %.1f ms / %d frames" % [KitBaker.warm_count, t_main, t_all, frames])
	if KitBaker.warm_count != listed.size():
		_fail("warmed %d of %d" % [KitBaker.warm_count, listed.size()])
	# threaded result == main-thread result, for every layer
	var bad := 0
	for rel in listed:
		var w: Dictionary = KitBaker._layer_cache.get(dir + "/" + rel, {})
		var px := KitBaker._layer_bytes(dir, rel, size)
		var ref := {}
		KitBaker._painted(px[0], px[1], size.x * size.y, ref)
		if w.is_empty() or w.idx != ref.idx or w.rgb != ref.rgb or w.bits != ref.bits:
			bad += 1
	_p("WARM threaded == main-thread for %d/%d layers" % [listed.size() - bad, listed.size()])
	if bad > 0:
		_fail("%d layers differ" % bad)
	# bakes after the warm-up: random looks in every damage state, nothing left to load
	var worst := 0.0
	var times := []
	for seed_value in 40:
		var arch: String = GoonGen.archetypes()[seed_value % GoonGen.archetypes().size()]
		var look := GoonGen.generate(arch, 9000 + seed_value)
		look.face.mood = ["calm", "angry", "smirk", "hurt", "dead"][seed_value % 5]
		look.face.bruise = ["none", "light", "heavy"][seed_value % 3]
		look.blood = ["none", "light", "heavy"][(seed_value / 3) % 3]
		var n0 := KitBaker._layer_cache.size()
		KitBaker.bake_image(dir, size, GoonGen.layers(look, m), look.skin)
		if KitBaker._layer_cache.size() != n0:
			_fail("bake %d loaded a layer after the warm-up" % seed_value)
		times.append(KitBaker.last_bake_ms)
		worst = maxf(worst, KitBaker.last_bake_ms)
	times.sort()
	_p("WARM 40 bakes after warm-up: median %.1f ms, max %.1f ms (worker thread in game)" % [times[20], worst])
	_p("WARM_DONE fails=%d" % fails)
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	var f := FileAccess.open("res://tests/_out/warm_check.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines))
		f.close()
	get_tree().quit(1 if fails > 0 else 0)


func _fail(msg: String) -> void:
	fails += 1
	_p("WARM FAIL " + msg)
