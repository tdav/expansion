extends "res://tools/perf_polish.gd"
## Замер FPS как perf_polish, но на Balance.MAX_STARS звёздах с 6 ИИ Hard. Лог — build/perf_polish.log.
##   godot --path . -s tools/run_node.gd -- res://tools/perf_200.gd   (PERF_FOG=off — без тумана, PERF_TEAMS=3v3 — команды)
## PERF_PROD=on — на всех звёздах производство 3-го уровня; PERF_ZOOM=0.6 — держать зум (от 0.6 вид полный, без LOD).


func _keep_local_alive() -> void:
	super()
	if OS.get_environment("PERF_PROD") == "on":
		for star: StarState in game.sim.stars:
			star.upgrade = StarState.Upgrade.PROD
			star.upgrade_level = Balance.UPGRADE_COST.size() - 1
	var zoom := OS.get_environment("PERF_ZOOM").to_float()
	# цель камеры, а не сам zoom: иначе камера тянет масштаб обратно к target_zoom, и окно замера дрожит
	if zoom > 0.0 and game.camera.target_zoom != zoom:
		game.camera.user_moved = true
		game.camera.target_zoom = zoom
		game.camera.settle()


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
	if OS.get_environment("PERF_TEAMS") == "3v3":
		params.teams = PackedInt32Array([1, 1, 1, 2, 2, 2])
	var began := Time.get_ticks_usec()
	var level := MapGen.generate(params)
	_line("генерация %.0f мс" % ((Time.get_ticks_usec() - began) / 1000.0))
	game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(level, SceneRouter.Mode.RANDOM, {"fog": _fog_mode()})
	game.sim.star_captured.connect(func(_s: int, _o: int, _n: int) -> void: captures += 1)
	_line("туман войны %s" % ("включён" if game.fog != null else "выключен"))
	_line("команды: %s" % str(game.sim.players.map(func(x: PlayerState) -> int: return x.team)))
	_line("карта seed=%d: звёзд %d, игроков %d, ИИ Hard %d" % [map_seed, game.sim.stars.size(),
			game.sim.players.size(),
			game.sim.players.filter(func(p: PlayerState) -> bool: return p.is_ai).size()])
