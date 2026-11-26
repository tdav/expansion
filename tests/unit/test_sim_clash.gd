extends GutTest
## Встречный бой флотов на маршруте (дизайн 2026-11-26-head-on-clash).

const STEP := Balance.FLEET_SPEED * Balance.FIXED_DT  # px за один шаг


# Цепочка звёзд через 90 px: 0-1-2-...; производство выключено, чтобы числа были точными.
func _sim(owners: Array[int] = [1, 2], ships: float = 50.0) -> Sim:
	var level := LevelData.new()
	for i: int in [1, 2]:
		var p := PlayerState.new()
		p.id = i
		p.prod_bonus = 0.0
		level.players.append(p)
	for i: int in owners.size():
		var s := StarState.new()
		s.id = i
		s.pos = Vector2(90 * i, 0)
		s.owner = owners[i]
		s.ships = ships
		level.stars.append(s)
		if i > 0:
			level.lanes.append(Vector2i(i - 1, i))
	return Sim.from_level(level)


func _fleet(sim: Sim, owner_id: int, count: int, path: Array, progress: float) -> FleetState:
	var fleet := FleetState.new()
	fleet.id = sim.next_fleet_id
	sim.next_fleet_id += 1
	fleet.owner = owner_id
	fleet.count = count
	fleet.path = PackedInt32Array(path)
	fleet.progress = progress
	sim.fleets.append(fleet)
	return fleet


func test_head_on_30_vs_20_leaves_10_continuing() -> void:
	var sim := _sim()
	var a := _fleet(sim, 1, 30, [0, 1], 44.5)
	_fleet(sim, 2, 20, [1, 0], 44.5)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 1)
	assert_same(sim.fleets[0], a)
	assert_eq(a.count, 10)
	assert_almost_eq(a.progress, 44.5 + STEP, 0.001)
	for i: int in 60:
		sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[1].ships, 40.0, "до звезды долетел только остаток")


func test_no_clash_before_fleets_meet() -> void:
	var sim := _sim()
	_fleet(sim, 1, 30, [0, 1], 20.0)
	_fleet(sim, 2, 20, [1, 0], 20.0)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 2)
	assert_eq(sim.recent_clashes.size(), 0)


func test_equal_forces_both_removed() -> void:
	var sim := _sim()
	_fleet(sim, 1, 15, [0, 1], 44.5)
	_fleet(sim, 2, 15, [1, 0], 44.5)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[0].ships, 50.0)
	assert_eq(sim.stars[1].ships, 50.0)


func test_same_owner_no_clash() -> void:
	var sim := _sim([1, 1])
	_fleet(sim, 1, 30, [0, 1], 44.5)
	_fleet(sim, 1, 20, [1, 0], 44.5)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 2)
	assert_eq(sim.recent_clashes.size(), 0)


func test_different_lanes_no_clash() -> void:
	var sim := _sim([1, 0, 2])
	_fleet(sim, 1, 30, [0, 1], 60.0)
	_fleet(sim, 2, 20, [2, 1], 60.0)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 2)
	assert_eq(sim.recent_clashes.size(), 0)


func test_same_direction_no_clash() -> void:
	var sim := _sim([1, 0])
	_fleet(sim, 1, 30, [0, 1], 60.0)
	_fleet(sim, 2, 20, [0, 1], 60.0)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 2)
	assert_eq(sim.recent_clashes.size(), 0)


func test_clash_not_counted_as_move() -> void:
	var sim := _sim()
	_fleet(sim, 1, 30, [0, 1], 44.5)
	_fleet(sim, 2, 20, [1, 0], 44.5)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.moves_of(1), 0)
	assert_eq(sim.moves_of(2), 0)


func test_shield_does_not_work_in_flight() -> void:
	var sim := _sim()
	for star: StarState in sim.stars:
		star.upgrade = StarState.Upgrade.SHIELD
		star.upgrade_level = 2
	var a := _fleet(sim, 1, 30, [0, 1], 44.5)
	_fleet(sim, 2, 20, [1, 0], 44.5)
	sim.step(Balance.FIXED_DT)
	assert_eq(a.count, 10)


func test_dead_fleet_not_reused_in_second_clash() -> void:
	var sim := _sim()
	_fleet(sim, 1, 10, [0, 1], 50.0)
	var far := _fleet(sim, 2, 10, [1, 0], 41.0)
	_fleet(sim, 2, 10, [1, 0], 45.0)  # ближе к флоту 1: встреча с ним первой
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 1)
	assert_same(sim.fleets[0], far)
	assert_eq(far.count, 10)
	assert_eq(sim.recent_clashes.size(), 1)


