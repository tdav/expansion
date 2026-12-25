extends Node
## Что ест кадр: сцена стоит, слои выключаются по очереди на HOLD с, печатается среднее время кадра
## и время GPU (RenderingServer.viewport_get_measured_render_time_gpu). Vsync выключен.
## Лог дописывается в build/perf_layers.log, метка строк — PERF_TAG (например, «до» и «после»).
##   $env:PERF_SIZE='1600x900'; godot --path . --position 6000,4000 --audio-driver Dummy -s tools/run_node.gd -- res://tools/perf_layers.gd
## PERF_SIZE — окно в настоящих пикселях: на экране с масштабом 150 % --resolution 1600x900 даёт 2560×1440.
## PERF_SCENE=galaxy — экран галактики «Завоевания» вместо боя на 120 звёздах.

const HOLD := 4.0
const WARMUP := 1.0
const LOG := "res://build/perf_layers.log"
const GALAXY_SCENE := "res://scenes/menus/ConquestGalaxy.tscn"

var game: Game
var screen: GalaxyScreen
var clock: float = 0.0
var frames: int = 0
var step: int = -1
var spent: float = 0.0
var gpu: float = 0.0  # мс GPU за кадр, если рендерер умеет мерить
var steps: Array[String] = []
var hidden: Array[CanvasItem] = []
var hidden_layers: Array[CanvasLayer] = []
var real_path: String = ""
var real_galaxy: Galaxy


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	# --resolution на экране с масштабом 150 % даёт окно больше заказанного: размер в пикселях — PERF_SIZE=1600x900
	var wanted := OS.get_environment("PERF_SIZE").split("x")
	if wanted.size() == 2:
		get_window().size = Vector2i(wanted[0].to_int(), wanted[1].to_int())
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if OS.get_environment("PERF_SCENE") == "galaxy":
		steps = ["всё", "без фона", "без спирали", "только фон", "пусто", "всё ещё раз"]
		real_path = ConquestService.path
		real_galaxy = ConquestService.galaxy
		ConquestService.path = "user://perf_layers.json"
		var galaxy := Galaxy.create(7, 4, PackedInt32Array([1, 1, 2, 2]), PlayerState.Difficulty.NORMAL,
				MapGen.Specials.FEW, Visibility.Mode.OFF)
		ConquestService.galaxy = galaxy
		ConquestService.last_battle = {}
		screen = (load(GALAXY_SCENE) as PackedScene).instantiate()
		add_child(screen)
		return
	steps = ["всё", "без фона", "без свечения звёзд", "только фон", "пусто", "всё ещё раз"]
	var params := MapGen.Params.new()
	params.seed = 1
	params.star_count = 120
	params.player_count = 4
	params.map_size = MapGen.SIZES[MapGen.size_for(120)]
	params.difficulty = PlayerState.Difficulty.HARD
	params.human_players = 0
	game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(MapGen.generate(params), SceneRouter.Mode.RANDOM, {"fog": Visibility.Mode.OFF})
	var bots: Array[AI] = []
	for player: PlayerState in game.sim.players:
		bots.append(AI.new(player.id, player.difficulty, player.aggression, player.id))
	for i: int in 700:
		for bot: AI in bots:
			for command: Dictionary in bot.think(game.sim, 0.1):
				game.sim.apply_command(command)
		game.sim.step(0.1)
	var mine: Array[StarState] = game.sim.stars.filter(func(s: StarState) -> bool: return s.owner == game.local_player_id)
	for star: StarState in mine:
		star.waypoint_target = mine[0].id if star != mine[0] else -1
	game.camera.user_moved = true
	game.camera.target_zoom = 0.6
	game.camera.target_position = Vector2(params.map_size) / 2.0
	game.camera.settle()
	game.refresh_views(0.1)
	game.set_process(false)
	for node: Node in game.find_children("*", "AIDriver", true, false):
		node.set_process(false)


func _process(delta: float) -> void:
	clock += delta
	if step >= 0 and clock > WARMUP:
		frames += 1
		spent += delta
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
	if clock < HOLD and (step >= 0 or clock < WARMUP):
		return
	if step >= 0:
		var size := get_window().size
		var line := "%s\t%s\t%dx%d\t%-20s %6.2f мс  GPU %5.2f мс  FPS %5.0f  draw %d" % [OS.get_environment("PERF_TAG"),
				"galaxy" if screen != null else "battle", size.x, size.y, steps[step], spent / frames * 1000.0,
				gpu / frames,
				frames / spent, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))]
		print(line)
		DirAccess.make_dir_recursive_absolute(LOG.get_base_dir())
		var file := FileAccess.open(LOG, FileAccess.READ_WRITE if FileAccess.file_exists(LOG) else FileAccess.WRITE)
		file.seek_end()
		file.store_line(line)
		file.close()
	step += 1
	clock = 0.0
	frames = 0
	spent = 0.0
	gpu = 0.0
	for item: CanvasItem in hidden:
		item.visible = true
	for layer: CanvasLayer in hidden_layers:
		layer.visible = true
	hidden.clear()
	hidden_layers.clear()
	if step >= steps.size():
		if screen != null:
			ConquestService.path = real_path
			ConquestService.galaxy = real_galaxy
			ConquestService.last_battle = {}
			DirAccess.remove_absolute("user://perf_layers.json")
		get_tree().quit()
		return
	var name := steps[step]
	var only_back := name == "только фон" or name == "пусто"
	var background: Background = screen.background if screen != null else game.background
	if name == "без фона" or name == "пусто":
		hidden_layers.append(background)
	if screen != null:
		if name == "без спирали" or only_back:
			hidden.append(screen.backdrop)
		if only_back:
			hidden.append(screen.view)
			hidden_layers.append(screen.ui)
	else:
		if name == "без свечения звёзд" or only_back:
			for view: StarView in game.star_views.values():
				hidden.append(view.glow)
				if only_back:
					hidden.append(view)
		if only_back:
			hidden.append(game.lane_view)
			for node: Node in [game.overlay, game.fleet_layer, game.hud]:
				if node is CanvasLayer:
					hidden_layers.append(node as CanvasLayer)
				else:
					hidden.append(node as CanvasItem)
	for item: CanvasItem in hidden:
		item.visible = false
	for layer: CanvasLayer in hidden_layers:
		layer.visible = false
