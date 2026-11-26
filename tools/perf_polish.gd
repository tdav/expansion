extends Node
## Замер FPS в настоящей игровой сцене (нужен рендер): карта MapGen на 60 звёзд, 4 ИИ Hard,
## не меньше 3000 кораблей в партии. Лог — build/perf_polish.log, exit 1 при FPS ниже порога.
##   godot --path . -s tools/run_node.gd -- res://tools/perf_polish.gd

const LOG := "res://build/perf_polish.log"
const WARMUP := 3.0
const SAMPLE := 60.0
const MIN_FPS := 58.0
const MIN_SHIPS := 3000

var game: Game
var lines: PackedStringArray = []
var map_seed: int = 1
var time: float = 0.0
var next_report: float = 1.0
var frames: int = 0
var worst_frame: float = 0.0
var min_fps: float = INF
var captures: int = 0
var low_ships: int = 1000000


func _ready() -> void:
	_start_game()
	get_tree().process_frame.connect(_keep_local_alive)


func _start_game() -> void:
	if game != null:
		game.queue_free()
	var params := MapGen.Params.new()
	params.seed = map_seed
	params.star_count = 60
	params.player_count = 4
	params.map_size = Vector2i(2560, 1440)
	params.difficulty = PlayerState.Difficulty.HARD
	params.human_players = 0
	var level := MapGen.generate(params)
	game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(level, SceneRouter.Mode.RANDOM, {})
	game.sim.star_captured.connect(func(_s: int, _o: int, _n: int) -> void: captures += 1)
	_line("карта seed=%d: звёзд %d, игроков %d, ИИ Hard %d" % [map_seed, game.sim.stars.size(),
			game.sim.players.size(),
			game.sim.players.filter(func(p: PlayerState) -> bool: return p.is_ai).size()])


## Игра заканчивается, когда выбывает локальный игрок, а тут все — боты: переключаемся на живого.
func _keep_local_alive() -> void:
	if game.sim.is_alive(game.local_player_id):
		return
	for player: PlayerState in game.sim.players:
		if game.sim.is_alive(player.id):
			game.local_player_id = player.id
			return


func _process(delta: float) -> void:
	time += delta
	if game.state == Game.State.VICTORY or game.state == Game.State.DEFEAT:
		map_seed += 1
		_start_game()
		return
	var ships := _ships()
	if ships < MIN_SHIPS:
		_top_up(MIN_SHIPS + 400 - ships)
		ships = _ships()
	if time < WARMUP:
		return
	frames += 1
	worst_frame = maxf(worst_frame, delta / Engine.time_scale)
	low_ships = mini(low_ships, ships)
	if time - WARMUP < next_report:
		return
	next_report += 1.0
	var fps := Performance.get_monitor(Performance.TIME_FPS)
	min_fps = minf(min_fps, fps)
	_line("t=%2.0f с  FPS %3.0f  process %.2f мс  draw calls %d  кораблей %d  флотов %d  точек %d  захватов %d" % [
			time - WARMUP, fps, Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
			int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)), ships,
			game.sim.fleets.size(), game.fleet_layer.dots_drawn, captures])
	if time - WARMUP >= SAMPLE:
		_finish()


func _ships() -> int:
	var total := 0
	for star: StarState in game.sim.stars:
		total += floori(star.ships) if star.owner != 0 else 0
	for fleet: FleetState in game.sim.fleets:
		total += fleet.count
	return total


## Добавляет корабли поровну на звёзды игроков, чтобы нагрузка не падала после боёв.
func _top_up(amount: int) -> void:
	var owned := game.sim.stars.filter(func(s: StarState) -> bool: return s.owner != 0)
	for star: StarState in owned:
		star.ships += ceilf(float(amount) / owned.size())


func _finish() -> void:
	var average := frames / (time - WARMUP)
	var passed := min_fps >= MIN_FPS and average >= MIN_FPS
	_line("PERF %s: %.0f с, средний FPS %.1f, минимум Performance.TIME_FPS %.0f (порог %.0f), худший кадр %.1f мс, кораблей не меньше %d, захватов %d" % [
			"OK" if passed else "FAIL", time - WARMUP, average, min_fps, MIN_FPS, worst_frame * 1000.0,
			low_ships, captures])
	_line("GPU %s, монитор %.0f Гц, vsync %d" % [RenderingServer.get_video_adapter_name(),
			DisplayServer.screen_get_refresh_rate(), DisplayServer.window_get_vsync_mode()])
	var file := FileAccess.open(LOG, FileAccess.WRITE)
	file.store_string("\n".join(lines) + "\n")
	file.close()
	set_process(false)
	get_tree().quit(0 if passed else 1)


func _line(text: String) -> void:
	lines.append(text)
	print(text)
