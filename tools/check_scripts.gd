extends SceneTree
## Компилирует все переданные скрипты: godot --headless --path . -s tools/check_scripts.gd -- res://a.gd ...
## Вместо `--check-only -s <file>`: тот не регистрирует автолоады и ложно падает на Events и др.


func _initialize() -> void:
	check()


func check() -> void:
	await process_frame  # автолоады уже в дереве
	var paths := OS.get_cmdline_user_args()
	var bad := PackedStringArray()
	for path: String in paths:
		var script := load(path) as Script
		if script == null or not script.can_instantiate():
			bad.append(path)
	if paths.is_empty() or not bad.is_empty():
		printerr("CHECK FAIL: ", bad)
		quit(1)
		return
	print("CHECK OK: %d" % paths.size())
	quit(0)
