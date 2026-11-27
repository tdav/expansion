extends Node
## Скриншоты тумана войны (нужен рендер): карта на 200 звёзд — старт, середина партии
## и увиденные раньше звёзды вблизи. Пишет docs/shots/fog_*.png.
##   godot --path . -s tools/run_node.gd -- res://tools/fog_shots.gd

const DIR := "res://docs/shots/"
const STEP := 0.1

var game: Game
var bots: Array[AI] = []


func _ready() -> void:
	var params := MapGen.Params.new()
	params.seed = 3
	params.star_count = Balance.MAX_STARS
	params.player_count = Balance.MAX_PLAYERS
	params.human_players = 0
	params.difficulty = PlayerState.Difficulty.HARD
	params.map_size = MapGen.SIZES[MapGen.size_for(Balance.MAX_STARS)]
	game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(MapGen.generate(params), SceneRouter.Mode.RANDOM, {})
	game.controllers.process_mode = Node.PROCESS_MODE_DISABLED
	game.set_process(false)
	for player: PlayerState in game.sim.players:
		bots.append(AI.new(player.id, player.difficulty, player.aggression, player.id))
	await _save("fog_start.png")

	_play(110.0)
	game.refresh_views()  # камера узнаёт новую открытую область
	game.camera.fit()
	await _save("fog_middle.png")

	# отдать дальнюю от старта половину своих звёзд нейтралу: они и соседи остаются в памяти
	var own: Array = game.sim.stars.filter(func(s: StarState) -> bool: return s.owner == game.local_player_id)
	var home: Vector2 = (own[0] as StarState).pos
	own.sort_custom(func(a: StarState, b: StarState) -> bool:
		return a.pos.distance_squared_to(home) < b.pos.distance_squared_to(home))
	for star: StarState in own.slice(maxi(1, own.size() / 3)):
		star.owner = 0
	game.sim.fleets.clear()
	game.refresh_views(1.0)
	game.camera.fit()
	await _save("fog_memory.png")
	get_tree().quit()


## Партия всех ботов на seconds игрового времени; туман копится по ходу.
func _play(seconds: float) -> void:
	var passed := 0.0
	while passed < seconds and not game.sim.is_over:
		for bot: AI in bots:
			for command: Dictionary in bot.think(game.sim, STEP):
				game.sim.apply_command(command)
		game.sim.step(STEP)
		passed += STEP
		game.fog.update(STEP)


## Несколько кадров: появление в тумане успевает закончиться.
func _save(file: String) -> void:
	for i: int in 4:
		game.refresh_views(FogOfWar.FADE_TIME)
		game.overlay.popups.clear()  # партия сыграна разом: надписи захватов не успели погаснуть
		await get_tree().process_frame
	await get_tree().create_timer(1.5).timeout  # гаснут вспышки захватов
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(DIR + file)
	print("%s: увидено звёзд %d из %d, видно %d, зум %.2f" % [file, game.fog.owners.size(), game.sim.stars.size(),
			game.fog.visible.size(), game.camera.zoom.x])
