extends SceneTree
## Бот-прогон: тупые боты играют до победы на скорости 1x — вдвоём duel.json, вшестером и 3 на 3
## сгенерированную карту.
## Каждые 2 с бот шлёт 100 % с сильнейшей своей звезды в ближайшую достижимую чужую.

const LEVEL_PATH := "res://data/levels/test/duel.json"
const TIME_LIMIT := 600.0  # с игрового времени
const BOT_PERIOD_STEPS := 120  # 2 с


func _initialize() -> void:
	var result := LevelIO.load_file(LEVEL_PATH)
	if not result["ok"]:
		printerr("BOT RUN FAIL: ", result["errors"])
		quit(1)
		return
	var params := MapGen.Params.new()
	params.seed = 1
	params.player_count = Balance.MAX_PLAYERS
	params.star_count = Balance.DEFAULT_STARS[Balance.MAX_PLAYERS]
	params.map_size = MapGen.SIZES[Balance.DEFAULT_MAP_SIZE[Balance.MAX_PLAYERS]]
	var levels: Array[LevelData] = [result["level"] as LevelData, MapGen.generate(params)]
	params.teams = PackedInt32Array([1, 1, 1, 2, 2, 2])
	levels.append(MapGen.generate(params))
	for level: LevelData in levels:
		if not play(level):
			quit(1)
			return
	quit(0)


func play(level: LevelData) -> bool:
	var sim := Sim.from_level(level)
	var steps := 0
	while not sim.is_over and sim.elapsed < TIME_LIMIT:
		if steps % BOT_PERIOD_STEPS == 0:
			for player: PlayerState in sim.players:
				act(sim, player.id)
		sim.step(Balance.FIXED_DT)
		steps += 1
	if sim.winner() == -1:
		printerr("BOT RUN FAIL: игроков %d, нет победителя за %.0f с" % [sim.players.size(), TIME_LIMIT])
		return false
	print("BOT RUN OK: players=%d teams=%s winner=%d elapsed=%.1f moves=%s" % [sim.players.size(), sim.has_teams(),
			sim.winner(), sim.elapsed, str(sim.moves)])
	return true


func act(sim: Sim, player_id: int) -> void:
	var source: StarState = null
	for star: StarState in sim.stars:
		if star.owner == player_id and (source == null or star.ships > source.ships):
			source = star
	if source == null:
		return
	var target: StarState = null
	for star: StarState in sim.stars:
		if sim.friendly(star.owner, player_id) or sim.path_for(player_id, source.id, star.id).is_empty():
			continue
		if target == null or source.pos.distance_squared_to(star.pos) < source.pos.distance_squared_to(target.pos):
			target = star
	if target != null:
		sim.cmd_send(player_id, PackedInt32Array([source.id]), target.id, 1.0)
