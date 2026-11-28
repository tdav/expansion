extends Node
## Скриншоты таблички игроков (W19-A) в docs/shots/scoreboard/, суффикс — размер окна.
## Нужен рендер:
##   godot --path . --resolution 1280x720 -s tools/run_node.gd -- res://tools/scoreboard_shots.gd
##   godot --path . --resolution 1600x900 -s tools/run_node.gd -- res://tools/scoreboard_shots.gd
## Настройки игрока не сохраняются: режим дальтоников подменяется только в памяти.

const DIR := "res://docs/shots/scoreboard/"
const PLAY_TIME := 3.0  # с настоящего времени на ускорении PLAY_SCALE — чтобы числа разошлись
const PLAY_SCALE := 6.0


func _ready() -> void:
	if DisplayServer.get_name() == "headless":
		printerr("скриншот невозможен в headless-режиме")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var colorblind := SettingsService.colorblind
	SettingsService.colorblind = false
	await _shot("players_2", 2, [], Visibility.Mode.OFF)
	await _shot("players_6", 6, [], Visibility.Mode.OFF, true)
	await _shot("teams", 6, [1, 1, 1, 2, 2, 2], Visibility.Mode.OFF)
	await _shot("fog", 6, [], Visibility.Mode.ON)
	await _shot("fog_teams", 4, [1, 2, 1, 2], Visibility.Mode.ON)
	SettingsService.colorblind = true
	await _shot("colorblind", 6, [1, 1, 1, 2, 2, 2], Visibility.Mode.OFF, true)
	SettingsService.colorblind = colorblind
	get_tree().quit()


## knock_out — выбить последнего игрока, чтобы на снимке была серая строка.
func _shot(file: String, players: int, teams: Array, fog: Visibility.Mode, knock_out: bool = false) -> void:
	var params := MapGen.Params.new()
	params.seed = 7
	params.star_count = 12 * players
	params.player_count = players
	params.map_size = MapGen.SIZES[MapGen.size_for(params.star_count)]
	params.difficulty = PlayerState.Difficulty.NORMAL
	params.teams = PackedInt32Array(teams)
	var game: Game = (load(SceneRouter.GAME_SCENE) as PackedScene).instantiate()
	add_child(game)
	game.setup(MapGen.generate(params), SceneRouter.Mode.RANDOM, {"fog": fog})
	Engine.time_scale = PLAY_SCALE
	await get_tree().create_timer(PLAY_TIME, true, false, true).timeout
	Engine.time_scale = 1.0
	game.set_process(false)
	game.controllers.process_mode = Node.PROCESS_MODE_DISABLED
	if knock_out:
		for star: StarState in game.sim.stars:
			if star.owner == players:
				star.owner = 0
		game.sim.fleets.assign(game.sim.fleets.filter(
				func(f: FleetState) -> bool: return f.owner != players))
	game.refresh_views()
	game.hud.scoreboard.refresh()
	for i: int in 4:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var size := get_window().size
	var out := "%s%s_%dx%d.png" % [DIR, file, size.x, size.y]
	var err := get_viewport().get_texture().get_image().save_png(ProjectSettings.globalize_path(out))
	if err != OK:
		printerr("не удалось сохранить %s: %s" % [out, error_string(err)])
	else:
		print("скриншот сохранён: ", out)
	game.free()
