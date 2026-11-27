extends GutTest
## Перевод апгрейда «защита ⇄ производство».


# Звезда 0 — игрока 1, 1 — игрока 2, 2 — нейтральная; лимит у S — 50
func _level() -> LevelData:
	var stars: Array = []
	for i: int in 3:
		stars.append({"id": i, "pos": [i * 200, 0], "size": "S", "owner": [1, 2, 0][i], "ships": 30})
	return LevelIO.parse(JSON.stringify({"players": [{"id": 1}, {"id": 2}], "stars": stars,
			"lanes": [[0, 1], [1, 2]]}))["level"]


func _sim(upgrade: StarState.Upgrade, level: int = 3) -> Sim:
	var sim := Sim.from_level(_level())
	for star: StarState in sim.stars:
		star.upgrade = upgrade
		star.upgrade_level = level
	return sim


func _check_switch(from: StarState.Upgrade, to: StarState.Upgrade) -> void:
	for level: int in [1, 2, 3]:
		var sim := _sim(from, level)
		assert_true(sim.cmd_switch_upgrade(1, 0), "уровень %d" % level)
		var star := sim.stars[0]
		assert_eq(star.upgrade, to)
		assert_eq(star.upgrade_level, 1)
		assert_eq(star.ships, 30.0, "бесплатно")
		assert_eq(sim.moves_of(1), 0)
		assert_eq(Balance.shield_mult(star), Balance.SHIELD_MULT[1] if to == StarState.Upgrade.SHIELD else 1.0)
		assert_eq(Balance.production(star), 0.5 * (Balance.PROD_MULT[1] if to == StarState.Upgrade.PROD else 1.0))


func test_switch_shield_to_prod_level1() -> void:
	_check_switch(StarState.Upgrade.SHIELD, StarState.Upgrade.PROD)


func test_switch_prod_to_shield_level1() -> void:
	_check_switch(StarState.Upgrade.PROD, StarState.Upgrade.SHIELD)


func test_switch_denied_level0_or_not_owner() -> void:
	assert_false(_sim(StarState.Upgrade.NONE, 0).cmd_switch_upgrade(1, 0), "апгрейда нет")
	var sim := _sim(StarState.Upgrade.SHIELD)
	for star_id: int in [1, 2, 99]:
		assert_false(sim.cmd_switch_upgrade(1, star_id), "звезда %d" % star_id)
	assert_false(sim.cmd_switch_upgrade(0, 2), "нейтрал не командует")
	sim.is_over = true
	assert_false(sim.cmd_switch_upgrade(1, 0))


func test_switch_cooldown() -> void:
	var sim := _sim(StarState.Upgrade.SHIELD)
	assert_true(sim.cmd_switch_upgrade(1, 0))
	assert_false(sim.cmd_switch_upgrade(1, 0))
	assert_true(sim.cmd_switch_upgrade(2, 1), "пауза у каждой звезды своя")
	sim.elapsed += Balance.UPGRADE_SWITCH_COOLDOWN - 0.01
	assert_false(sim.cmd_switch_upgrade(1, 0))
	sim.elapsed += 0.02
	assert_true(sim.cmd_switch_upgrade(1, 0))
	assert_eq(sim.stars[0].upgrade, StarState.Upgrade.SHIELD)


func test_switch_command_net_roundtrip() -> void:
	var host := _sim(StarState.Upgrade.SHIELD)
	var command: Dictionary = JSON.parse_string(JSON.stringify({"t": "sw", "p": 1, "s": 0}))
	assert_true(host.apply_command(command))
	var client := _sim(StarState.Upgrade.NONE, 0)
	assert_true(client.apply_snapshot(JSON.parse_string(JSON.stringify(host.to_snapshot()))))
	assert_eq(client.stars[0].upgrade, StarState.Upgrade.PROD)
	assert_eq(client.stars[0].switch_ready_at, host.stars[0].switch_ready_at)
	assert_false(client.apply_command(command), "клиент видит паузу")
	for broken: Dictionary in [{"t": "sw", "p": 1}, {"t": "sw", "p": 1, "s": "0"}, {"t": "sw", "s": 0}]:
		assert_false(host.apply_command(broken), str(broken))
	var snapshot := host.to_snapshot()
	snapshot["stars"][0]["switch_ready_at"] = "скоро"
	assert_false(client.apply_snapshot(snapshot))


func test_old_snapshot_without_switch_fields() -> void:
	var sim := _sim(StarState.Upgrade.SHIELD)
	var snapshot := sim.to_snapshot()
	assert_false((snapshot["stars"][0] as Dictionary).has("switch_ready_at"))
	sim.stars[0].switch_ready_at = 100.0
	assert_true(sim.apply_snapshot(snapshot))
	assert_eq(sim.stars[0].switch_ready_at, 0.0)
	assert_false(LevelIO.to_json(_level()).contains("switch_ready_at"))


func test_menu_and_hotkeys_switch() -> void:
	var game: Game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child_autofree(game)
	game.setup(_level(), SceneRouter.Mode.RANDOM, {})
	game.set_process(false)
	var star := game.sim.star_by_id(0)
	star.upgrade = StarState.Upgrade.SHIELD
	star.upgrade_level = 3
	game.upgrade_menu.open(0)
	var other: Button = game.upgrade_menu.buttons[1]
	assert_eq(other.text, "Перевести на производство (E)\n→ уровень 1")
	assert_false(other.disabled)
	game.upgrade(0, StarState.Upgrade.PROD, false)
	assert_eq(star.upgrade, StarState.Upgrade.SHIELD, "массовое действие не переводит")
	other.pressed.emit()
	assert_eq(star.upgrade, StarState.Upgrade.PROD)
	game.upgrade_menu.open(0)
	var back: Button = game.upgrade_menu.buttons[0]
	assert_eq(back.text, "Перевести на защиту (Q)\n→ уровень 1")
	assert_true(back.disabled)
	assert_eq(back.tooltip_text, "Перевести можно через 5 с")


func test_ai_switches_level1_upgrades() -> void:
	# цепочка 0-1-2-3: у 0 и 1 апгрейды, враг только на 3
	var stars: Array = []
	for i: int in 4:
		stars.append({"id": i, "pos": [i * 200, 0], "size": "S", "owner": 2 if i == 3 else 1,
				"ships": 5, "upgrade": "shield", "upgrade_level": 1})
	var sim := Sim.from_level(LevelIO.parse(JSON.stringify({"players": [{"id": 1}, {"id": 2}],
			"stars": stars, "lanes": [[0, 1], [1, 2], [2, 3]]}))["level"])
	var switched := AI.new(1, PlayerState.Difficulty.NORMAL, 0.5, 1).think(sim, 10.0).filter(
			func(c: Dictionary) -> bool: return c["t"] == "sw")
	assert_eq(switched.map(func(c: Dictionary) -> int: return c["s"]), [0], "только глубокий тыл")
