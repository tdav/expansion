extends Node
## Снимки автопутей (нужен рендер):
##   godot --path . -s tools/run_node.gd -- res://tools/waypoint_shots.gd
## Пишет docs/shots/waypoints/: карта 1280×720 и 1600×900, то же для дальтоников, крупный план.
## У игрока 1 — ближние к дому звёзды, автопути со всех на самую дальнюю из них; одна звезда
## смотрит на вражескую за нейтральной: пути нет, линия бледная.

const DIR := "res://docs/shots/waypoints/"
const OWNED := 12

var game: Game
var target_id: int = -1


func _ready() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var params := MapGen.Params.new()
	params.seed = 5
	params.star_count = 60
	params.player_count = 4
	params.human_players = 0
	params.map_size = MapGen.SIZES[MapGen.size_for(60)]
	var level := MapGen.generate(params)
	var was: bool = SettingsService.colorblind
	for colorblind: bool in [false, true]:
		SettingsService.colorblind = colorblind  # без save: настройки пользователя не меняются
		for size: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 900)]:
			get_window().size = size
			_game(level)
			var suffix := "%dx%d%s" % [size.x, size.y, "_colorblind" if colorblind else ""]
			await _save("map_%s.png" % suffix)
			var target := game.sim.star_by_id(target_id)
			game.camera.user_moved = true
			game.camera.target_zoom = 1.1
			game.camera.target_position = target.pos
			game.camera.settle()
			await _save("close_%s.png" % suffix)
	SettingsService.colorblind = was
	get_tree().quit()


func _game(level: LevelData) -> void:
	if game != null:
		game.free()
	game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(level, SceneRouter.Mode.RANDOM, {"fog": Visibility.Mode.OFF})
	game.controllers.process_mode = Node.PROCESS_MODE_DISABLED
	game.set_process(false)
	var home := game.sim.stars.filter(func(s: StarState) -> bool: return s.owner == 1)[0] as StarState
	var near := game.sim.stars.duplicate()
	near.sort_custom(func(a: StarState, b: StarState) -> bool:
			return a.pos.distance_to(home.pos) < b.pos.distance_to(home.pos))
	for i: int in OWNED:
		(near[i] as StarState).owner = 1
	var mine := _mine()
	var target := near[OWNED - 1] as StarState
	target_id = target.id
	for star: StarState in mine:
		if star != target:
			star.waypoint_target = target.id
	# бледный: цель — чужая звезда, до которой своих звёзд нет
	var enemy := game.sim.stars.filter(func(s: StarState) -> bool: return s.owner > 1)[0] as StarState
	mine[1].waypoint_target = enemy.id
	game.camera.fit()


func _mine() -> Array:
	return game.sim.stars.filter(func(s: StarState) -> bool: return s.owner == 1)


func _save(file: String) -> void:
	for i: int in 4:
		game.refresh_views()
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var err := get_viewport().get_texture().get_image().save_png(DIR + file)
	if err != OK:
		push_error("не удалось сохранить %s: %s" % [file, error_string(err)])
	print("скриншот: ", DIR + file)
