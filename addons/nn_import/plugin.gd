@tool
extends EditorPlugin
# Registers the NO NAME post-import step for every 3D scene import (.glb).
# Also reimports every .glb under res://art once whenever IMPORT_VERSION changes, because editing
# nn_scene_post_import.gd does not reimport anything by itself. Bump IMPORT_VERSION with every change to the rules.
#   1 = first rules (nearest + mipmaps, lights, box colliders)
#   2 = 2026-12-03: PS2 surface shader (vertex snap, Lambert)

const IMPORT_VERSION := 2

var _post: EditorScenePostImportPlugin


func _enter_tree() -> void:
	_post = preload("res://addons/nn_import/nn_scene_post_import.gd").new()
	add_scene_post_import_plugin(_post)
	_reimport_if_rules_changed.call_deferred()


func _exit_tree() -> void:
	remove_scene_post_import_plugin(_post)
	_post = null


func _reimport_if_rules_changed() -> void:
	var settings := EditorInterface.get_editor_settings()
	if settings.get_project_metadata("nn_import", "rules_version", 0) == IMPORT_VERSION:
		return
	var fs := EditorInterface.get_resource_filesystem()
	while fs.is_scanning():
		await get_tree().process_frame
	var files := PackedStringArray()
	_find_glb("res://art", files)
	print("NN Import: rules v%d — reimporting %d .glb files" % [IMPORT_VERSION, files.size()])
	if files.size() > 0:
		fs.reimport_files(files)
	settings.set_project_metadata("nn_import", "rules_version", IMPORT_VERSION)


func _find_glb(dir_path: String, out: PackedStringArray) -> void:
	var d := DirAccess.open(dir_path)
	if d == null:
		return
	for f in d.get_files():
		if f.get_extension() == "glb":
			out.append(dir_path.path_join(f))
	for sub in d.get_directories():
		_find_glb(dir_path.path_join(sub), out)
