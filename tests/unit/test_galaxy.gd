extends GutTest
## Ядро галактики «Завоевания»: генерация, ход, итог боя, сохранение.

const NORMAL := PlayerState.Difficulty.NORMAL
const FEW := MapGen.Specials.FEW
const AUTO := Visibility.Mode.AUTO


func _make(galaxy_seed: int, count: int, teams: PackedInt32Array = PackedInt32Array()) -> Galaxy:
	return Galaxy.create(galaxy_seed, count, teams, NORMAL, FEW, AUTO)


## Число линий от source до каждого созвездия (поиск в ширину).
func _hops(galaxy: Galaxy, source: int) -> Dictionary:
	var steps: Dictionary = {source: 0}
	var queue: Array[int] = [source]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for next: int in galaxy.neighbors(current):
			if not steps.has(next):
				steps[next] = int(steps[current]) + 1
				queue.append(next)
	return steps


func _owners(galaxy: Galaxy) -> Array[int]:
	var result: Array[int] = []
	for c: Galaxy.Constellation in galaxy.constellations:
		result.append(c.owner)
	return result


func test_create_has_1000_constellations_100_to_200_stars() -> void:
	var started := Time.get_ticks_msec()
	var galaxy := _make(1, 4)
	var spent := Time.get_ticks_msec() - started
	gut.p("Galaxy.create на %d созвездий: %d мс" % [Balance.CONQUEST_CONSTELLATIONS, spent])
	assert_lt(spent, 5000, "create укладывается в 5 с")
	assert_eq(galaxy.constellations.size(), Balance.CONQUEST_CONSTELLATIONS)
	var names: Dictionary = {}
	for i: int in galaxy.constellations.size():
		var c := galaxy.constellations[i]
		assert_eq(c.id, i + 1, "индекс = id - 1")
		assert_between(c.stars, Balance.CONQUEST_STARS_MIN, Balance.CONQUEST_STARS_MAX)
		assert_true(Rect2(Vector2.ZERO, galaxy.map_size).has_point(c.pos), "созвездие %d на холсте" % c.id)
		assert_false(c.name.is_empty())
		names[c.name] = true
	assert_eq(names.size(), galaxy.constellations.size(), "названия уникальны")


func test_graph_connected_degree_2_to_6_no_crossings() -> void:
	var galaxy := _make(2, 3)
	var graph := StarGraph.new()
	for link: Vector2i in galaxy.links:
		assert_lt(link.x, link.y, "пара id по возрастанию")
		graph.add_lane(link.x, link.y)
	var ids := PackedInt32Array()
	for c: Galaxy.Constellation in galaxy.constellations:
		ids.append(c.id)
		assert_between(galaxy.neighbors(c.id).size(), 2, 6, "соседей у %d" % c.id)
	assert_true(graph.is_connected_graph(ids), "граф связный")
	# Пересечения: отрезки по левому краю, сравниваем только перекрывающиеся по x
	var links := galaxy.links.duplicate()
	var left := func(link: Vector2i) -> float:
		return minf(galaxy.constellations[link.x - 1].pos.x, galaxy.constellations[link.y - 1].pos.x)
	links.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return left.call(a) < left.call(b))
	var crossings := 0
	for i: int in links.size():
		var a: Vector2i = links[i]
		var a1 := galaxy.constellations[a.x - 1].pos
		var a2 := galaxy.constellations[a.y - 1].pos
		var right := maxf(a1.x, a2.x)
		for j: int in range(i + 1, links.size()):
			var b: Vector2i = links[j]
			if left.call(b) > right:
				break
			if a.x == b.x or a.x == b.y or a.y == b.x or a.y == b.y:
				continue
			var b1 := galaxy.constellations[b.x - 1].pos
			var b2 := galaxy.constellations[b.y - 1].pos
			if Geometry2D.segment_intersects_segment(a1, a2, b1, b2) != null:
				crossings += 1
	assert_eq(crossings, 0, "линии не пересекаются")


func test_same_seed_same_dict() -> void:
	var first := JSON.stringify(_make(7, 4, PackedInt32Array([1, 1, 2, 2])).to_dict())
	assert_eq(JSON.stringify(_make(7, 4, PackedInt32Array([1, 1, 2, 2])).to_dict()), first)
	assert_ne(JSON.stringify(_make(8, 4, PackedInt32Array([1, 1, 2, 2])).to_dict()), first)


