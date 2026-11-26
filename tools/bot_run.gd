extends SceneTree
## Бот-прогон: два тупых бота играют duel.json на скорости 1x до победы.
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
	var sim := Sim.from_level(result["level"] as LevelData)
	var steps := 0
	while sim.winner() == -1 and sim.elapsed < TIME_LIMIT:
		if steps % BOT_PERIOD_STEPS == 0:
			for player: PlayerState in sim.players:
				act(sim, player.id)
		sim.step(Balance.FIXED_DT)
		steps += 1
	if sim.winner() == -1:
		printerr("BOT RUN FAIL: нет победителя за %.0f с" % TIME_LIMIT)
		quit(1)
		return
	print("BOT RUN OK: winner=%d elapsed=%.1f moves=%s" % [sim.winner(), sim.elapsed, str(sim.moves)])
	quit(0)


func act(sim: Sim, player_id: int) -> void:
	var source: StarState = null
	for star: StarState in sim.stars:
		if star.owner == player_id and (source == null or star.ships > source.ships):
			source = star
	if source == null:
		return
	var target: StarState = null
	for star: StarState in sim.stars:
		if star.owner == player_id or sim.path_for(player_id, source.id, star.id).is_empty():
			continue
		if target == null or source.pos.distance_squared_to(star.pos) < source.pos.distance_squared_to(target.pos):
			target = star
	if target != null:
		sim.cmd_send(player_id, PackedInt32Array([source.id]), target.id, 1.0)