func test_clash_after_transit_leg_change() -> void:
	var sim := _sim([1, 1, 2])
	_fleet(sim, 1, 10, [0, 1, 2], 89.0)
	_fleet(sim, 2, 30, [2, 1], 89.5)  # почти у звезды 1, но флот пересадки встретит его раньше
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 0, "остаток врага в тот же тик долетел")
	assert_eq(sim.stars[1].ships, 30.0, "на звезду напали 20, а не 30")
	assert_eq(sim.recent_clashes.size(), 1)


# флот долетает до транзитной звезды тем же шагом, которым встречает врага на старом ребре
func test_clash_on_old_leg_before_transit() -> void:
	var sim := _sim([1, 1, 2])
	_fleet(sim, 1, 30, [0, 1, 2], 89.0)
	_fleet(sim, 2, 10, [1, 0], 0.0)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 1)
	assert_eq(sim.fleets[0].count, 20)
	assert_eq(sim.fleets[0].leg, 1)


func test_clash_resolved_before_arrival() -> void:
	var sim := _sim()
	_fleet(sim, 1, 30, [0, 1], 89.0)  # долетит этим же шагом
	_fleet(sim, 2, 10, [1, 0], 0.0)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[1].ships, 30.0, "сначала встреча, потом прибытие 20")


func test_arriving_fleet_destroyed_in_clash_does_not_attack() -> void:
	var sim := _sim()
	var b := _fleet(sim, 2, 10, [1, 0], 0.0)  # первым в списке — прибывающий не обрабатывается раньше
	_fleet(sim, 1, 5, [0, 1], 89.0)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 1)
	assert_eq(b.count, 5)
	assert_eq(sim.stars[1].ships, 50.0)


# две тысячи кадров лага за один вызов: 30 шагов на тройной скорости уводят каждый флот на 135 px
func test_clash_not_skipped_on_large_dt() -> void:
	var sim := _sim()
	sim.game_speed = 3.0
	_fleet(sim, 1, 30, [0, 1], 10.0)
	_fleet(sim, 2, 20, [1, 0], 10.0)
	sim.step(100.0)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[0].ships, 50.0)
	assert_eq(sim.stars[1].ships, 40.0)


func test_clash_record_has_point_owners_and_expires() -> void:
	var sim := _sim()
	_fleet(sim, 1, 15, [0, 1], 44.5)
	_fleet(sim, 2, 15, [1, 0], 44.5)
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.recent_clashes.size(), 1)
	var record: Dictionary = sim.recent_clashes[0]
	assert_almost_eq((record["pos"] as Vector2).x, 44.5 + STEP, 0.001)
	assert_eq(record["owners"], [1, 2])
	assert_eq(record["at"], sim.elapsed)
	for i: int in floori(Balance.CLASH_FX_TIME / Balance.FIXED_DT) - 1:
		sim.step(Balance.FIXED_DT)
	assert_eq(sim.recent_clashes.size(), 1, "ещё свежая")
	for i: int in 3:
		sim.step(Balance.FIXED_DT)
	assert_eq(sim.recent_clashes.size(), 0)


func test_clashes_in_snapshot() -> void:
	var sim := _sim()
	_fleet(sim, 1, 15, [0, 1], 44.5)
	_fleet(sim, 2, 15, [1, 0], 44.5)
	sim.step(Balance.FIXED_DT)
	var wire := JSON.parse_string(JSON.stringify(sim.to_snapshot(), "", true, true)) as Dictionary
	var client := _sim()
	assert_true(client.apply_snapshot(wire))
	assert_eq(client.recent_clashes.size(), 1)
	var got: Dictionary = client.recent_clashes[0]
	var sent: Dictionary = sim.recent_clashes[0]
	assert_eq(got["pos"], sent["pos"])
	assert_eq(got["owners"], sent["owners"])
	# разбор JSON в Godot может расходиться в последнем знаке double
	assert_almost_eq(got["at"] as float, sent["at"] as float, 1e-9)


func test_snapshot_without_clashes_applies() -> void:
	var sim := _sim()
	var old := sim.to_snapshot()
	old.erase("clashes")
	sim.recent_clashes.append({"pos": Vector2.ZERO, "owners": [1, 2], "at": 0.0})
	assert_true(sim.apply_snapshot(old))
	assert_eq(sim.recent_clashes.size(), 0)


func test_snapshot_with_broken_clashes_is_rejected() -> void:
	var sim := _sim()
	for bad: Variant in [5.0, [5.0], [{"pos": [0.0], "owners": [1.0, 2.0], "at": 0.0}],
			[{"pos": [0.0, 0.0], "owners": [1.0], "at": 0.0}],
			[{"pos": [0.0, 0.0], "owners": ["1", 2.0], "at": 0.0}],
			[{"pos": [0.0, 0.0], "owners": [1.0, 2.0]}]]:
		var snapshot := sim.to_snapshot()
		snapshot["clashes"] = bad
		assert_false(sim.apply_snapshot(snapshot), JSON.stringify(bad))