func test_starts_one_each_far_apart() -> void:
	var galaxy := _make(3, 6)
	var starts: Array[int] = []
	for member: Galaxy.Member in galaxy.members:
		var owned := galaxy.owned_by(member.id)
		assert_eq(owned.size(), 1, "у участника %d одно стартовое созвездие" % member.id)
		starts.append(owned[0])
	assert_eq(_owners(galaxy).filter(func(o: int) -> bool: return o != 0).size(), 6, "остальные нейтральные")
	assert_eq(galaxy.members[0].id, 1)
	assert_false(galaxy.members[0].is_ai, "участник 1 — человек")
	assert_true(galaxy.members[5].is_ai)
	for start: int in starts:
		var steps := _hops(galaxy, start)
		for other: int in starts:
			if other != start:
				assert_gt(int(steps[other]), 8, "старты %d и %d разнесены" % [start, other])


func test_targets_use_ally_adjacency() -> void:
	var galaxy := _make(4, 4, PackedInt32Array([1, 1, 2, 2]))
	assert_true(galaxy.friendly(1, 2))
	assert_false(galaxy.friendly(1, 3))
	assert_false(galaxy.friendly(0, 0), "нейтральное ни с кем")
	assert_true(galaxy.friendly(3, 3))
	var expected: Array[int] = []
	for own: int in galaxy.owned_by(1) + galaxy.owned_by(2):
		for next: int in galaxy.neighbors(own):
			if not galaxy.friendly(galaxy.constellations[next - 1].owner, 1) and not expected.has(next):
				expected.append(next)
	expected.sort()
	assert_eq(Array(galaxy.targets(1)), Array(expected))
	var ally_start := galaxy.owned_by(2)[0]
	assert_true(galaxy.targets(1).has(galaxy.neighbors(ally_start)[0]), "сосед союзника — цель")
	assert_false(galaxy.targets(1).has(ally_start), "союзное не цель")
	assert_false(galaxy.targets(1).has(galaxy.owned_by(1)[0]), "своё не цель")


func test_ai_target_prefers_enemy_and_is_deterministic() -> void:
	var galaxy := _make(5, 2)
	var neutral_only := galaxy.targets(2)
	var expected := neutral_only[posmod(hash([galaxy.seed, galaxy.round, 2]), neutral_only.size())]
	assert_eq(galaxy.ai_target(2), expected)
	assert_eq(galaxy.ai_target(2), expected, "повтор — то же")
	var enemy := galaxy.neighbors(galaxy.owned_by(1)[0])[0]
	galaxy.constellations[enemy - 1].owner = 2
	assert_eq(galaxy.ai_target(1), enemy, "вражеское впереди нейтральных")
	galaxy.round = 2
	assert_eq(galaxy.ai_target(1), enemy)
	assert_eq(_make(5, 3).ai_target(3), _make(5, 3).ai_target(3))


func test_begin_attack_rejects_non_target_and_double() -> void:
	var galaxy := _make(6, 3)
	var own := galaxy.owned_by(1)[0]
	assert_false(galaxy.begin_attack(own), "своё")
	assert_false(galaxy.begin_attack(galaxy.owned_by(2)[0]), "не соседнее")
	assert_false(galaxy.begin_attack(0))
	assert_false(galaxy.begin_attack(Balance.CONQUEST_CONSTELLATIONS + 1))
	assert_eq(galaxy.pending, {})
	var target := galaxy.targets(1)[0]
	assert_true(galaxy.begin_attack(target))
	assert_eq(galaxy.pending, {"attacker": 1, "target": target,
			"seed": hash([galaxy.constellations[target - 1].seed, 1])})
	var before := galaxy.pending.duplicate()
	assert_false(galaxy.begin_attack(galaxy.targets(1)[1]), "второй бой при начатом")
	assert_eq(galaxy.pending, before)


