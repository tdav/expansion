extends GutTest

const EASY := PlayerState.Difficulty.EASY
const NORMAL := PlayerState.Difficulty.NORMAL
const HARD := PlayerState.Difficulty.HARD


class GameStub extends RefCounted:
	var sim: Sim
	var command_sink: Callable
	var received: Array[Dictionary] = []

	func collect(cmd: Dictionary) -> void:
		received.append(cmd)


# Цепочка звёзд S (лимит 50) через 90 px: 0-1-2-...
func _sim(owners: Array[int], ships: Array[float]) -> Sim:
	var level := LevelData.new()
	for i: int in [1, 2]:
		var p := PlayerState.new()
		p.id = i
		p.is_ai = true
		level.players.append(p)
	for i: int in owners.size():
		var s := StarState.new()
		s.id = i
		s.pos = Vector2(90 * i, 0)
		s.owner = owners[i]
		s.ships = ships[i]
		level.stars.append(s)
		if i > 0:
			level.lanes.append(Vector2i(i - 1, i))
	return Sim.from_level(level)


# dt заведомо больше тика любой сложности: каждый вызов — один ход ИИ
func _think(sim: Sim, difficulty: PlayerState.Difficulty) -> Array[Dictionary]:
	return AI.new(1, difficulty, 0.5, 1).think(sim, 10.0)


func _of_type(commands: Array[Dictionary], type: String) -> Array[Dictionary]:
	return commands.filter(func(c: Dictionary) -> bool: return c["t"] == type)


func test_easy_never_upgrades() -> void:
	var sim := _sim([1, 1, 2], [50.0, 50.0, 500.0])
	var ai := AI.new(1, EASY, 0.5, 1)
	for i: int in 20:
		assert_eq(_of_type(ai.think(sim, 10.0), "up").size(), 0)


func test_normal_upgrades_rear_production_and_threatened_shield() -> void:
	var sim := _sim([1, 1, 2], [50.0, 50.0, 500.0])
	var ups := _of_type(_think(sim, NORMAL), "up")
	var kinds: Dictionary = {}
	for cmd: Dictionary in ups:
		kinds[cmd["s"]] = cmd["k"]
	assert_eq(kinds.get(0), int(StarState.Upgrade.PROD))
	assert_eq(kinds.get(1), int(StarState.Upgrade.SHIELD))


func test_targets_only_reachable_stars() -> void:
	# слабая звезда 2 отрезана сильным врагом 1
	var sim := _sim([1, 2, 0], [50.0, 500.0, 1.0])
	assert_eq(_of_type(_think(sim, NORMAL), "send").size(), 0)
	sim.stars[1].ships = 2.0
	var sends := _of_type(_think(sim, NORMAL), "send")
	assert_eq(sends.size(), 1)
	assert_eq(sends[0]["dst"], 1)


func test_rear_reinforces_front() -> void:
	var sim := _sim([1, 1, 1, 2], [40.0, 5.0, 5.0, 500.0])
	var sends := _of_type(_think(sim, EASY), "send")
	assert_eq(sends.size(), 1)
	assert_eq(sends[0]["src"], [0])
	assert_eq(sends[0]["dst"], 2)
	assert_true(sim.apply_command(sends[0]))


func test_does_not_send_below_reserve() -> void:
	# резерв Easy — 30 % лимита S: 15 кораблей
	var sim := _sim([1, 0], [15.0, 0.0])
	assert_eq(_think(sim, EASY).size(), 0)
	sim.stars[0].ships = 40.0
	var commands := _think(sim, EASY)
	assert_eq(commands.size(), 1)
	assert_true(sim.apply_command(commands[0]))
	assert_gte(sim.stars[0].ships, 15.0)


func test_attack_needs_margin_over_defenders() -> void:
	# доступно 35, защитников 30: Easy (запас +40 %) ждёт, Hard (+10 %) бьёт
	var sim := _sim([1, 0], [50.0, 30.0])
	assert_eq(_of_type(_think(sim, EASY), "send").size(), 0)
	assert_eq(_of_type(_think(sim, HARD), "send").size(), 1)


func test_only_hard_coordinates_two_stars() -> void:
	var sim := _sim([1, 0, 1], [40.0, 55.0, 40.0])
	assert_eq(_of_type(_think(sim, NORMAL), "send").size(), 0)
	var sends := _of_type(_think(sim, HARD), "send")
	assert_eq(sends.size(), 2)
	for cmd: Dictionary in sends:
		assert_eq(cmd["dst"], 1)
		sim.apply_command(cmd)
	# враг без маршрутов: без него Sim объявит победу на первом шаге и остановится
	var outsider := StarState.new()
	outsider.id = 3
	outsider.owner = 2
	sim.stars.append(outsider)
	for i: int in 120:
		sim.step(Balance.FIXED_DT)
	assert_eq(sim.stars[1].owner, 1)


func test_full_stars_storm_together_to_break_stalemate() -> void:
	# полные звёзды (лимит 50) ничего не производят: по одной цель не взять, вместе — можно
	var sim := _sim([1, 0, 1], [60.0, 80.0, 60.0])
	var sends := _of_type(_think(sim, NORMAL), "send")
	assert_eq(sends.size(), 2)
	for cmd: Dictionary in sends:
		assert_eq(cmd["dst"], 1)


func test_seeing_ai_does_not_strip_star_under_attack() -> void:
	var sim := _sim([2, 1, 0], [100.0, 40.0, 10.0])
	assert_true(sim.cmd_send(2, PackedInt32Array([0]), 1, 0.4))
	assert_eq(_of_type(_think(sim, NORMAL), "send").size(), 0)
	assert_eq(_of_type(_think(sim, EASY), "send").size(), 1)


func test_think_waits_for_own_tick() -> void:
	var sim := _sim([1, 0], [40.0, 0.0])
	var ai := AI.new(1, EASY, 0.5, 1)
	var calls := 0
	var thoughts := 0
	while calls < 40:  # 4 с игрового времени при тике 2 с
		calls += 1
		if not ai.think(sim, 0.1).is_empty():
			thoughts += 1
	assert_between(thoughts, 1, 2)


func test_hard_gets_production_bonus() -> void:
	var sim := _sim([1, 2], [10.0, 10.0])
	AI.new(1, HARD, 0.5, 1).think(sim, 0.0)
	assert_eq(sim.players[0].prod_bonus, 1.1)
	assert_eq(sim.players[1].prod_bonus, 1.0)


func test_driver_sends_ai_commands_to_sink() -> void:
	var stub := GameStub.new()
	stub.sim = _sim([1, 0, 2], [50.0, 0.0, 50.0])
	stub.sim.players[1].is_ai = false
	stub.command_sink = stub.collect
	var driver: AIDriver = autofree(AIDriver.new())
	driver.setup(stub)
	driver._process(10.0)
	assert_gt(stub.received.size(), 0)
	for cmd: Dictionary in stub.received:
		assert_eq(cmd["p"], 1)
	stub.received.clear()
	stub.sim.paused = true
	driver._process(10.0)
	assert_eq(stub.received.size(), 0)
