extends SceneTree
## Турнир ИИ на картах MapGen (20 звёзд, 2 игрока):
##   --headless --path . -s tools/ai_tournament.gd -- --a hard --b easy --seeds 1..50 [--min 90]
## Стороны чередуются по сидам. Победа не в пользу A или ничья по лимиту — не победа A.
## Exit 1, если доля побед A ниже --min (по умолчанию 90 % для hard, иначе 70 %).

const TIME_LIMIT := 900.0  # игровое время, с
const STEP := 0.1  # за один step; меньше Balance.MAX_STEPS_PER_CALL * FIXED_DT = 0.5 с


func _initialize() -> void:
	var options := {"a": "hard", "b": "easy", "seeds": "1..50", "min": ""}
	var args := OS.get_cmdline_user_args()
	for i: int in range(0, args.size() - 1, 2):
		options[args[i].trim_prefix("--")] = args[i + 1]
	var a := PlayerState.DIFFICULTY_NAMES.find(options["a"])
	var b := PlayerState.DIFFICULTY_NAMES.find(options["b"])
	var bounds: PackedStringArray = (options["seeds"] as String).split("..")
	if a < 0 or b < 0 or bounds.is_empty():
		printerr("использование: --a hard --b easy --seeds 1..50 [--min 90]")
		quit(2)
		return
	var first := bounds[0].to_int()
	var last := bounds[bounds.size() - 1].to_int()
	var threshold: float = (options["min"] as String).to_float() if options["min"] != "" \
		else (90.0 if a == PlayerState.Difficulty.HARD else 70.0)

	var wins := 0
	var losses := 0
	var draws := 0
	var total_time := 0.0
	for map_seed: int in range(first, last + 1):
		var params := MapGen.Params.new()
		params.seed = map_seed
		params.star_count = 20
		params.player_count = 2
		params.human_players = 0
		var level := MapGen.generate(params)
		var a_id := 1 + map_seed % 2  # чередуем стороны
		var bots: Array[AI] = []
		for player: PlayerState in level.players:
			player.difficulty = (a if player.id == a_id else b) as PlayerState.Difficulty
			player.prod_bonus = 1.0  # бонус Hard ставит сам AI
			bots.append(AI.new(player.id, player.difficulty, player.aggression, map_seed * 10 + player.id))
		var sim := Sim.from_level(level)
		while not sim.is_over and sim.elapsed < TIME_LIMIT:
			for bot: AI in bots:
				for command: Dictionary in bot.think(sim, STEP):
					sim.apply_command(command)
			sim.step(STEP)
		var winner := sim.winner()
		var result := "ничья"
		if winner == a_id:
			wins += 1
			result = "победа A"
		elif winner != -1:
			losses += 1
			result = "победа B"
		else:
			draws += 1
		total_time += sim.elapsed
		print("seed %d: звёзд %d, A за игрока %d — %s, %.0f с" % [map_seed, sim.stars.size(), a_id, result, sim.elapsed])

	var games := wins + losses + draws
	var rate := 100.0 * wins / maxi(games, 1)
	print("ИТОГ %s vs %s: партий %d, побед A %d, побед B %d, ничьих %d, winrate A %.1f %% (порог %.0f %%), среднее время %.0f с"
		% [options["a"], options["b"], games, wins, losses, draws, rate, threshold, total_time / maxi(games, 1)])
	quit(0 if games > 0 and rate >= threshold else 1)
