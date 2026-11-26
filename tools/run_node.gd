extends SceneTree
## Запускает инструмент-узел с доступом к автолоадам (в самом -s скрипте их имён нет):
##   godot --path . -s tools/run_node.gd -- res://tools/<инструмент>.gd [аргументы]


func _initialize() -> void:
	start()


func start() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("использование: -- <скрипт узла> [аргументы]")
		quit(1)
		return
	await process_frame
	var script := load(args[0]) as GDScript
	if script == null or not script.can_instantiate():
		printerr("не удалось загрузить: ", args[0])
		quit(1)
		return
	root.add_child(script.new() as Node)