func test_battle_teams_attacker_vs_rest_without_teams() -> void:
	var galaxy := _make(7, 4)
	assert_true(galaxy.begin_attack(galaxy.targets(1)[0]))
	assert_eq(Array(galaxy.battle_members()), [1, 2, 3, 4])
	assert_eq(Array(galaxy.battle_teams()), [1, 2, 2, 2])
	var target := galaxy.pending.target as int
	var p := galaxy.battle_params()
	assert_eq(p.seed, galaxy.pending.seed)
	assert_eq(p.star_count, galaxy.constellations[target - 1].stars)
	assert_eq(p.player_count, 4)
	assert_eq(Array(p.teams), [1, 2, 2, 2])
	assert_eq(p.human_players, 1)
	assert_eq(p.difficulty, NORMAL)
	assert_eq(p.special_stars, FEW)
	assert_eq(p.map_size, MapGen.SIZES[MapGen.size_for(p.star_count)])
	assert_eq(p.max_attempts, Balance.CONQUEST_MAP_ATTEMPTS)
	galaxy.pending = {}
	galaxy.turn = 3
	assert_true(galaxy.begin_attack(galaxy.targets(3)[0]))
	assert_eq(Array(galaxy.battle_teams()), [2, 2, 1, 2])


func test_landless_ally_still_fights() -> void:
	var galaxy := _make(8, 4, PackedInt32Array([1, 1, 2, 2]))
	galaxy.constellations[galaxy.owned_by(2)[0] - 1].owner = 0
	galaxy.constellations[galaxy.owned_by(4)[0] - 1].owner = 0
	galaxy.constellations[galaxy.owned_by(3)[0] - 1].owner = 0
	# у команды 2 ни одного созвездия — участники 3 и 4 в бой не идут; 2 без земли идёт за команду
	var enemy := galaxy.targets(1)[0]
	galaxy.constellations[enemy - 1].owner = 3
	assert_true(galaxy.side_has_land(2))
	assert_true(galaxy.side_has_land(4))
	assert_true(galaxy.begin_attack(enemy))
	assert_eq(Array(galaxy.battle_members()), [1, 2, 3, 4])
	assert_eq(Array(galaxy.battle_teams()), [1, 1, 2, 2])
	galaxy.constellations[enemy - 1].owner = 0
	assert_false(galaxy.side_has_land(4))
	assert_eq(Array(galaxy.battle_members()), [1, 2], "сторона без земли выбыла")


func test_resolve_win_transfers_to_attacker_only() -> void:
	var galaxy := _make(9, 4, PackedInt32Array([1, 1, 2, 2]))
	var target := galaxy.targets(1)[0]
	assert_true(galaxy.begin_attack(target))
	galaxy.resolve(true)
	assert_eq(galaxy.constellations[target - 1].owner, 1, "созвездие тому, кто ходил")
	assert_eq(galaxy.owned_by(2).size(), 1, "союзнику ничего")
	assert_eq(galaxy.battles, 1)
	assert_eq(galaxy.pending, {})
	assert_eq(galaxy.turn, 2)


func test_resolve_loss_changes_nothing() -> void:
	var galaxy := _make(10, 3)
	var before := _owners(galaxy)
	assert_true(galaxy.begin_attack(galaxy.targets(1)[0]))
	galaxy.resolve(false)
	assert_eq(_owners(galaxy), before)
	assert_eq(galaxy.battles, 1)
	assert_eq(galaxy.pending, {})
	assert_eq(galaxy.turn, 2)
	assert_eq(galaxy.round, 1)


func test_turn_skips_eliminated() -> void:
	var galaxy := _make(11, 4, PackedInt32Array([1, 1, 2, 2]))
	galaxy.constellations[galaxy.owned_by(2)[0] - 1].owner = 0
	galaxy.constellations[galaxy.owned_by(3)[0] - 1].owner = 0
	assert_true(galaxy.begin_attack(galaxy.targets(1)[0]))
	galaxy.resolve(false)
	assert_eq(galaxy.turn, 4, "2 без своих созвездий и 3 без земли пропущены")
	galaxy.pass_turn()
	assert_eq(galaxy.turn, 1)
	assert_eq(galaxy.round, 2)
	assert_eq(galaxy.battles, 1, "pass_turn без боя")


