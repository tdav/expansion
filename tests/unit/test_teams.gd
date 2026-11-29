extends GutTest
## Команды: союзные флоты и звёзды, победа команды, туман, форматы, вид и ИИ.


# Цепочка 0-1-2-3-4 по горизонтали через 400 px. Игроки 1 и 2 — команда 1, игрок 3 — команда 2.
# 0 — игрока 1, 1 — игрока 2, 2 и 3 нейтральные, 4 — игрока 3.
func _level_dict() -> Dictionary:
	var owners: Array = [1, 2, 0, 0, 3]
	var stars: Array = []
	for i: int in 5:
		stars.append({"id": i, "pos": [200 + i * 400, 500], "size": "M", "ships": 20, "owner": owners[i]})
	return {"size": [2200, 1000], "players": [{"id": 1, "team": 1}, {"id": 2, "team": 1}, {"id": 3, "team": 2}],
			"stars": stars, "lanes": [[0, 1], [1, 2], [2, 3], [3, 4]]}


func _level() -> LevelData:
	return LevelIO.parse(JSON.stringify(_level_dict()))["level"]


func _sim() -> Sim:
	return Sim.from_level(_level())


func _run(sim: Sim, seconds: float) -> void:
	var until := sim.elapsed + seconds
	while sim.elapsed < until and not sim.is_over:
		sim.step(Balance.FIXED_DT)


func test_ally_fleet_reinforces_garrison() -> void:
	var sim := _sim()
	sim.stars[1].ships = 100.0  # полная звезда не производит: видно только подкрепление
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 1, 1.0))
	_run(sim, 6.0)
	assert_eq(sim.stars[1].owner, 2, "звезда остаётся у владельца")
	assert_eq(floori(sim.stars[1].ships), 120)
	assert_eq(sim.fleets.size(), 0)


func test_ally_ships_leave_by_waypoint() -> void:
	var sim := _sim()
	sim.stars[2].owner = 1
	assert_true(sim.cmd_set_waypoint(1, 0, 2), "путь сквозь союзную звезду")
	assert_true(sim.cmd_send(2, PackedInt32Array([1]), 0, 0.5), "союзник шлёт 10 в звезду с автопутём")
	_run(sim, 4.9)  # союзный флот долетел (400 px), следующая пачка — на 5-й секунде
	assert_eq(sim.stars[0].owner, 1)
	assert_gte(floori(sim.stars[0].ships), 10, "влились в гарнизон")
	_run(sim, 0.2)
	assert_eq(floori(sim.stars[0].ships), 0, "ушли вместе с остальными")
	var last: FleetState = sim.fleets[sim.fleets.size() - 1]
	assert_eq(last.path[0], 0)
	assert_eq(last.owner, 1)
	assert_gte(last.count, 10)


func test_send_to_ally_allowed() -> void:
	var sim := _sim()
	assert_true(sim.apply_command({"t": "send", "p": 1, "src": [0], "dst": 1, "pct": 0.5}))
	assert_true(sim.cmd_set_waypoint(1, 0, 1))
	assert_false(sim.cmd_upgrade(1, 1, StarState.Upgrade.SHIELD), "апгрейд только своей звезды")
	assert_false(sim.cmd_send(1, PackedInt32Array([1]), 0, 1.0), "союзными кораблями не командуют")


func test_transit_through_ally_star() -> void:
	var sim := _sim()
	assert_eq(sim.path_for(1, 0, 2), PackedInt32Array([0, 1, 2]))
	assert_true(sim.travel_lengths(1, 0, false, {}).has(2))
	sim.stars[2].ships = 5.0
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 2, 1.0))
	_run(sim, 10.0)
	assert_eq(sim.stars[2].owner, 1, "долетел сквозь союзную звезду и взял нейтрала")
	assert_almost_eq(sim.stars[1].ships, 30.0, 0.1, "союзной звезде корабли не достались")
	# без команды та же цепочка непроходима
	sim = _sim()
	sim.players[1].team = 2
	assert_true(sim.path_for(1, 0, 2).is_empty())


