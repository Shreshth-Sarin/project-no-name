extends Node
## One-shot (Dec 14): switch the goon kit paint layers (art/chr/goon_kit/**.png) from the Texture importer to the
## Image importer. They are bake sources for KitBaker, never drawn: as Images they load without a GPU read-back and
## can load on worker threads (KitBaker.warm). Keeps each file's uid. The editor reimports them on its next scan.
## Run: godot --path . res://tests/reimport_goon_layers_as_image.tscn   (then focus / open the editor)

const DIR := "res://art/chr/goon_kit"


func _ready() -> void:
	var n := 0
	var skipped := 0
	for path in _imports(DIR):
		var old := FileAccess.get_file_as_string(path)
		if old.contains('importer="image"'):
			skipped += 1
			continue
		var uid := _field(old, "uid")
		var src := _field(old, "source_file")
		var dest := "res://.godot/imported/%s-%s.image" % [src.get_file(), src.md5_text()]
		var text := '[remap]\n\nimporter="image"\ntype="Image"\nuid="%s"\npath="%s"\n\n[deps]\n\nsource_file="%s"\ndest_files=["%s"]\n\n[params]\n\n' % [uid, dest, src, dest]
		var f := FileAccess.open(path, FileAccess.WRITE)
		f.store_string(text)
		f.close()
		n += 1
	print("REIMPORT rewrote %d .import files (%d already Image)" % [n, skipped])
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	var lf := FileAccess.open("res://tests/_out/reimport_goon_layers.txt", FileAccess.WRITE)
	lf.store_string("rewrote %d, already image %d" % [n, skipped])
	lf.close()
	get_tree().quit()


func _imports(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_imports(dir + "/" + d))
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".png.import"):
			out.append(dir + "/" + f)
	return out


func _field(text: String, key: String) -> String:
	var i := text.find(key + '="')
	var a := i + key.length() + 2
	return text.substr(a, text.find('"', a) - a)
