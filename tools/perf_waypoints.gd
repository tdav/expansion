extends "res://tools/perf_200.gd"
## Замер FPS с автопутями: 120 звёзд, 4 ИИ Hard. PERF_WP=on — у локального игрока автопути со всех
## его звёзд на первую, off — без автопутей. Лог — build/perf_polish.log (как у perf_polish).
##   $env:PERF_VSYNC='off'; $env:PERF_WP='on'
##   godot --path . --resolution 1600x900 -s tools/run_node.gd -- res://tools/perf_waypoints.gd

const STARS := 120
const PLAYERS := 4


func _keep_local_alive() -> void:
	super()
	if OS.get_environment("PERF_WP") != "on":
		return
	var mine: Array[StarState] = game.sim.stars.filter(
			func(s: StarState) -> bool: return s.owner == game.local_player_id)
	for i: int in mine.size():
		if i > 0 and mine[i].waypoint_target == -1:
			mine[i].waypoint_target = mine[0].id


func _start_game() -> void:
	if game != null:
		game.queue_free()
	var params := MapGen.Params.new()
	params.seed = map_seed
	params.star_count = STARS
	params.player_count = PLAYERS
	params.map_size = MapGen.SIZES[MapGen.size_for(STARS)]
	params.difficulty = PlayerState.Difficulty.HARD
	params.human_players = 0
	var level := MapGen.generate(params)
	game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(level, SceneRouter.Mode.RANDOM, {"fog": _fog_mode()})
	game.sim.star_captured.connect(func(_s: int, _o: int, _n: int) -> void: captures += 1)
	_line("автопути %s; карта seed=%d: звёзд %d, игроков %d" % [OS.get_environment("PERF_WP"), map_seed,
			game.sim.stars.size(), game.sim.players.size()])


func _finish() -> void:
	var count := 0
	for star: StarState in game.sim.stars:
		if star.owner == game.local_player_id and star.waypoint_target != -1:
			count += 1
	_line("автопутей у локального игрока: %d" % count)
	super()
