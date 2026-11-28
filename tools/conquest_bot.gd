extends Node
## Бот-прогон «Завоевания» (headless): за всех участников, включая игрока, воюет ИИ.
##   godot --headless --path . -s tools/run_node.gd -- res://tools/conquest_bot.gd [seed] [ходов] [full]
## Без full — около двух минут (для run_checks); бой на 100–200 звёзд считается 30–60 с.
## 1. Партия на 1000 созвездий: каждый ход проверяется по правилам и переживает save → load_data.
## 2. Настоящая сцена боя: «падение» посреди боя и сдача в нападении и на защите.
## 3. Маленькая галактика (собрана через from_dict) — до конца партии: без full итоги боёв заданы
##    (побеждает сторона игрока), с full — настоящие бои (ещё 5–7 минут).
## Любая несогласованность — «CONQUEST BOT FAIL» и exit 1. Настоящее сохранение не трогается.

const SAVE := "user://conquest_bot.json"
const MEMBERS := 3
const TURNS := 2  # ход игрока и ход ИИ
const END_TURNS := 20  # предел ходов в партии на маленькой галактике
const TIME_LIMIT := 900.0  # игровое время боя, с; без победителя — атака отбита
const STEP := 0.1  # меньше Balance.MAX_STEPS_PER_CALL * FIXED_DT = 0.5 с
## Ускоренный бой (как скорость игры ×3): шаг ядра крупнее, на ту же партию втрое меньше расчётов.
const SPEED := 3.0  # инструмент, не игрок: ступени Balance.GAME_SPEEDS на него не действуют

var fights: int = 0
var captures: int = 0
var skips: int = 0
var error: String = ""
var scripted: bool = false  # итог боя не считается: побеждает сторона игрока


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var galaxy_seed := args[1].to_int() if args.size() > 1 else 1
	var turns := args[2].to_int() if args.size() > 2 else TURNS
	var real_path := ConquestService.path
	ConquestService.path = SAVE
	var began := Time.get_ticks_msec()

	var summary := ""
	_new_galaxy(galaxy_seed)
	if _campaign(turns):
		var galaxy := ConquestService.galaxy
		summary = "seed=%d созвездий=%d раундов=%d боёв=%d захватов=%d пропусков=%d исход=%s" % [galaxy_seed,
				galaxy.constellations.size(), galaxy.round, fights, captures, skips,
				Galaxy.Outcome.keys()[galaxy.outcome()]]
	if error == "":
		await _crash_and_surrender(galaxy_seed)
	if error == "":
		await _defence_surrender(galaxy_seed)
	if error == "":
		scripted = args.size() <= 3 or args[3] != "full"
		summary += " | %s" % _finale()

	ConquestService.delete_save()
	DirAccess.remove_absolute(SAVE + ".tmp")
	ConquestService.path = real_path
	ConquestService.load_data()
	if error != "":
		printerr("CONQUEST BOT FAIL: ", error)
		get_tree().quit(1)
		return
	print("CONQUEST BOT OK: %s | сценарии: падение, сдача в нападении и на защите | %.0f с" % [summary,
			(Time.get_ticks_msec() - began) / 1000.0])
	get_tree().quit(0)


## Запоминает первую причину провала; false — чтобы писать «return _check(...)».
func _check(condition: bool, message: String) -> bool:
	if not condition and error == "":
		error = message
	return error == ""


func _new_galaxy(galaxy_seed: int) -> void:
	ConquestService.new_galaxy(galaxy_seed, MEMBERS, PackedInt32Array(), PlayerState.Difficulty.NORMAL,
			MapGen.Specials.FEW, Visibility.Mode.AUTO)


## Сохранение и перезагрузка не меняют партию.
func _reload(where: String) -> bool:
	var before := ConquestService.galaxy.to_dict()
	ConquestService.save()
	ConquestService.load_data()
	if not _check(ConquestService.galaxy != null, "%s: сохранение не читается" % where):
		return false
	var after := ConquestService.galaxy.to_dict()
	for key: String in before:
		_check(before[key] == after.get(key), "%s: после перезагрузки расходится поле «%s»" % [where, key])
	return _check(before.size() == after.size() and ConquestService.has_save(), "%s: партия после перезагрузки не та" % where)


## Ходы, пока партия идёт и не исчерпан предел.
func _campaign(turns: int) -> bool:
	for i: int in turns:
		if ConquestService.galaxy.outcome() != Galaxy.Outcome.RUNNING:
			break
		if not _turn("ход %d" % (i + 1)):
			return false
	return error == ""


## Эвристика за игрока: вражеские цели впереди нейтральных, среди равных — где меньше звёзд.
## ИИ выбирает цель сам (galaxy.ai_target).
func _pick_target(galaxy: Galaxy) -> int:
	if galaxy.turn != 1:
		return galaxy.ai_target(galaxy.turn)
	var best := -1
	var best_score := 0
	for id: int in galaxy.targets(1):
		var c := galaxy.constellations[id - 1]
		var score := c.stars + (1000 if c.owner == 0 else 0)
		if best == -1 or score < best_score:
			best = id
			best_score = score
	return best


