extends Node
## Снимки группового автопути (нужен рендер):
##   godot --path . -s tools/run_node.gd -- res://tools/group_waypoint_shots.gd
## Пишет docs/shots/waypoints/: group_preview.png — ПКМ зажата на цели, group_set.png — группа → общая цель,
## group_cleared.png — повторный щелчок снял. Команды идут событиями мыши через InputController.

const DIR := "res://docs/shots/waypoints/"
const OWNED := 12

var game: Game


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	get_window().size = Vector2i(1280, 720)
	var params := MapGen.Params.new()
	params.seed = 5
	params.star_count = 60
	params.player_count = 4
	params.human_players = 0
	params.map_size = MapGen.SIZES[MapGen.size_for(60)]
	game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(MapGen.generate(params), SceneRouter.Mode.RANDOM, {"fog": Visibility.Mode.OFF})
	game.controllers.process_mode = Node.PROCESS_MODE_DISABLED
	game.set_process(false)
	var home := game.sim.stars.filter(func(s: StarState) -> bool: return s.owner == 1)[0] as StarState
	var near := game.sim.stars.duplicate()
	near.sort_custom(func(a: StarState, b: StarState) -> bool:
			return a.pos.distance_to(home.pos) < b.pos.distance_to(home.pos))
	var group: Array[int] = []
	var center := Vector2.ZERO
	for i: int in OWNED:
		var star := near[i] as StarState
		star.owner = 1
		center += star.pos / OWNED
		group.append(star.id)
	var target := near[OWNED] as StarState  # ближайшая чужая к группе
	game.camera.user_moved = true
	game.camera.target_zoom = 0.75
	game.camera.target_position = center
	game.camera.settle()
	game.input_controller.select(group)
	_button(target, true)
	await _save("group_preview.png")
	_button(target, false)
	await _save("group_set.png")
	_button(target, true)
	_button(target, false)
	await _save("group_cleared.png")
	get_tree().quit()


func _button(star: StarState, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.position = game.camera.world_to_screen(star.pos)
	event.pressed = pressed
	game.input_controller.handle(event)
	# чтобы подсветка наведения не мешала смотреть автопути
	if not pressed:
		game.input_controller.mouse_pos = Vector2(-100000.0, -100000.0)


func _save(file: String) -> void:
	for i: int in 4:
		game.refresh_views()
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(DIR + file)
	if err != OK:
		push_error("не удалось сохранить %s: %s" % [file, error_string(err)])
	print("скриншот: ", DIR + file)
