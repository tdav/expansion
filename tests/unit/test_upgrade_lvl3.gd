extends GutTest
## 3-й уровень апгрейда.


func _sim(ships: float) -> Sim:
	var level := LevelData.new()
	var p := PlayerState.new()
	p.id = 1
	level.players.append(p)
	var s := StarState.new()
	s.owner = 1
	s.ships = ships
	level.stars.append(s)
	return Sim.from_level(level)


func test_upgrade_level3_cost_and_mult() -> void:
	assert_eq(Balance.UPGRADE_COST, [0, 20, 40, 60])
	assert_eq(Balance.PROD_MULT, [1.0, 1.5, 2.0, 2.5])
	assert_eq(Balance.SHIELD_MULT, [1.0, 1.5, 2.0, 2.5])
	for kind: StarState.Upgrade in [StarState.Upgrade.PROD, StarState.Upgrade.SHIELD]:
		var sim := _sim(130.0)
		var star := sim.stars[0]
		for i: int in 3:
			assert_true(sim.cmd_upgrade(1, 0, kind))
		assert_eq(star.upgrade_level, 3)
		assert_eq(star.ships, 10.0)
		star.ships = 100.0
		assert_false(sim.cmd_upgrade(1, 0, kind), "максимум 3")
		assert_eq(star.ships, 100.0)
		var prod := 2.5 if kind == StarState.Upgrade.PROD else 1.0
		var shield := 2.5 if kind == StarState.Upgrade.SHIELD else 1.0
		assert_eq(Balance.production(star), 0.5 * prod)
		assert_eq(Balance.shield_mult(star), shield)
		var parsed := LevelIO.parse(JSON.stringify({"players": [{"id": 1}], "stars": [star.to_dict()]}))
		assert_true(parsed["ok"], str(parsed["errors"]))
		assert_true(_sim(0.0).apply_snapshot(sim.to_snapshot()))