## Один ход по правилам дизайна: цель допустима, меняется только она, ход и раунд идут по очереди.
func _turn(label: String) -> bool:
	var galaxy := ConquestService.galaxy
	var turn := galaxy.turn
	var round_before := galaxy.round
	var battles_before := galaxy.battles
	var owners := galaxy.constellations.map(func(c: Galaxy.Constellation) -> int: return c.owner)
	var target := _pick_target(galaxy)
	var where := "%s (раунд %d, участник %d, цель %d)" % [label, round_before, turn, target]
	_check(galaxy.pending.is_empty(), "%s: pending висит до начала хода" % where)
	_check(not galaxy.owned_by(turn).is_empty(), "%s: ходит участник без созвездий" % where)

	var attacker_won := false
	if target == -1:
		_check(galaxy.targets(turn).is_empty(), "%s: цели есть, а ход пропускается" % where)
		galaxy.pass_turn()
		skips += 1
	else:
		var near := Array(galaxy.neighbors(target)).any(
				func(id: int) -> bool: return galaxy.friendly(galaxy.constellations[id - 1].owner, turn))
		_check(near and not galaxy.friendly(int(owners[target - 1]), turn), "%s: недопустимая цель" % where)
		if not _check(galaxy.begin_attack(target), "%s: begin_attack отказал" % where):
			return false
		ConquestService.save()
		var params := galaxy.battle_params()
		params.human_players = 0
		var sim := Sim.from_level(MapGen.generate(params))
		var fighters := galaxy.battle_members()
		_check(sim.players.size() == fighters.size(), "%s: игроков в бою %d, участников %d" % [where,
				sim.players.size(), fighters.size()])
		sim.game_speed = SPEED
		var bots: Array[AI] = []
		for player: PlayerState in sim.players:
			_check(sim.friendly(player.id, fighters.find(turn) + 1) == galaxy.friendly(fighters[player.id - 1], turn),
					"%s: игрок боя %d не на той стороне" % [where, player.id])
			bots.append(AI.new(player.id, player.difficulty, player.aggression, player.id))
		while not scripted and sim.winner() == -1 and sim.elapsed < TIME_LIMIT:
			for bot: AI in bots:
				for command: Dictionary in bot.think(sim, STEP * SPEED):
					sim.apply_command(command)
			sim.step(STEP)
		var winner := 1 if scripted else sim.winner()
		attacker_won = winner != -1 and sim.friendly(winner, fighters.find(turn) + 1)
		# так же, как Game.finish: победила ли сторона игрока; ничья по времени — атака отбита
		var player_won := sim.friendly(winner, 1) if winner != -1 else not ConquestService.player_attacks()
		ConquestService.finish_battle(player_won)
		fights += 1
		captures += 1 if attacker_won else 0
		var how := "итог задан" if scripted else "%.0f с игры" % sim.elapsed
		print("  %s: звёзд %d, %s, %s — %s" % [where, sim.stars.size(),
				"без победителя" if winner == -1 else "победил игрок боя %d" % winner, how,
				"захват" if attacker_won else "отбито"])
		_check(ConquestService.last_battle == {"attacker": turn, "target": target, "captured": attacker_won},
				"%s: last_battle %s" % [where, ConquestService.last_battle])

	_check(galaxy.pending.is_empty(), "%s: pending остался висеть" % where)
	_check(galaxy.battles == battles_before + (0 if target == -1 else 1), "%s: счётчик боёв %d" % [where, galaxy.battles])
	for c: Galaxy.Constellation in galaxy.constellations:
		var expected: int = turn if c.id == target and attacker_won else int(owners[c.id - 1])
		if c.owner != expected:
			return _check(false, "%s: созвездие %d у участника %d, по правилам — %d" % [where, c.id, c.owner, expected])
	# следующим ходит первый по кругу участник со своими созвездиями
	var count := galaxy.members.size()
	for step: int in range(1, count + 1):
		var next := (turn - 1 + step) % count + 1
		if not galaxy.owned_by(next).is_empty():
			var next_round := round_before + (1 if turn + step > count else 0)
			_check(galaxy.turn == next and galaxy.round == next_round, "%s: дальше ход %d раунда %d, по правилам %d и %d"
					% [where, galaxy.turn, galaxy.round, next, next_round])
			break
	if galaxy.outcome() == Galaxy.Outcome.RUNNING:
		return error == "" and _reload(where)
	_check(not FileAccess.file_exists(SAVE) and not ConquestService.has_save(),
			"%s: партия кончилась, а сохранение осталось" % where)
	return error == ""


