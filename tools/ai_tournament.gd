extends SceneTree
## Турнир ИИ на картах MapGen (--stars, по умолчанию 20; 2 игрока; --limit — игровых секунд на партию):
##   --headless --path . -s tools/ai_tournament.gd -- --a hard --b easy --seeds 1..50 [--min 90] [--special none]
## --team 2 — командный бой 2 на 2: все боты команды A сложности a, команды B — сложности b.
## --teams 3v1 — неравные команды: A — первая (3 игрока), B — вторая (1); стороны не чередуются.
## Иначе стороны чередуются по сидам. Победа не в пользу A или ничья по лимиту — не победа A.
## Exit 1, если доля побед A ниже --min (по умолчанию 90 % для hard, иначе 70 %).
## --special few (по умолчанию) — особые звёзды ≈10 %; none — карты только из обычных. Пока MapGen
## их не расставляет, это делает сам турнир по сиду: среди нейтралов либо пара телепортов
## (без ребра между ними), либо одиночные пульсар/ловушка/блокиратор, фаза случайная.

const TIME_LIMIT := 900.0  # игровое время, с
const STEP := 0.1  # за один step; меньше Balance.MAX_STEPS_PER_CALL * FIXED_DT = 0.5 с
const SPECIAL_SHARE := 0.1


func _initialize() -> void:
	var options := {"a": "hard", "b": "easy", "seeds": "1..50", "min": "", "special": "few", "stars": "", "limit": str(TIME_LIMIT),
			"team": "1", "teams": ""}
	var args := OS.get_cmdline_user_args()
	for i: int in range(0, args.size() - 1, 2):
		options[args[i].trim_prefix("--")] = args[i + 1]
	var a := PlayerState.DIFFICULTY_NAMES.find(options["a"])
	var b := PlayerState.DIFFICULTY_NAMES.find(options["b"])
	var bounds: PackedStringArray = (options["seeds"] as String).split("..")
	if a < 0 or b < 0 or bounds.is_empty():
		printerr("использование: --a hard --b easy --seeds 1..50 [--min 90] [--special few|none]")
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
	var kinds: Dictionary = {}  # тип особой звезды -> сколько их было на всех картах
	for map_seed: int in range(first, last + 1):
		var params := MapGen.Params.new()
		params.seed = map_seed
		var per_side := (options["team"] as String).to_int()
		var sizes := Vector2i(per_side, per_side)
		if options["teams"] != "":
			var parts: PackedStringArray = (options["teams"] as String).split("v")
			sizes = Vector2i(parts[0].to_int(), parts[parts.size() - 1].to_int())
		var teamed := sizes.x > 1 or sizes.y > 1
		params.player_count = sizes.x + sizes.y
		params.star_count = (options["stars"] as String).to_int() if options["stars"] != "" \
				else int(Balance.DEFAULT_STARS[params.player_count])
		params.map_size = MapGen.SIZES[maxi(Balance.DEFAULT_MAP_SIZE[params.player_count],
				MapGen.size_for(params.star_count))]
		params.human_players = 0
		if teamed:
			for i: int in params.player_count:
				params.teams.append(1 if i < sizes.x else 2)
		var special: bool = options["special"] != "none"
		params.set("special_stars", 1 if special else 0)  # без такого поля set ничего не делает
		var level := MapGen.generate(params)
		if special and level.stars.all(func(s: StarState) -> bool: return s.kind == StarState.Kind.NORMAL):
			_add_specials(level, map_seed)
		for star: StarState in level.stars:
			if star.kind != StarState.Kind.NORMAL:
				var name: String = StarState.KIND_NAMES[star.kind]
				kinds[name] = int(kinds.get(name, 0)) + 1
		var a_side := 1 if sizes.x != sizes.y else 1 + map_seed % 2  # равные стороны чередуем
		var a_id := 1 + (a_side - 1) * sizes.x  # первый игрок стороны A — его и вернёт winner()
		var bots: Array[AI] = []
		for player: PlayerState in level.players:
			var side := player.team if teamed else player.id
			player.difficulty = (a if side == a_side else b) as PlayerState.Difficulty
			player.prod_bonus = 1.0  # бонус Hard ставит сам AI
			bots.append(AI.new(player.id, player.difficulty, player.aggression, map_seed * 10 + player.id))
		var sim := Sim.from_level(level)
		while not sim.is_over and sim.elapsed < (options["limit"] as String).to_float():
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

	print("особые звёзды на всех картах: %s" % [kinds])
	var games := wins + losses + draws
	var rate := 100.0 * wins / maxi(games, 1)
	print("ИТОГ %s vs %s: партий %d, побед A %d, побед B %d, ничьих %d, winrate A %.1f %% (порог %.0f %%), среднее время %.0f с"
		% [options["a"], options["b"], games, wins, losses, draws, rate, threshold, total_time / maxi(games, 1)])
	quit(0 if games > 0 and rate >= threshold else 1)


func _add_specials(level: LevelData, map_seed: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = map_seed
	var free: Array[StarState] = level.stars.filter(func(s: StarState) -> bool: return s.owner == 0)
	var left := maxi(roundi(level.stars.size() * SPECIAL_SHARE), 1)
	while left > 0 and not free.is_empty():
		var star: StarState = free.pop_at(rng.randi() % free.size())
		var kind := rng.randi_range(StarState.Kind.PULSAR, StarState.Kind.BLOCKER) as StarState.Kind
		if kind == StarState.Kind.TELEPORT:
			var others: Array[StarState] = free.filter(func(s: StarState) -> bool:
				return not level.lanes.has(Vector2i(s.id, star.id)) and not level.lanes.has(Vector2i(star.id, s.id)))
			if left < 2 or others.is_empty():
				kind = StarState.Kind.TRAP
			else:
				var twin := others[rng.randi() % others.size()]
				free.erase(twin)
				twin.kind = kind
				twin.pair = star.id
				star.pair = twin.id
				left -= 1
		star.kind = kind
		star.phase = rng.randf() * Balance.PULSAR_PERIOD
		left -= 1
