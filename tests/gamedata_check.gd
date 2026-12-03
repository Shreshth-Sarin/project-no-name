extends Node
# GameData check: prints settings/save state and the input map, writes both files, waits 4 s (so the MCP can read
# the output), then quits. Run: run_project(scene = "res://tests/gamedata_check.tscn").

func _ready() -> void:
	print("GDCHECK cfg parry_window=%s fov=%s stance_mode=%s" % [GameData.cfg_get("parry_window"), GameData.cfg_get("fov"), GameData.cfg_get("stance_mode")])
	GameData.cfg_set("fov", 999)   # must clamp to 105
	print("GDCHECK clamp fov 999 -> %s" % GameData.cfg_get("fov"))
	GameData.cfg_set("fov", 80)
	print("GDCHECK save cash=%s unlocked=%s" % [GameData.save.cash, GameData.save.unlocked])
	GameData.write_save()
	print("GDCHECK files cfg=%s save=%s dir=%s" % [FileAccess.file_exists(GameData.CFG_PATH), FileAccess.file_exists(GameData.SAVE_PATH), OS.get_user_data_dir()])
	var acts := InputMap.get_actions().filter(func(a): return not String(a).begins_with("ui_"))
	print("GDCHECK actions %d: %s" % [acts.size(), str(acts)])
	await get_tree().create_timer(4.0).timeout
	print("GDCHECK_DONE")
	get_tree().quit()
