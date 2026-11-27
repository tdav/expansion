extends "res://tools/perf_polish.gd"
## Замер FPS как perf_polish, но на Balance.MAX_STARS звёздах с 6 ИИ Hard. Лог — build/perf_polish.log.
##   godot --path . -s tools/run_node.gd -- res://tools/perf_200.gd   (PERF_FOG=off — без тумана)


func _start_game() -> void:
	if game != null:
		game.queue_free()
	var params := MapGen.Params.new()
	params.seed = map_seed
	params.star_count = Balance.MAX_STARS
	params.player_count = Balance.MAX_PLAYERS
	params.map_size = MapGen.SIZES[MapGen.size_for(Balance.MAX_STARS)]
	params.difficulty = PlayerState.Difficulty.HARD
	params.human_players = 0
	var began := Time.get_ticks_usec()
	var level := MapGen.generate(params)
	_line("генерация %.0f мс" % ((Time.get_ticks_usec() - began) / 1000.0))
	game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	# PERF_FOG=off — тот же замер без тумана войны
	var fog := Visibility.Mode.OFF if OS.get_environment("PERF_FOG") == "off" else Visibility.Mode.AUTO
	game.setup(level, SceneRouter.Mode.RANDOM, {"fog": fog})
	game.sim.star_captured.connect(func(_s: int, _o: int, _n: int) -> void: captures += 1)
	_line("туман войны %s" % ("включён" if game.fog != null else "выключен"))
	_line("карта seed=%d: звёзд %d, игроков %d, ИИ Hard %d" % [map_seed, game.sim.stars.size(),
			game.sim.players.size(),
			game.sim.players.filter(func(p: PlayerState) -> bool: return p.is_ai).size()])
