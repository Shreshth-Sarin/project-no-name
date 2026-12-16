extends Node
## Reset Progress check (Dec 14): open Settings from the map, press RESET PROGRESS twice (arm + confirm), then
## keep the game running and use it (map, a level) to catch errors that follow the wipe.
## Log: res://tests/_out/reset_check.txt. Restores your save afterwards.

var _lines := PackedStringArray()
var fails := 0
var main


func _p(t: String) -> void:
	print(t)
	_lines.append(t)
	DirAccess.make_dir_recursive_absolute("res://tests/_out")
	var f := FileAccess.open("res://tests/_out/reset_check.txt", FileAccess.WRITE)
	if f:
		f.store_string("\n".join(_lines))
		f.close()


func _ready() -> void:
	var keep: Dictionary = GameData.save.duplicate(true)
	GameData.save["world"]["usa"] = 3
	GameData.save["cash"] = 1234
	main = load("res://scenes/main.tscn").instantiate()
	add_child(main)
	await _wait(1.0)
	_p("RESET where=%s menus=%s" % [main.where, main.menus != null])
	main.menus.open_settings("")
	await _wait(0.3)
	var btn: Button = null
	for b in main.menus.find_children("*", "Button", true, false):
		if (b as Button).text == "RESET PROGRESS":
			btn = b
	if btn == null:
		_fail("no RESET PROGRESS button")
	else:
		btn.pressed.emit()
		await _wait(0.2)
		_p("RESET after 1st press: '%s'" % btn.text)
		btn.pressed.emit()
		await _wait(0.5)
		_p("RESET after 2nd press: '%s' world=%s cash=%s" % [btn.text if is_instance_valid(btn) else "freed", GameData.save["world"], GameData.save["cash"]])
		if GameData.beaten("usa") != 0 or int(GameData.save["cash"]) != 0:
			_fail("progress not wiped")
	main.menus.close()
	main.show_map("globe")
	await _wait(2.0)
	_p("RESET map ok, where=%s" % main.where)
	main.start_level("usa", 1, 0)
	await _wait(2.0)
	_p("RESET level ok, where=%s" % main.where)
	GameData.save = keep
	GameData.write_save()
	_p("RESET_DONE fails=%d" % fails)
	get_tree().quit(1 if fails > 0 else 0)


func _fail(m: String) -> void:
	fails += 1
	_p("RESET FAIL " + m)


func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout
