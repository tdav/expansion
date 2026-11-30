extends Node
## Скриншоты боевой панели (W30) в docs/shots/battle_panel/: режимы, размеры окна, крайние масштабы.
## Имя файла: <случай>_<ширина>x<высота>_<масштаб>_<метка>.png. Нужен рендер:
##   godot --path . -s tools/run_node.gd -- res://tools/battle_panel_shots.gd <метка> [случай ...]
## Настройки игрока не сохраняются: меняются только в памяти.

const DIR := "res://docs/shots/battle_panel/"
const PLAY_TIME := 2.0  # с настоящего времени на ускорении PLAY_SCALE — чтобы числа разошлись
const PLAY_SCALE := 6.0
const CAMPAIGN := "res://data/levels/campaign/c11.json"
const TUTORIAL := "res://scenes/tutorial/Tutorial.tscn"
## Случай -> [режим сцены, окна, масштабы].
const WINDOWS: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(2000, 730)]
const CASES: Dictionary = {
	"goals": [[0, 1, 2], [1.0]],
	"teams6": [[0, 1, 2], [1.0, 1.5]],
	"fog_teams": [[0], [1.0, 1.5]],
	"conquest": [[1], [1.0]],
	"colorblind": [[0], [1.0]],
	"tutorial": [[0, 2], [1.0, 1.5]],
	"tutorial6": [[0, 2], [1.0, 1.5]],
	"paused": [[0], [1.5]],
	"upgrade": [[0], [1.0, 1.5]],
	"result": [[0], [1.5]],
}

var tag: String = "after"


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("скриншот невозможен в headless-режиме")
		get_tree().quit(1)
		return
	var args := OS.get_cmdline_user_args()
	if args.size() > 1:
		tag = args[1]
	var only := args.slice(2)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	SettingsService.fullscreen = false
	SettingsService.match_log = false
	for case: String in CASES:
		if not only.is_empty() and not only.has(case):
			continue
		for scale: float in CASES[case][1]:
			SettingsService.ui_scale = scale
			SettingsService.apply()
			DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
			for index: int in CASES[case][0]:
				DisplayServer.window_set_size(WINDOWS[index])
				DisplayServer.window_set_position(Vector2i.ZERO)
				for i: int in 5:
					await get_tree().process_frame
				await _shot(case, WINDOWS[index], scale)
	get_tree().quit()


func _random(players: int, teams: Array, fog: Visibility.Mode, mode: SceneRouter.Mode) -> Game:
	var params := MapGen.Params.new()
	params.seed = 7
	params.star_count = 12 * players
	params.player_count = players
	params.map_size = MapGen.SIZES[MapGen.size_for(params.star_count)]
	params.difficulty = PlayerState.Difficulty.NORMAL
	params.teams = PackedInt32Array(teams)
	var game: Game = (load(SceneRouter.GAME_SCENE) as PackedScene).instantiate()
	add_child(game)
	game.setup(MapGen.generate(params), mode, {"fog": fog, "speed": 0.5})
	return game


func _shot(case: String, window: Vector2i, scale: float) -> void:
	SettingsService.colorblind = case == "colorblind"
	var scene: Node = null
	var game: Game = null
	match case:
		"goals":
			game = (load(SceneRouter.GAME_SCENE) as PackedScene).instantiate()
			add_child(game)
			game.setup(LevelIO.load_file(CAMPAIGN)["level"], SceneRouter.Mode.CAMPAIGN, {"speed": 0.5})
		"tutorial":
			scene = (load(TUTORIAL) as PackedScene).instantiate()
			add_child(scene)
			game = scene.get("game")
		"tutorial6":
			scene = (load(TUTORIAL) as PackedScene).instantiate()
			add_child(scene)
			scene.call("_open", "res://data/tutorial/special.json", TutorialController.SPECIAL_STEP)
			game = scene.get("game")
			var controller: TutorialController = scene.get("controller")
			controller.hint.text = controller.hints[StarState.Kind.BLOCKER]
		"fog_teams":
			game = _random(6, [1, 2, 1, 2, 1, 2], Visibility.Mode.ON, SceneRouter.Mode.RANDOM)
		"conquest":
			game = _random(6, [1, 1, 1, 2, 2, 2], Visibility.Mode.OFF, SceneRouter.Mode.CONQUEST)
		_:
			game = _random(6, [1, 1, 1, 2, 2, 2], Visibility.Mode.OFF, SceneRouter.Mode.RANDOM)
	if scene == null:
		scene = game
	if not case.begins_with("tutorial"):
		Engine.time_scale = PLAY_SCALE
		await get_tree().create_timer(PLAY_TIME, true, false, true).timeout
		Engine.time_scale = 1.0
	game.set_process(false)
	game.controllers.process_mode = Node.PROCESS_MODE_DISABLED
	match case:
		"paused":
			game.set_paused(true)
		"result":
			game.finish(2)
			await get_tree().create_timer(Game.RESULT_DELAY + 0.5).timeout
		"upgrade":
			# самая правая звезда становится своей: её меню и тултип — вплотную к панели
			var right: StarState = game.sim.stars[0]
			for star: StarState in game.sim.stars:
				if star.pos.x > right.pos.x:
					right = star
			right.owner = game.local_player_id
			game.upgrade_menu.open(right.id)
	game.refresh_views()
	game.hud.scoreboard.refresh()
	for i: int in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var out := "%s%s_%dx%d_%d_%s.png" % [DIR, case, window.x, window.y, roundi(scale * 100.0), tag]
	var err := get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(out))
	if err != OK:
		printerr("не удалось сохранить %s: %s" % [out, error_string(err)])
	else:
		print("скриншот сохранён: ", out)
	scene.free()
	SettingsService.colorblind = false