func test_warp_between_ally_teleports() -> void:
	var data := _level_dict()
	data["lanes"] = [[0, 1], [2, 3], [3, 4]]
	data["stars"][1].merge({"kind": "teleport", "pair": 2})
	data["stars"][2].merge({"kind": "teleport", "pair": 1})
	data["stars"][2]["owner"] = 1
	var sim := Sim.from_level(LevelIO.parse(JSON.stringify(data))["level"] as LevelData)
	assert_eq(sim.path_for(1, 0, 3), PackedInt32Array([0, 1, 2, 3]), "союзный вход и свой выход")


func test_no_clash_between_allies() -> void:
	var sim := _sim()
	sim.cmd_send(1, PackedInt32Array([0]), 1, 1.0)
	sim.cmd_send(2, PackedInt32Array([1]), 0, 0.5)
	_run(sim, 3.0)
	assert_eq(sim.fleets.size(), 2)
	assert_true(sim.recent_clashes.is_empty())
	assert_eq(sim.fleets.map(func(f: FleetState) -> int: return f.count), [20, floori(sim.fleets[1].count)])
	# противники на том же ребре бьются
	sim = _sim()
	sim.players[1].team = 2
	sim.cmd_send(1, PackedInt32Array([0]), 1, 1.0)
	sim.cmd_send(2, PackedInt32Array([1]), 0, 0.5)
	_run(sim, 3.0)
	assert_eq(sim.fleets.size(), 1)


func test_team_victory_condition() -> void:
	var sim := _sim()
	watch_signals(sim)
	assert_eq(sim.winner(), -1)
	# у противника не осталось звёзд, но летит флот — партия идёт
	sim.cmd_send(3, PackedInt32Array([4]), 3, 1.0)
	sim.stars[4].owner = 0
	_run(sim, 0.5)
	assert_false(sim.is_over)
	sim.fleets.clear()
	_run(sim, 0.1)
	assert_true(sim.is_over)
	assert_eq(sim.winner(), 1, "наименьший id победившей команды, хотя звёзды у двоих")
	assert_signal_emitted_with_parameters(sim, "game_over", [1])


func test_eliminated_ally_wins_with_team() -> void:
	var game: Game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child_autofree(game)
	game.setup(_level(), SceneRouter.Mode.RANDOM, {})
	game.set_process(false)
	game.controllers.process_mode = Node.PROCESS_MODE_DISABLED
	game.sim.stars[0].owner = 2
	game.advance(0.1)
	assert_eq(game.state, Game.State.PLAYING, "союзник жив — партия идёт")
	game.sim.stars[4].owner = 2
	game.advance(0.1)
	assert_eq(game.state, Game.State.VICTORY)
	assert_eq(game.result_panel.title.text, "Победа команды 1")
	assert_string_contains(game.result_panel.summary.text, "Команда 1: Вы, Игрок 2")
	assert_string_contains(game.result_panel.summary.text, "Команда 2: Игрок 3")


func test_ally_view_marks_and_tooltip() -> void:
	var game: Game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child_autofree(game)
	game.setup(_level(), SceneRouter.Mode.RANDOM, {"names": {"2": "Анна"}})
	game.set_process(false)
	assert_eq((game.star_views[1] as StarView).team, 1)
	assert_eq((game.star_views[4] as StarView).team, 2)
	assert_eq((game.star_views[2] as StarView).team, 0)
	assert_string_contains(game.hud.tooltip_text_for(game.sim.stars[1]), "Союзник: Анна")
	assert_false(game.hud.tooltip_text_for(game.sim.stars[0]).contains("Союзник"))
	assert_false(game.hud.tooltip_text_for(game.sim.stars[4]).contains("Союзник"))


