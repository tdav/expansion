extends GutTest

const DUEL := "res://data/levels/test/duel.json"


# Партия в разгаре: флоты в полёте, вейпоинт, апгрейд, дробные корабли, ходы.
func _busy_sim() -> Sim:
	var sim := Sim.from_level(LevelIO.load_file(DUEL)["level"] as LevelData)
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 2, 0.75))
	assert_true(sim.cmd_set_waypoint(2, 1, 5))
	for i: int in 437:
		sim.step(Balance.FIXED_DT)
	assert_true(sim.cmd_upgrade(1, 0, StarState.Upgrade.PROD) or sim.cmd_send(1, PackedInt32Array([0]), 3, 1.0))
	assert_gt(sim.fleets.size(), 0)
	return sim


# Тот же путь, что по сети: словарь -> JSON -> словарь
func _wire(sim: Sim) -> Dictionary:
	return JSON.parse_string(JSON.stringify(sim.to_snapshot(), "", true, true)) as Dictionary


func test_snapshot_format() -> void:
	var snapshot := _busy_sim().to_snapshot()
	assert_eq(snapshot["v"], 1)
	assert_gt(snapshot["t"] as float, 7.0)
	assert_eq((snapshot["stars"] as Array).size(), 7)
	assert_eq((snapshot["players"] as Array).size(), 2)
	assert_eq(snapshot["moves"]["2"], 1)


func test_snapshot_roundtrip_equal_state() -> void:
	var sim := _busy_sim()
	var copy := Sim.from_level(LevelIO.load_file(DUEL)["level"] as LevelData)
	copy.apply_snapshot(_wire(sim))
	assert_eq(copy.to_snapshot(), sim.to_snapshot())
	assert_eq(copy.elapsed, sim.elapsed)
	assert_eq(copy.moves_of(1), sim.moves_of(1))


func test_restored_sim_continues_identically() -> void:
	var sim := _busy_sim()
	var copy := Sim.from_level(LevelIO.load_file(DUEL)["level"] as LevelData)
	copy.apply_snapshot(_wire(sim))
	for i: int in 600:
		sim.step(Balance.FIXED_DT)
		copy.step(Balance.FIXED_DT)
	assert_eq(copy.to_snapshot(), sim.to_snapshot())


# Отображение держит ссылки на StarState и массивы Sim
func test_snapshot_keeps_star_references() -> void:
	var sim := _busy_sim()
	var copy := Sim.from_level(LevelIO.load_file(DUEL)["level"] as LevelData)
	var star := copy.stars[0]
	var fleets := copy.fleets
	copy.apply_snapshot(_wire(sim))
	assert_same(copy.stars[0], star)
	assert_eq(star.ships, sim.stars[0].ships)
	assert_eq(fleets.size(), sim.fleets.size())


func test_snapshot_of_other_version_is_ignored() -> void:
	var sim := _busy_sim()
	var before := sim.to_snapshot()
	sim.apply_snapshot({"v": 2, "t": 0.0, "stars": [], "fleets": [], "players": [], "moves": {}})
	assert_eq(sim.to_snapshot(), before)