func test_round_increments_on_wrap() -> void:
	var galaxy := _make(12, 2)
	galaxy.pass_turn()
	assert_eq(galaxy.turn, 2)
	assert_eq(galaxy.round, 1)
	assert_true(galaxy.begin_attack(galaxy.targets(2)[0]))
	galaxy.resolve(true)
	assert_eq(galaxy.turn, 1)
	assert_eq(galaxy.round, 2)


func test_outcome_won_lost_running() -> void:
	var galaxy := _make(13, 2)
	assert_eq(galaxy.outcome(), Galaxy.Outcome.RUNNING)
	galaxy.constellations[galaxy.owned_by(2)[0] - 1].owner = 1
	assert_eq(galaxy.outcome(), Galaxy.Outcome.WON, "нейтральные захватывать не нужно")
	galaxy = _make(13, 2)
	galaxy.constellations[galaxy.owned_by(1)[0] - 1].owner = 2
	assert_eq(galaxy.outcome(), Galaxy.Outcome.LOST)
	var teamed := _make(13, 4, PackedInt32Array([1, 1, 2, 2]))
	teamed.constellations[teamed.owned_by(1)[0] - 1].owner = 0
	assert_eq(teamed.outcome(), Galaxy.Outcome.RUNNING, "союзник ещё держит землю")
	teamed.constellations[teamed.owned_by(3)[0] - 1].owner = 2
	teamed.constellations[teamed.owned_by(4)[0] - 1].owner = 2
	assert_eq(teamed.outcome(), Galaxy.Outcome.WON, "у вражеской команды пусто")


func test_roundtrip_dict_equal() -> void:
	var galaxy := Galaxy.create(7, 4, PackedInt32Array([1, 1, 2, 2]), PlayerState.Difficulty.NORMAL, MapGen.Specials.FEW, Visibility.Mode.AUTO)
	galaxy.begin_attack(galaxy.targets(1)[0])
	var text := JSON.stringify(galaxy.to_dict())
	var copy := Galaxy.from_dict(JSON.parse_string(text))
	assert_not_null(copy)
	assert_eq(JSON.stringify(copy.to_dict()), text)
	assert_eq(copy.constellations[10].pos, galaxy.constellations[10].pos)
	assert_eq(copy.map_size, galaxy.map_size)
	assert_eq(Array(copy.neighbors(5)), Array(galaxy.neighbors(5)), "соседи восстановлены по линиям")
	var big := Galaxy.create(9007199254740993, 2, PackedInt32Array(), NORMAL, FEW, AUTO)
	var restored := Galaxy.from_dict(JSON.parse_string(JSON.stringify(big.to_dict())))
	assert_eq(restored.seed, 9007199254740993, "seed больше 2^53 не теряется в JSON")


func test_speed_saved_and_optional() -> void:
	var fast := Galaxy.create(7, 3, PackedInt32Array(), NORMAL, FEW, AUTO, 2)
	assert_eq(fast.speed, 2)
	var data: Dictionary = JSON.parse_string(JSON.stringify(fast.to_dict()))
	assert_eq(Galaxy.from_dict(data).speed, 2)
	assert_eq(_make(7, 3).speed, Balance.GAME_SPEED_DEFAULT, "по умолчанию — «Нормальная»")
	data.erase("speed")
	var old := Galaxy.from_dict(data)
	assert_not_null(old, "сохранение без поля скорости открывается")
	assert_eq(old.speed, Balance.GAME_SPEED_DEFAULT)
	for broken: Variant in [-1, Balance.GAME_SPEEDS.size(), "1", 0.5]:
		data["speed"] = broken
		assert_null(Galaxy.from_dict(data), str(broken))


func test_pending_survives_reload() -> void:
	var galaxy := _make(14, 3)
	assert_true(galaxy.begin_attack(galaxy.targets(1)[0]))
	var copy := Galaxy.from_dict(JSON.parse_string(JSON.stringify(galaxy.to_dict())))
	assert_not_null(copy)
	assert_eq(copy.pending, galaxy.pending)
	assert_eq(copy.battle_params().seed, galaxy.battle_params().seed)
	assert_eq(LevelIO.to_json(MapGen.generate(copy.battle_params())),
			LevelIO.to_json(MapGen.generate(galaxy.battle_params())), "тот же бой")


