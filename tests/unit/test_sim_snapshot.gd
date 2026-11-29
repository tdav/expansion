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


# Пачки автопутя отсчитываются от игрового времени снимка: новых полей нет, и копия, поднятая из
# снимка посреди пачки, шлёт в те же моменты, что и оригинал.
func test_waypoint_batches_same_after_restore_and_rerun() -> void:
	var one := _busy_sim()
	var two := _busy_sim()
	assert_eq(two.to_snapshot(), one.to_snapshot(), "два прогона совпадают")
	var copy := Sim.from_level(LevelIO.load_file(DUEL)["level"] as LevelData)
	assert_true(copy.apply_snapshot(_wire(one)))
	var before := one.next_fleet_id
	for i: int in 300:
		one.step(Balance.FIXED_DT)
		two.step(Balance.FIXED_DT)
		copy.step(Balance.FIXED_DT)
	assert_gte(one.next_fleet_id - before, 4, "за 5 с автопуть отправил пачки")
	assert_eq(two.to_snapshot(), one.to_snapshot())
	assert_eq(copy.to_snapshot(), one.to_snapshot())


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


func test_snapshot_does_not_add_unknown_stars() -> void:
	var sim := _busy_sim()
	var snapshot := _wire(sim)
	var extra: Dictionary = (snapshot["stars"][0] as Dictionary).duplicate()
	extra["id"] = 999.0
	(snapshot["stars"] as Array).append(extra)
	var count := sim.stars.size()
	sim.apply_snapshot(snapshot)
	assert_eq(sim.stars.size(), count)
	assert_null(sim.star_by_id(999))


# Снимок приходит из сети: любое неверное поле — партия не меняется и скрипт не падает
func test_broken_snapshot_is_ignored() -> void:
	var sim := _busy_sim()
	var before := sim.to_snapshot()
	var good := _wire(sim)
	good["t"] = 999.0  # применённый хоть частично снимок сразу виден
	var broken: Array[Dictionary] = []
	for key: String in ["v", "t", "stars", "fleets", "players", "moves"]:
		var missing := good.duplicate(true)
		missing.erase(key)
		broken.append(missing)
		var wrong := good.duplicate(true)
		wrong[key] = "мусор"
		broken.append(wrong)
	# [список, поле, негодное значение]; null — поле удалено
	for spec: Array in [["stars", "id", null], ["stars", "pos", [1.0]], ["stars", "owner", "1"],
			["stars", "ships", []], ["stars", "size", 2.0], ["stars", "upgrade_level", 9.0], ["stars", "name", 1.0],
			["fleets", "path", [0.0]], ["fleets", "path", [0.0, 999.0]], ["fleets", "path", "x"],
			["fleets", "leg", 50.0], ["fleets", "leg", -1.0], ["fleets", "count", null],
			["players", "color", "не цвет"], ["players", "ai", 1.0], ["players", "id", null]]:
		var data := good.duplicate(true)
		if spec[2] == null:
			(data[spec[0]][0] as Dictionary).erase(spec[1])
		else:
			data[spec[0]][0][spec[1]] = spec[2]
		broken.append(data)
	for extra: Dictionary in [{"moves": {"1": "x"}}, {"anomalies": [{}]}, {"anomalies": 5.0},
			{"next_fleet_id": []}, {"stars": [5.0]}]:
		var data := good.duplicate(true)
		data.merge(extra, true)
		broken.append(data)
	for data: Dictionary in broken:
		sim.apply_snapshot(data)
		assert_eq(sim.to_snapshot(), before, JSON.stringify(data).left(120))