func test_fog_shared_vision_allies() -> void:
	var sim := _sim()
	var seen: Array = Visibility.compute(sim, 1).keys()
	seen.sort()
	assert_eq(seen, [0, 1, 2])
	var fleet := FleetState.new()
	fleet.owner = 2
	fleet.path = PackedInt32Array([3, 4])
	assert_true(Visibility.fleet_visible(fleet, {}, 1, sim), "флот союзника виден всегда")
	# выбывший видит как союзник, а не всё
	sim.stars[0].owner = 0
	seen = Visibility.compute(sim, 1).keys()
	seen.sort()
	assert_eq(seen, [0, 1, 2])
	sim.is_over = true
	assert_eq(Visibility.compute(sim, 1).size(), 5, "после конца партии видно всё")


func test_cluster_bonus_requires_single_owner() -> void:
	var sim := _sim()
	var cluster := Cluster.new()
	cluster.stars = PackedInt32Array([0, 1])
	sim.cluster_by_star = {0: cluster, 1: cluster}
	assert_eq(sim.cluster_owner(cluster), 0)
	assert_eq(sim.cluster_mult(sim.stars[0]), 1.0)
	sim.stars[1].owner = 1
	assert_eq(sim.cluster_mult(sim.stars[0]), 1.0 + Balance.CLUSTER_PROD_BONUS)


func test_levelio_team_field_and_old_levels() -> void:
	var level := _level()
	var copy: LevelData = LevelIO.parse(LevelIO.to_json(level))["level"]
	assert_eq(copy.players.map(func(p: PlayerState) -> int: return p.team), [1, 1, 2])
	var old := _level_dict()
	for player: Dictionary in old["players"]:
		player.erase("team")
	var parsed := LevelIO.parse(JSON.stringify(old))
	assert_true(parsed["ok"])
	var plain: LevelData = parsed["level"]
	assert_eq(plain.players.map(func(p: PlayerState) -> int: return p.team), [0, 0, 0])
	assert_false(LevelIO.to_json(plain).contains("\"team\""), "старый уровень сохраняется как раньше")
	for bad: Variant in [3, -1, 1.5, "1"]:
		old["players"][0]["team"] = bad
		assert_false(LevelIO.parse(JSON.stringify(old))["ok"], "team = %s" % str(bad))


func test_snapshot_roundtrip_with_teams() -> void:
	var sim := _sim()
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(sim.to_snapshot()))
	var copy := _sim()
	for player: PlayerState in copy.players:
		player.team = 0
	assert_true(copy.apply_snapshot(snapshot))
	assert_eq(copy.players.map(func(p: PlayerState) -> int: return p.team), [1, 1, 2])
	assert_true(copy.are_allies(1, 2))
	for player: Dictionary in snapshot["players"]:
		player.erase("team")
	assert_true(copy.apply_snapshot(snapshot), "старый снимок без team")
	assert_false(copy.has_teams())
	snapshot["players"][0]["team"] = "x"
	assert_false(copy.apply_snapshot(snapshot))


func test_teams_valid() -> void:
	assert_true(PlayerState.teams_valid([0, 0]))
	assert_true(PlayerState.teams_valid([1, 2, 1]))
	assert_false(PlayerState.teams_valid([1, 1]))
	assert_false(PlayerState.teams_valid([2, 2, 2]))
	assert_false(PlayerState.teams_valid([1, 0, 2]))


