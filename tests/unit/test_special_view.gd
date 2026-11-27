extends GutTest
## Вид особых звёзд: вспышка импульса, тултип, дуга телепорта, меню 3-го уровня.
## special.json: 2 и 5 — телепорты, 3 — ловушка, 4 — пульсар (phase 4), 6 — блокиратор (phase 2).

const SCENE := preload("res://scenes/game/Game.tscn")

var game: Game


func before_each() -> void:
	game = SCENE.instantiate()
	add_child_autofree(game)
	game.setup(LevelIO.load_file("res://data/levels/test/special.json")["level"], SceneRouter.Mode.RANDOM, {})
	game.set_process(false)


func test_pulse_fx_once_per_record() -> void:
	var layer := PulseFx.new()
	add_child_autofree(layer)
	layer.bind(game.sim)
	game.sim.recent_pulses.append({"star": 4, "at": 16.0})
	layer.refresh()
	layer.refresh()
	assert_eq(layer.get_child_count(), 1, "запись из прошлого кадра не повторяется")
	assert_eq((layer.get_child(0) as Burst).position, game.sim.star_by_id(4).pos)
	# клиент сети получает те же записи новыми объектами из снимка
	assert_true(game.sim.apply_snapshot(JSON.parse_string(JSON.stringify(game.sim.to_snapshot()))))
	layer.refresh()
	assert_eq(layer.get_child_count(), 1)
	game.sim.recent_pulses.append({"star": 4, "at": 36.0})
	layer.refresh()
	assert_eq(layer.get_child_count(), 2)


func test_tooltip_text_per_kind() -> void:
	var expected := {
		0: [], 2: ["Телепорт", "если обе ваши"], 3: ["Ловушка", "медленнее в 2.0 раза"],
		4: ["Пульсар: импульс через 16 с", "−30%"], 6: ["Блокиратор: открыт, закроется через 13 с"],
	}
	for id: int in expected:
		var text := game.hud.tooltip_text_for(game.sim.star_by_id(id))
		assert_string_contains(text, "Корабли:")
		for part: String in expected[id]:
			assert_string_contains(text, part)
	assert_false(game.hud.tooltip_text_for(game.sim.star_by_id(0)).contains("Пульсар"))
	game.sim.elapsed = 14.0  # 14 + 2 = 16: закрыт ещё 7 с
	assert_string_contains(game.hud.tooltip_text_for(game.sim.star_by_id(6)),
			"закрыт, откроется через 7 с")


func test_tooltip_star_id_follows_hover() -> void:
	game.input_controller.hovered = 4
	game.hud.refresh()
	assert_eq(game.hud.tooltip_star_id, 4)
	game.input_controller.hovered = -1
	game.hud.refresh()
	assert_eq(game.hud.tooltip_star_id, -1)


func test_warp_arc_same_both_ways() -> void:
	var forward := SpecialLaneView.warp_points(Vector2(0, 100), Vector2(400, 100))
	var back := SpecialLaneView.warp_points(Vector2(400, 100), Vector2(0, 100))
	var middle := SpecialLaneView.ARC_POINTS / 2
	assert_eq(forward[0], Vector2(0, 100))
	assert_lt(forward[middle].y, 100.0, "дуга выгнута вверх")
	assert_almost_eq(forward[middle], back[middle], Vector2.ONE * 0.01)


func test_fleet_on_warp_leg_not_drawn() -> void:
	var fleet := FleetState.new()
	fleet.owner = 1
	fleet.count = 10
	fleet.path = PackedInt32Array([2, 5])
	game.sim.fleets.append(fleet)
	game.fleet_layer.refresh()
	assert_eq(game.fleet_layer.dots_drawn, 0)


func test_upgrade_menu_offers_level3_then_max() -> void:
	var star := game.sim.star_by_id(0)
	star.upgrade = StarState.Upgrade.SHIELD
	star.upgrade_level = 2
	game.upgrade_menu.open(0)
	assert_string_contains(game.upgrade_menu.buttons[0].text, "ур. 3 · цена 60")
	star.upgrade_level = 3
	game.upgrade_menu.refresh()
	assert_string_contains(game.upgrade_menu.buttons[0].text, "максимум (ур. 3)")
