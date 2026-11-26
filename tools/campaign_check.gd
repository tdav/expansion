extends SceneTree
## Проверка кампании: Hard-бот играет за игрока против ИИ уровня.
##   --headless --path . -s tools/campaign_check.gd -- [--levels 1..30] [--write]
## Уровень пройден, если бот победил минимум в 12 партиях из 20 (60 %, сиды 1..20), медиана времени
## победы не ниже 85 % максимума медиан предыдущих уровней, а challenges равны 1.3 × медианы времени
## и ходов. Выборка 20, а не 5: на пяти сидах уровень с долей побед 60–70 % проваливался случайно.
## Запас при правке уровней — не меньше 14 из 20: иначе любая правка ядра или ИИ роняет проверку.
## --write записывает challenges в файлы вместо сравнения. Аномалии в проверке не участвуют.
## Кривая считается только внутри прогона: при --levels не с 1 предыдущие уровни в неё не входят.
## Exit 1, если хотя бы один уровень не прошёл.

const DIR := "res://data/levels/campaign"
const SEEDS := 20
const MIN_WINS := 12
const TOLERANCE := 0.15
const CHALLENGE_MULT := 1.3
const TIME_LIMIT := 900.0  # игровое время, с
const STEP := 0.1  # меньше Balance.MAX_STEPS_PER_CALL * FIXED_DT = 0.5 с


func _initialize() -> void:
	var first := 1
	var last := 30
	var write := false
	var args := OS.get_cmdline_user_args()
	for i: int in args.size():
		if args[i] == "--write":
			write = true
		elif args[i] == "--levels" and i + 1 < args.size():
			var bounds := args[i + 1].split("..")
			first = bounds[0].to_int()
			last = bounds[bounds.size() - 1].to_int()

	var failures := PackedStringArray()
	var peak := 0.0
	print("уровень | название | звёзд | врагов | сложность | побед | время, с | ходов")
	for number: int in range(first, last + 1):
		var path := "%s/c%02d.json" % [DIR, number]
		var loaded := LevelIO.load_file(path)
		if not loaded["ok"]:
			failures.append("c%02d: %s" % [number, "; ".join(loaded["errors"] as PackedStringArray)])
			continue
		var level: LevelData = loaded["level"]
		var result := evaluate(level)
		var wins: int = result["wins"]
		var time: float = result["time"]
		var moves: float = result["moves"]
		print("%s | %s | %d | %d | %s | %d/%d | %.0f | %.0f" % [level.id, level.name, level.stars.size(),
			level.players.size() - 1, PlayerState.DIFFICULTY_NAMES[level.players[1].difficulty], wins, SEEDS, time, moves])
		if wins < MIN_WINS:
			failures.append("%s: побед %d из %d" % [level.id, wins, SEEDS])
			continue
		if time < peak * (1.0 - TOLERANCE):
			failures.append("%s: медиана %.0f с ниже кривой (было %.0f с)" % [level.id, time, peak])
		peak = maxf(peak, time)
		var challenges := {"time_s": ceili(time * CHALLENGE_MULT), "max_moves": ceili(moves * CHALLENGE_MULT)}
		if write:
			level.challenges = challenges
			if LevelIO.save_file(level, path) != OK:
				failures.append("%s: не удалось записать файл" % level.id)
		elif level.challenges != challenges:
			failures.append("%s: challenges %s, по прогону %s" % [level.id, level.challenges, challenges])

	if failures.is_empty():
		print("CAMPAIGN OK: уровни %d..%d" % [first, last])
		quit(0)
		return
	for failure: String in failures:
		printerr("CAMPAIGN FAIL: ", failure)
	quit(1)


## {"wins": int, "time": медиана времени побед, "moves": медиана ходов в победах}
static func evaluate(level: LevelData) -> Dictionary:
	var times: Array[float] = []
	var moves: Array[float] = []
	for game_seed: int in range(1, SEEDS + 1):
		# аномалии ИИ не видит, а их удача не должна двигать кривую и challenges
		var anomalies := level.anomalies
		level.anomalies = []
		var sim := Sim.from_level(level)
		level.anomalies = anomalies
		var bots: Array[AI] = []
		for player: PlayerState in sim.players:
			var difficulty := PlayerState.Difficulty.HARD if player.id == 1 else player.difficulty
			bots.append(AI.new(player.id, difficulty, player.aggression, game_seed * 10 + player.id))
		while not sim.is_over and sim.elapsed < TIME_LIMIT and sim.is_alive(1):
			for bot: AI in bots:
				for command: Dictionary in bot.think(sim, STEP):
					sim.apply_command(command)
			sim.step(STEP)
		if sim.winner() == 1:
			times.append(sim.elapsed)
			moves.append(float(sim.moves_of(1)))
	times.sort()
	moves.sort()
	var wins := times.size()
	if wins == 0:
		return {"wins": 0, "time": 0.0, "moves": 0.0}
	@warning_ignore("integer_division")
	var low := (wins - 1) / 2
	@warning_ignore("integer_division")
	var high := wins / 2
	return {"wins": wins, "time": (times[low] + times[high]) / 2.0, "moves": (moves[low] + moves[high]) / 2.0}
