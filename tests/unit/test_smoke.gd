extends GutTest


func test_autoloads_registered() -> void:
	for autoload: String in ["Events", "SaveService", "SettingsService", "AudioService", "SceneRouter"]:
		assert_true(get_tree().root.has_node(autoload), autoload)
	assert_eq(SettingsService.local_player_id, 1)


func test_autoload_signals_exist() -> void:
	for signal_name: String in ["star_captured", "fleet_sent", "game_over", "ui_click", "deny"]:
		assert_true(Events.has_signal(signal_name), signal_name)
	var mode: SceneRouter.Mode = SceneRouter.Mode.TUTORIAL
	assert_eq(mode, 3)


func test_balance_formulas() -> void:
	var star := StarState.new()
	star.size = StarState.Size.L
	assert_eq(Balance.cap(star), 150.0)
	assert_eq(Balance.production(star), 0.0, "нейтрал не производит")
	star.owner = 1
	assert_eq(Balance.production(star), 1.5)
	star.upgrade = StarState.Upgrade.PROD
	star.upgrade_level = 2
	assert_almost_eq(Balance.production(star, 1.1), 3.3, 0.0001)
	assert_eq(Balance.shield_mult(star), 1.0)
	star.upgrade = StarState.Upgrade.SHIELD
	star.upgrade_level = 1
	assert_eq(Balance.shield_mult(star), 1.5)
	assert_eq(Balance.production(star), 1.5)


func test_sim_from_level_copies_state() -> void:
	var level: LevelData = LevelIO.load_file("res://data/levels/test/duel.json")["level"]
	var sim := Sim.from_level(level)
	assert_eq(sim.stars.size(), 7)
	assert_eq(sim.players.size(), 2)
	assert_eq(sim.graph.lanes().size(), 8)
	assert_eq(sim.winner(), -1)
	sim.stars[0].ships = 1.0
	assert_eq(level.stars[0].ships, 30.0, "Sim не должен менять LevelData")
