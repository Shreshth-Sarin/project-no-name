@tool
extends EditorPlugin
# Registers the NO NAME post-import step for every 3D scene import (.glb).

var _post: EditorScenePostImportPlugin


func _enter_tree() -> void:
	_post = preload("res://addons/nn_import/nn_scene_post_import.gd").new()
	add_scene_post_import_plugin(_post)


func _exit_tree() -> void:
	remove_scene_post_import_plugin(_post)
	_post = null
