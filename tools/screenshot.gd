extends SceneTree
## Скриншот сцены. Запуск с рендером (не headless):
##   godot --path . -s tools/screenshot.gd -- <scene> <out.png>

const FRAMES := 3


func _initialize() -> void:
	capture()


func capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		printerr("использование: -- <scene> <out.png>")
		quit(1)
		return
	if DisplayServer.get_name() == "headless":
		printerr("скриншот невозможен в headless-режиме")
		quit(1)
		return
	var packed := load(args[0]) as PackedScene
	if packed == null:
		printerr("не удалось загрузить сцену: ", args[0])
		quit(1)
		return
	root.add_child(packed.instantiate())
	for i: int in FRAMES:
		await process_frame
	await RenderingServer.frame_post_draw
	var out := args[1]
	DirAccess.make_dir_recursive_absolute(out.get_base_dir())
	var err := root.get_texture().get_image().save_png(out)
	if err != OK:
		printerr("не удалось сохранить %s: %s" % [out, error_string(err)])
		quit(1)
		return
	print("скриншот сохранён: ", out)
	quit(0)