func test_from_dict_rejects_garbage() -> void:
	assert_null(Galaxy.from_dict({}))
	var good := _make(15, 3).to_dict()
	assert_not_null(Galaxy.from_dict(JSON.parse_string(JSON.stringify(good))))
	var old := good.duplicate(true)
	old.version = 0
	assert_null(Galaxy.from_dict(old), "старая версия")
	var stranger := good.duplicate(true)
	(stranger.constellations[0] as Dictionary).owner = 4
	assert_null(Galaxy.from_dict(stranger), "владелец вне участников")
	var dangling := good.duplicate(true)
	(dangling.links as Array).append([1, Balance.CONQUEST_CONSTELLATIONS + 1])
	assert_null(Galaxy.from_dict(dangling), "линия на несуществующее")
	var wrong := good.duplicate(true)
	wrong.constellations = "x"
	assert_null(Galaxy.from_dict(wrong), "не тот тип")
	var turn := good.duplicate(true)
	turn.turn = 9
	assert_null(Galaxy.from_dict(turn), "ход участника вне списка")
	var pending := good.duplicate(true)
	pending.pending = {"attacker": 1}
	assert_null(Galaxy.from_dict(pending), "неполный pending")


func test_battle_seed_changes_with_round() -> void:
	var galaxy := _make(16, 2)
	var target := galaxy.targets(1)[0]
	assert_true(galaxy.begin_attack(target))
	var first: int = galaxy.pending.seed
	galaxy.pending = {}
	galaxy.round = 2
	assert_true(galaxy.begin_attack(target))
	assert_ne(galaxy.pending.seed, first)
	assert_eq(galaxy.pending.seed, hash([galaxy.constellations[target - 1].seed, 2]))


func _stats(member: Galaxy.Member) -> Array[int]:
	return [member.attacks, member.wins, member.losses]


func test_resolve_counts_attacks_wins_losses_of_attacker() -> void:
	var galaxy := _make(17, 2)
	assert_true(galaxy.begin_attack(galaxy.targets(1)[0]))
	assert_eq(_stats(galaxy.members[0]), [0, 0, 0] as Array[int], "начатый, но не сыгранный бой ещё не в счёт")
	galaxy.resolve(true)
	assert_eq(_stats(galaxy.members[0]), [1, 1, 0] as Array[int], "захват — победа нападавшего")
	assert_eq(_stats(galaxy.members[1]), [0, 0, 0] as Array[int])
	assert_true(galaxy.begin_attack(galaxy.targets(2)[0]))
	galaxy.resolve(false)
	assert_eq(_stats(galaxy.members[1]), [1, 0, 1] as Array[int], "отбитая атака — поражение нападавшего")
	assert_eq(_stats(galaxy.members[0]), [1, 1, 0] as Array[int], "защитнику ничего не пишется")
	galaxy.pass_turn()
	galaxy.resolve(true)
	assert_eq(_stats(galaxy.members[0]), [1, 1, 0] as Array[int], "пропуск хода и resolve без боя не в счёт")
	assert_eq(_stats(galaxy.members[1]), [1, 0, 1] as Array[int])


func test_member_stats_saved_and_optional() -> void:
	var galaxy := _make(18, 3)
	assert_true(galaxy.begin_attack(galaxy.targets(1)[0]))
	galaxy.resolve(false)
	var data: Dictionary = JSON.parse_string(JSON.stringify(galaxy.to_dict()))
	var copy := Galaxy.from_dict(data)
	assert_eq(_stats(copy.members[0]), [1, 0, 1] as Array[int])
	assert_eq(JSON.stringify(copy.to_dict()), JSON.stringify(galaxy.to_dict()), "без потерь")
	for entry: Dictionary in data.members:
		for key: String in ["attacks", "wins", "losses"]:
			entry.erase(key)
	var old := Galaxy.from_dict(data)
	assert_not_null(old, "сохранение без статистики открывается")
	assert_eq(_stats(old.members[0]), [0, 0, 0] as Array[int])
	for broken: Variant in [-1, "1", 0.5]:
		(data.members[0] as Dictionary)["wins"] = broken
		assert_null(Galaxy.from_dict(data), str(broken))
