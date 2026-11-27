extends GutTest
## ИИ на картах с особыми звёздами и 3-й уровень апгрейда.

const NORMAL := PlayerState.Difficulty.NORMAL
const EASY := PlayerState.Difficulty.EASY


# Цепочка звёзд S (лимит 50): 0-1-2-..., xs — координаты по горизонтали (по умолчанию через 90 px)
func _sim(owners: Array[int], ships: Array[float], xs: Array[float] = []) -> Sim:
	var level := LevelData.new()
	for i: int in [1, 2]:
		var p := PlayerState.new()
		p.id = i
		p.is_ai = true
		level.players.append(p)
	for i: int in owners.size():
		var s := StarState.new()
		s.id = i
		s.pos = Vector2(90.0 * i if xs.is_empty() else xs[i], 0)
		s.owner = owners[i]
		s.ships = ships[i]
		level.stars.append(s)
		if i > 0:
			level.lanes.append(Vector2i(i - 1, i))
	return Sim.from_level(level)


func _pair(sim: Sim, a: int, b: int) -> void:
	for ids: Vector2i in [Vector2i(a, b), Vector2i(b, a)]:
		sim.stars[ids.x].kind = StarState.Kind.TELEPORT
		sim.stars[ids.x].pair = ids.y
	sim._link_warps()


func _sends(sim: Sim, difficulty: PlayerState.Difficulty) -> Array[Dictionary]:
	return AI.new(1, difficulty, 0.5, 1).think(sim, 10.0).filter(
			func(c: Dictionary) -> bool: return c["t"] == "send")


func test_ai_moves_surplus_off_pulsar_before_pulse() -> void:
	var sim := _sim([1, 1, 2], [40.0, 40.0, 500.0])
	sim.stars[1].kind = StarState.Kind.PULSAR
	# до импульса далеко: с пульсара не бегут, и подкрепление на него не везут
	sim.elapsed = 5.0
	assert_eq(_sends(sim, EASY).size(), 0)
	sim.elapsed = Balance.PULSAR_PERIOD - 2.5
	var sends := _sends(sim, EASY)
	assert_eq(sends.size(), 1)
	assert_eq(sends[0]["src"], [1])
	assert_eq(sends[0]["dst"], 0)
	assert_true(sim.apply_command(sends[0]))
	assert_lt(sim.stars[1].ships, 1.0, "резерв на пульсаре не держим")


# по ребру ловушки за 3 с из радиуса не выйти: уходить надо раньше
func test_ai_leaves_pulsar_early_enough_for_trap_lane() -> void:
	var sim := _sim([1, 1, 2], [40.0, 40.0, 500.0])
	sim.stars[1].kind = StarState.Kind.PULSAR
	var need := Balance.PULSAR_RADIUS / (Balance.FLEET_SPEED * Balance.TRAP_SPEED_MULT)
	sim.elapsed = Balance.PULSAR_PERIOD - need - 0.5
	var sends := _sends(sim, EASY)
	assert_eq(sends.size(), 1)
	assert_eq(sends[0]["src"], [1])


func test_ai_values_teleport_pair() -> void:
	# из звезды 2 одинаково близко: обычная 1 (5 кораблей) и телепорт 3 (10), пара телепорта — 0
	var sim := _sim([1, 0, 1, 0], [0.0, 5.0, 50.0, 10.0])
	_pair(sim, 0, 3)
	assert_eq(_sends(sim, NORMAL)[0]["dst"], 3)
	# второй конец чужой и не граничит с моими звёздами — надбавки нет
	sim.stars[0].owner = 0
	assert_eq(_sends(sim, NORMAL)[0]["dst"], 1)


func test_ai_waits_for_closed_blocker() -> void:
	var sim := _sim([0, 1, 0], [1.0, 50.0, 30.0])
	sim.stars[0].kind = StarState.Kind.BLOCKER
	sim.elapsed = Balance.BLOCKER_OPEN + 1.0
	assert_eq(_sends(sim, NORMAL).size(), 0, "лучшая цель закрыта — ждём, а не бьём другую")
	sim.elapsed = 0.0
	assert_eq(_sends(sim, NORMAL)[0]["dst"], 0)


func test_ai_path_time_accounts_trap() -> void:
	# ловушка 2 выгоднее по гарнизону, но лететь до неё вдвое дольше
	var sim := _sim([0, 1, 0], [8.0, 50.0, 5.0])
	assert_eq(_sends(sim, NORMAL)[0]["dst"], 2)
	sim.stars[2].kind = StarState.Kind.TRAP
	assert_eq(_sends(sim, NORMAL)[0]["dst"], 0)


func test_ai_attacks_through_warp() -> void:
	# по прямой враг в 9000 px (успел бы дорасти до лимита), через варп — в 90 px
	var sim := _sim([1, 1, 2], [50.0, 0.0, 20.0], [0.0, 9000.0, 9090.0])
	sim.graph = StarGraph.new()
	sim.graph.add_lane(1, 2)
	_pair(sim, 0, 1)
	var sends := _sends(sim, NORMAL)
	assert_eq(sends.size(), 1)
	assert_eq(sends[0]["dst"], 2)


func test_ai_resends_when_target_grows_in_flight() -> void:
	# летящих 14 хватает на нынешний гарнизон врага, но не на тот, что вырастет за 10 с полёта
	var sim := _sim([1, 2, 1], [50.0, 10.0, 14.0], [0.0, 900.0, 1800.0])
	assert_true(sim.cmd_send(1, PackedInt32Array([2]), 1, 1.0))
	var sends := _sends(sim, NORMAL)
	assert_eq(sends.size(), 1)
	assert_eq(sends[0]["src"], [0])


func test_ai_uses_level3_upgrade() -> void:
	var sim := _sim([1, 1, 2], [80.0, 50.0, 500.0])
	sim.stars[0].size = StarState.Size.M
	sim.stars[0].upgrade = StarState.Upgrade.PROD
	sim.stars[0].upgrade_level = 2
	var commands := AI.new(1, NORMAL, 0.5, 1).think(sim, 10.0)
	for command: Dictionary in commands:
		sim.apply_command(command)
	assert_eq(sim.stars[0].upgrade_level, 3)
