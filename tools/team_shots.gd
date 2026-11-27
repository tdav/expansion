extends Node
## Скриншоты команд (нужен рендер): лобби и «Случайная битва» 3 на 3, партия 3 на 3 (обычный вид
## и для дальтоников) и экран победы команды. Пишет docs/shots/teams_*.png.
##   godot --path . -s tools/run_node.gd -- res://tools/team_shots.gd

const DIR := "res://docs/shots/"
const STEP := 0.1


func _ready() -> void:
	var names: Array[String] = ["Хост", "Анна", "Борис"]
	NetSession.player_id = "m0"
	NetSession.room = {"id": "r", "name": "3 на 3", "hostId": "m0", "members": range(3).map(
			func(i: int) -> Dictionary: return {"id": "m%d" % i, "name": names[i]})}
	var lobby: Control = (load("res://scenes/menus/net/NetLobby.tscn") as PackedScene).instantiate()
	add_child(lobby)
	(lobby.get("players_box") as SpinBox).value = 6
	(lobby.get("seed_box") as SpinBox).value = 11
	(lobby.get("team_option") as OptionButton).select(1)
	lobby.set("choices", {4: 1, 5: 1, 6: 1})
	lobby.call("update_map")
	await _save("teams_lobby.png")
	lobby.queue_free()
	var battle: Control = (load("res://scenes/menus/RandomBattle.tscn") as PackedScene).instantiate()
	add_child(battle)
	(battle.get("players_box") as SpinBox).value = 6
	(battle.get("seed_box") as SpinBox).value = 11
	(battle.get("team_option") as OptionButton).select(1)
	battle.call("generate")
	await _save("teams_random.png")
	battle.queue_free()

	var colorblind := SettingsService.colorblind
	for blind: bool in [false, true]:
		SettingsService.colorblind = blind
		var game := _game()
		_play(game, 45.0)
		game.input_controller.mouse_pos = Vector2(-1000.0, -1000.0)
		await _save("teams_match_colorblind.png" if blind else "teams_match.png", game)
		if not blind:
			# отдать победу первой команде
			for star: StarState in game.sim.stars:
				if game.sim.team_of(star.owner) == 2:
					star.owner -= 3
			game.sim.fleets.clear()
			game.set_process(true)
			game.controllers.process_mode = Node.PROCESS_MODE_DISABLED
			game.advance(STEP)
			await get_tree().create_timer(Game.RESULT_DELAY + 1.0).timeout
			await _save("teams_victory.png", game)
		game.queue_free()
		await get_tree().process_frame
	SettingsService.colorblind = colorblind
	NetSession.room = {}
	get_tree().quit()


func _game() -> Game:
	var params := MapGen.Params.new()
	params.seed = 11
	params.player_count = 6
	params.star_count = Balance.DEFAULT_STARS[6]
	params.map_size = MapGen.SIZES[Balance.DEFAULT_MAP_SIZE[6]]
	params.human_players = 0
	params.difficulty = PlayerState.Difficulty.HARD
	params.teams = PackedInt32Array([1, 1, 1, 2, 2, 2])
	var game: Game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(MapGen.generate(params), SceneRouter.Mode.RANDOM, {})
	game.controllers.process_mode = Node.PROCESS_MODE_DISABLED
	game.set_process(false)
	return game


## Партия всех шести ботов на seconds игрового времени.
func _play(game: Game, seconds: float) -> void:
	var bots: Array[AI] = []
	for player: PlayerState in game.sim.players:
		bots.append(AI.new(player.id, player.difficulty, player.aggression, player.id))
	var passed := 0.0
	while passed < seconds and not game.sim.is_over:
		for bot: AI in bots:
			for command: Dictionary in bot.think(game.sim, STEP):
				game.sim.apply_command(command)
		game.sim.step(STEP)
		passed += STEP


func _save(file: String, game: Game = null) -> void:
	for i: int in 4:
		if game != null:
			game.refresh_views(1.0)
			game.overlay.popups.clear()  # партия сыграна разом: надписи захватов не успели погаснуть
		await get_tree().process_frame
	await get_tree().create_timer(1.5).timeout  # гаснут вспышки захватов и проявляется экран
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(DIR + file)
	print("сохранён ", file)