func test_mapgen_team_fairness_100_seeds() -> void:
	for sizes: Vector2i in [Vector2i(2, 2), Vector2i(3, 3), Vector2i(2, 1), Vector2i(3, 2), Vector2i(4, 2)]:
		var count := sizes.x + sizes.y
		var worst := 0.0
		var close := 0
		for map_seed: int in 100:
			var params := MapGen.Params.new()
			params.seed = map_seed
			params.player_count = count
			params.star_count = Balance.DEFAULT_STARS[count]
			params.map_size = MapGen.SIZES[Balance.DEFAULT_MAP_SIZE[count]]
			for i: int in count:
				params.teams.append(1 if i < sizes.x else 2)
			var level := MapGen.generate(params)
			worst = maxf(worst, MapGen.fairness(level))
			assert_eq(level.players.map(func(p: PlayerState) -> int: return p.team), Array(params.teams))
			# средняя прямая между союзными стартами против средней между стартами противников
			var sums := Vector2.ZERO
			var pairs := Vector2i.ZERO
			for a: StarState in level.stars:
				for b: StarState in level.stars:
					if a.owner == 0 or b.owner == 0 or a.owner >= b.owner:
						continue
					if level.players[a.owner - 1].team == level.players[b.owner - 1].team:
						sums.x += a.pos.distance_to(b.pos)
						pairs.x += 1
					else:
						sums.y += a.pos.distance_to(b.pos)
						pairs.y += 1
			if sums.x / pairs.x < sums.y / pairs.y:
				close += 1
		gut.p("%dv%d: худшая fairness %.3f, союзники ближе противников на %d картах из 100" % [sizes.x, sizes.y, worst, close])
		assert_lte(worst, MapGen.FAIRNESS_TARGET, "%dv%d" % [sizes.x, sizes.y])
		assert_gte(close, 95, "%dv%d: союзники ближе" % [sizes.x, sizes.y])


func test_ai_does_not_attack_ally() -> void:
	# у союзника слабая звезда под боком, до противника — через неё
	var sim := _sim()
	sim.stars[0].ships = 100.0
	sim.stars[1].ships = 1.0
	for difficulty: PlayerState.Difficulty in [PlayerState.Difficulty.EASY, PlayerState.Difficulty.HARD]:
		var bot := AI.new(1, difficulty, 0.5, 7)
		var commands := bot.think(sim, 5.0)
		var targets: Array = commands.filter(
				func(c: Dictionary) -> bool: return c["t"] == "send").map(func(c: Dictionary) -> int: return c["dst"])
		assert_false(targets.is_empty(), "бот без своего фронта действует")
		assert_true(targets.has(2), "цель — нейтрал за союзной звездой")
		assert_false(targets.has(0))
	# целая партия: ни один флот бота не летит атаковать союзника
	var params := MapGen.Params.new()
	params.seed = 5
	params.player_count = 4
	params.star_count = Balance.DEFAULT_STARS[4]
	params.teams = PackedInt32Array([1, 1, 2, 2])
	var match_sim := Sim.from_level(MapGen.generate(params))
	var bots: Array[AI] = []
	for id: int in range(1, 5):
		bots.append(AI.new(id, PlayerState.Difficulty.HARD, 0.5, id))
	var sends := 0
	while not match_sim.is_over and match_sim.elapsed < 200.0:
		for bot: AI in bots:
			for command: Dictionary in bot.think(match_sim, 0.1):
				if command["t"] == "send":
					sends += 1
					var owner := match_sim.star_by_id(int(command["dst"])).owner
					if match_sim.are_allies(bot.player_id, owner):
						# в союзную звезду шлют только подкрепление под атаку или фронту без своего
						var attacked := match_sim.fleets.any(func(f: FleetState) -> bool:
							return f.path[f.path.size() - 1] == int(command["dst"]) \
									and not match_sim.friendly(f.owner, bot.player_id))
						var has_front := match_sim.stars.any(func(s: StarState) -> bool:
							return s.owner == bot.player_id and Array(match_sim.graph.neighbors(s.id)).any(
									func(n: int) -> bool:
										return not match_sim.friendly(match_sim.star_by_id(n).owner, s.owner)))
						assert_true(attacked or not has_front, "лишняя отправка союзнику")
				match_sim.apply_command(command)
		match_sim.step(0.1)
	assert_gt(sends, 0)