## Настоящая сцена боя, открытая сервисом; null — не открылась.
func _scene() -> Game:
	await get_tree().scene_changed
	var game := get_tree().current_scene as Game
	if _check(game != null and game.sim != null, "сцена боя не открылась"):
		game.process_mode = Node.PROCESS_MODE_DISABLED  # бой не идёт сам, пока его проверяют
		game.next_sink = func() -> void: pass
	return game


## «Падение» посреди боя: после перезагрузки тот же бой с тем же seed; затем сдача в нападении.
func _crash_and_surrender(galaxy_seed: int) -> void:
	_new_galaxy(galaxy_seed)
	var target := _pick_target(ConquestService.galaxy)
	var owner := ConquestService.galaxy.constellations[target - 1].owner
	ConquestService.start_battle(target)
	if not _check(not ConquestService.galaxy.pending.is_empty(), "падение: бой не начался"):
		return
	var game := await _scene()
	if error != "":
		return
	var pending := ConquestService.galaxy.pending.duplicate()
	var level := LevelIO.to_json(game.level)
	get_tree().unload_current_scene()
	ConquestService.galaxy = null
	ConquestService.load_data()
	if not _check(ConquestService.has_save() and ConquestService.galaxy.pending == pending,
			"падение: pending не пережил перезагрузку (был %s)" % pending):
		return
	ConquestService.enter_battle()
	game = await _scene()
	if error != "":
		return
	_check(LevelIO.to_json(game.level) == level, "падение: поднялся другой бой")
	game.surrender()
	_check(game.state == Game.State.DEFEAT, "сдача в нападении: бой не закончился поражением")
	_check(ConquestService.galaxy.pending.is_empty() and ConquestService.galaxy.battles == 1,
			"сдача в нападении: pending %s, боёв %d" % [ConquestService.galaxy.pending, ConquestService.galaxy.battles])
	_check(ConquestService.galaxy.constellations[target - 1].owner == owner, "сдача в нападении: созвездие сменило владельца")
	ConquestService.load_data()
	_check(ConquestService.has_save() and ConquestService.galaxy.pending.is_empty() and ConquestService.galaxy.turn == 2,
			"сдача в нападении: итог не записан в сохранение")
	get_tree().unload_current_scene()


## Сдача на защите: созвездие уходит нападающему; оно у игрока единственное — партия проиграна.
func _defence_surrender(galaxy_seed: int) -> void:
	_new_galaxy(galaxy_seed)
	var galaxy := ConquestService.galaxy
	galaxy.pass_turn()
	var own := galaxy.owned_by(1)[0]
	galaxy.constellations[galaxy.neighbors(own)[0] - 1].owner = 2
	if not _check(galaxy.begin_attack(own), "сдача на защите: ИИ 2 не может напасть на соседа"):
		return
	ConquestService.save()
	ConquestService.enter_battle()
	var game := await _scene()
	if error != "":
		return
	game.surrender()
	_check(galaxy.constellations[own - 1].owner == 2, "сдача на защите: созвездие не ушло нападающему")
	_check(galaxy.pending.is_empty() and galaxy.outcome() == Galaxy.Outcome.LOST,
			"сдача на защите: партия не проиграна")
	_check(not FileAccess.file_exists(SAVE), "сдача на защите: сохранение проигранной партии осталось")
	get_tree().unload_current_scene()


## Конец партии: цепочка из пяти созвездий — участники по краям и в середине, между ними нейтральные.
func _finale() -> String:
	_new_galaxy(1)
	var data := ConquestService.galaxy.to_dict()
	var chain: Array = []
	for i: int in 5:
		chain.append({"id": i + 1, "pos": [100 + i * 100, 100], "seed": i + 1, "stars": Balance.CONQUEST_STARS_MIN,
				"name": "Проба %d" % (i + 1), "owner": [1, 0, 2, 0, 3][i]})
	data["constellations"] = chain
	data["links"] = [[1, 2], [2, 3], [3, 4], [4, 5]]
	data["map_size"] = [600, 200]
	ConquestService.galaxy = Galaxy.from_dict(data)
	if not _check(ConquestService.galaxy != null, "конец партии: from_dict не принял маленькую галактику"):
		return ""
	ConquestService.save()
	fights = 0
	captures = 0
	_campaign(END_TURNS)
	var galaxy := ConquestService.galaxy
	if error != "" or not _check(galaxy != null and galaxy.outcome() != Galaxy.Outcome.RUNNING,
			"конец партии: за %d ходов партия на 5 созвездиях не закончилась" % END_TURNS):
		return ""
	_check(not scripted or galaxy.outcome() == Galaxy.Outcome.WON, "конец партии: игрок выигрывал все бои и не победил")
	var result: String = Galaxy.Outcome.keys()[galaxy.outcome()]
	var text := "конец партии%s: раундов=%d боёв=%d захватов=%d исход=%s" % [
			" (итоги заданы)" if scripted else "", galaxy.round, fights, captures, result]
	ConquestService.load_data()
	_check(ConquestService.galaxy == null, "конец партии: законченную партию можно продолжить")
	return text
