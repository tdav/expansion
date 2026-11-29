extends GutTest


# Цепочка звёзд S через 90 px (1 с полёта на ребро): 0-1-2-...
# bonus = 0 выключает производство, чтобы числа кораблей были точными.
func _sim(owners: Array[int], ships: float = 20.0, bonus: float = 0.0) -> Sim:
	var level := LevelData.new()
	for i: int in [1, 2]:
		var p := PlayerState.new()
		p.id = i
		p.prod_bonus = bonus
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


func _run(sim: Sim, seconds: float) -> void:
	for i: int in roundi(seconds / Balance.FIXED_DT):
		sim.step(Balance.FIXED_DT)


func test_production_stops_at_cap() -> void:
	var sim := _sim([1, 2], 49.0, 1.0)
	_run(sim, 5.0)
	assert_eq(sim.stars[0].ships, 50.0)


func test_production_uses_player_bonus() -> void:
	var sim := _sim([1, 2], 0.0, 2.0)
	_run(sim, 4.0)
	assert_almost_eq(sim.stars[0].ships, 4.0, 0.001)  # S: 0.5/с * 2 * 4 с


func test_neutral_does_not_produce() -> void:
	var sim := _sim([1, 0, 2], 10.0, 1.0)
	_run(sim, 4.0)
	assert_eq(sim.stars[1].ships, 10.0)


func test_send_floors_percentage_and_launches_fleet() -> void:
	var sim := _sim([1, 2], 10.0)
	watch_signals(sim)
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 1, 0.25))
	assert_eq(sim.stars[0].ships, 8.0)
	assert_eq(sim.fleets.size(), 1)
	assert_eq(sim.fleets[0].count, 2)
	assert_signal_emitted_with_parameters(sim, "fleet_launched", [sim.fleets[0].id])


func test_send_from_several_stars_ignores_duplicates() -> void:
	var sim := _sim([1, 1, 2])
	assert_true(sim.cmd_send(1, PackedInt32Array([0, 1, 0]), 2, 0.5))
	assert_eq(sim.fleets.size(), 2)
	assert_eq(sim.stars[0].ships, 10.0)
	assert_eq(sim.moves_of(1), 1)


func test_send_to_unreachable_returns_false() -> void:
	var sim := _sim([1, 0, 2])  # путь к звезде 2 идёт через нейтрала
	assert_false(sim.cmd_send(1, PackedInt32Array([0]), 2, 1.0))
	assert_eq(sim.stars[0].ships, 20.0)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.moves_of(1), 0)


func test_send_rejects_foreign_star_neutral_player_and_bad_values() -> void:
	var sim := _sim([1, 0, 2])
	assert_false(sim.cmd_send(1, PackedInt32Array([2]), 1, 1.0), "чужая звезда")
	assert_false(sim.cmd_send(0, PackedInt32Array([1]), 0, 1.0), "от имени нейтрала")
	assert_false(sim.cmd_send(1, PackedInt32Array([0]), 0, 1.0), "в себя")
	assert_false(sim.cmd_send(1, PackedInt32Array([0]), 99, 1.0), "нет цели")
	assert_false(sim.cmd_send(1, PackedInt32Array([99]), 1, 1.0), "нет источника")
	assert_false(sim.cmd_send(1, PackedInt32Array([0]), 1, 0.0), "0 %")
	assert_false(sim.cmd_send(1, PackedInt32Array([0]), 1, 1.5), "150 %")
	assert_eq(sim.fleets.size(), 0)


func test_path_for_unknown_star_is_empty() -> void:
	var sim := _sim([1, 2])
	assert_eq(sim.path_for(1, 0, 99), PackedInt32Array())
	assert_eq(sim.path_for(1, 99, 0), PackedInt32Array())


func test_send_path_goes_through_own_stars() -> void:
	var sim := _sim([1, 1, 1, 2], 20.0)
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 3, 1.0))
	assert_eq(sim.fleets[0].path, PackedInt32Array([0, 1, 2, 3]))
	_run(sim, 2.5)
	assert_eq(sim.fleets.size(), 1)
	assert_eq(sim.fleets[0].leg, 2)
	assert_eq(sim.stars[1].ships, 20.0, "транзит не сливается с гарнизоном")
	assert_eq(sim.stars[2].ships, 20.0)
	_run(sim, 1.0)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[3].owner, 2)
	assert_eq(sim.stars[3].ships, 0.0)


func test_transit_interrupted_when_waypoint_star_captured() -> void:
	var sim := _sim([1, 1, 1, 2], 20.0)
	sim.stars[0].ships = 30
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 3, 1.0))
	_run(sim, 0.5)
	sim.stars[2].owner = 2
	sim.stars[2].ships = 100
	_run(sim, 5.0)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[2].owner, 2)
	assert_eq(sim.stars[2].ships, 70.0)
	assert_eq(sim.stars[3].ships, 20.0, "до цели флот не долетел")


func test_capture_emits_signal() -> void:
	var sim := _sim([1, 0, 2])
	sim.stars[0].ships = 30
	watch_signals(sim)
	sim.cmd_send(1, PackedInt32Array([0]), 1, 1.0)
	_run(sim, 1.1)
	assert_signal_emitted_with_parameters(sim, "star_captured", [1, 0, 1])
	assert_eq(sim.stars[1].ships, 10.0)


func _in_flight(sim: Sim) -> int:
	var total := 0
	for fleet: FleetState in sim.fleets:
		total += fleet.count
	return total


func test_waypoint_sends_whole_garrison_once_per_batch() -> void:
	var sim := _sim([1, 1, 2], 10.0, 1.0)
	assert_true(sim.cmd_set_waypoint(1, 0, 1))
	_run(sim, 0.9)
	assert_eq(sim.fleets.size(), 0, "до конца пачки звезда не шлёт")
	_run(sim, 0.2)  # граница пачки на 1,0 с: 10 прежних + 0,5 произведённых
	assert_eq(floori(sim.stars[0].ships), 0, "целых кораблей не осталось")
	assert_eq(sim.fleets.size(), 1, "вся пачка — одним флотом")
	assert_eq(sim.fleets[0].count, 10)
	assert_almost_eq(sim.stars[0].ships, 0.55, 0.01, "дробная часть осталась и растёт")


func test_waypoint_chain_delivers_everything_to_the_end() -> void:
	var sim := _sim([1, 1, 1, 2], 0.0, 1.0)
	assert_true(sim.cmd_set_waypoint(1, 0, 1))
	assert_true(sim.cmd_set_waypoint(1, 1, 2))
	_run(sim, 10.0)  # S: 0,5/с — каждая звезда произвела по 5
	sim.players[0].prod_bonus = 0.0
	_run(sim, 5.0)  # всё в пути долетает
	assert_eq(sim.fleets.size(), 0)
	assert_eq(floori(sim.stars[0].ships), 0)
	assert_eq(floori(sim.stars[1].ships), 0)
	assert_almost_eq(sim.stars[0].ships + sim.stars[1].ships + sim.stars[2].ships, 15.0, 0.01)
	# на А и Б остаётся меньше корабля на каждой (дробь ~0,9999 от сложения 1/60 возможна)
	assert_gt(sim.stars[2].ships, 13.0 - 0.001, "в В пришло всё произведённое на А и Б, кроме дробей")


func test_waypoint_star_at_cap_keeps_producing() -> void:
	var sim := _sim([1, 1, 2], 50.0, 1.0)  # S: предел 50
	assert_true(sim.cmd_set_waypoint(1, 0, 1))
	_run(sim, 4.1)
	# звезда 1 полна и не производит: всё сверх 100 произвела звезда 0 после ухода пачки
	var total := sim.stars[0].ships + sim.stars[1].ships + _in_flight(sim)
	assert_almost_eq(total, 100.0 + 0.5 * 3.1, 0.02)
	assert_lt(sim.stars[0].ships, 2.0, "звезда с автопутём не копит")


func test_waypoint_loop_does_not_send() -> void:
	var sim := _sim([1, 1, 2], 10.0, 1.0)
	assert_true(sim.cmd_set_waypoint(1, 0, 1))
	assert_true(sim.cmd_set_waypoint(1, 1, 0))
	_run(sim, 3.1)
	assert_eq(sim.next_fleet_id, 0, "А→Б, Б→А: корабли не летают по кругу")
	assert_almost_eq(sim.stars[0].ships, 11.55, 0.01, "копятся")
	sim = _sim([1, 1, 1, 2], 10.0, 1.0)
	assert_true(sim.cmd_set_waypoint(1, 0, 1))
	assert_true(sim.cmd_set_waypoint(1, 1, 2))
	assert_true(sim.cmd_set_waypoint(1, 2, 0))
	_run(sim, 3.1)
	assert_eq(sim.next_fleet_id, 0, "петля из трёх тоже")


func test_waypoint_into_loop_still_sends() -> void:
	var sim := _sim([1, 1, 1, 2], 10.0, 1.0)
	assert_true(sim.cmd_set_waypoint(1, 0, 1))
	assert_true(sim.cmd_set_waypoint(1, 1, 2))
	assert_true(sim.cmd_set_waypoint(1, 2, 1))
	_run(sim, 1.1)
	assert_eq(sim.fleets.size(), 1, "шлёт только звезда перед петлёй")
	assert_eq(sim.fleets[0].path[0], 0)
	assert_almost_eq(sim.stars[1].ships, 10.55, 0.01)
	assert_almost_eq(sim.stars[2].ships, 10.55, 0.01)


func test_waypoint_without_path_keeps_ships() -> void:
	var sim := _sim([1, 1, 1, 2], 10.0, 1.0)
	assert_true(sim.cmd_set_waypoint(1, 0, 2))
	sim.stars[1].owner = 2
	_run(sim, 4.1)
	assert_almost_eq(sim.stars[0].ships, 12.0, 0.1)
	assert_eq(sim.stars[0].waypoint_target, 2)


func test_set_and_clear_waypoint_validation() -> void:
	var sim := _sim([1, 0, 2])
	assert_false(sim.cmd_set_waypoint(1, 0, 0))
	assert_false(sim.cmd_set_waypoint(1, 0, 2), "нет пути")
	assert_false(sim.cmd_set_waypoint(1, 2, 1), "чужая звезда")
	assert_false(sim.cmd_clear_waypoint(1, 0), "нечего снимать")
	assert_true(sim.cmd_set_waypoint(1, 0, 1))
	assert_false(sim.cmd_clear_waypoint(2, 0))
	assert_true(sim.cmd_clear_waypoint(1, 0))
	assert_eq(sim.stars[0].waypoint_target, -1)


func test_upgrade_cost_deducted_per_level() -> void:
	var sim := _sim([1, 2], 100.0)
	assert_true(sim.cmd_upgrade(1, 0, StarState.Upgrade.PROD))
	assert_eq(sim.stars[0].ships, 80.0)
	assert_false(sim.cmd_upgrade(1, 0, StarState.Upgrade.SHIELD), "другой тип поверх запрещён")
	assert_true(sim.cmd_upgrade(1, 0, StarState.Upgrade.PROD))
	assert_eq(sim.stars[0].ships, 40.0)
	assert_eq(sim.stars[0].upgrade_level, 2)
	assert_false(sim.cmd_upgrade(1, 0, StarState.Upgrade.PROD), "на 3-й уровень не хватает")
	assert_eq(sim.stars[0].ships, 40.0)


func test_upgrade_denied_when_not_enough_ships() -> void:
	var sim := _sim([1, 2], 19.0)
	assert_false(sim.cmd_upgrade(1, 0, StarState.Upgrade.SHIELD))
	assert_false(sim.cmd_upgrade(1, 1, StarState.Upgrade.SHIELD), "чужая звезда")
	assert_false(sim.cmd_upgrade(1, 0, StarState.Upgrade.NONE))
	assert_eq(sim.stars[0].ships, 19.0)
	assert_eq(sim.stars[0].upgrade, StarState.Upgrade.NONE)


func test_moves_counted_for_send_and_waypoint() -> void:
	var sim := _sim([1, 1, 2], 100.0)
	sim.cmd_send(1, PackedInt32Array([0]), 1, 0.5)
	sim.cmd_set_waypoint(1, 0, 1)
	sim.cmd_clear_waypoint(1, 0)
	sim.cmd_upgrade(1, 0, StarState.Upgrade.PROD)
	assert_eq(sim.moves_of(1), 2)
	assert_eq(sim.moves_of(2), 0)


func test_victory_when_enemies_have_no_stars_even_with_fleets_in_flight() -> void:
	var sim := _sim([1, 2, 0], 20.0)
	sim.stars[0].ships = 50
	assert_eq(sim.winner(), -1)
	assert_true(sim.cmd_send(2, PackedInt32Array([1]), 2, 0.5))
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 1, 1.0))
	sim.stars[2].pos = Vector2(5000, 0)  # флот врага ещё долго в пути
	watch_signals(sim)
	_run(sim, 1.1)
	assert_eq(sim.winner(), 1)
	assert_true(sim.is_alive(2), "флот в полёте")
	assert_signal_emitted_with_parameters(sim, "game_over", [1])
	var at := sim.elapsed
	_run(sim, 1.0)
	assert_eq(sim.elapsed, at, "после победы партия стоит")
	assert_signal_emit_count(sim, "game_over", 1)
	assert_false(sim.cmd_send(1, PackedInt32Array([0]), 1, 1.0))


func test_is_alive_without_stars_and_fleets() -> void:
	var sim := _sim([1, 0])
	assert_true(sim.is_alive(1))
	assert_false(sim.is_alive(2))


func test_game_over_without_owners_has_no_winner() -> void:
	var sim := _sim([0, 0])
	watch_signals(sim)
	_run(sim, 0.5)
	assert_signal_emitted_with_parameters(sim, "game_over", [-1])
	assert_signal_emit_count(sim, "game_over", 1)


func test_step_clamps_huge_dt() -> void:
	var sim := _sim([1, 2])
	sim.step(100.0)
	assert_almost_eq(sim.elapsed, Balance.MAX_STEPS_PER_CALL * Balance.FIXED_DT, 0.0001)
	sim.step(Balance.FIXED_DT)  # остаток отброшен: ровно один шаг
	assert_almost_eq(sim.elapsed, (Balance.MAX_STEPS_PER_CALL + 1) * Balance.FIXED_DT, 0.0001)


func test_small_dt_accumulates() -> void:
	var sim := _sim([1, 2])
	for i: int in 4:
		sim.step(Balance.FIXED_DT / 4.0)
	assert_almost_eq(sim.elapsed, Balance.FIXED_DT, 0.0001)


func test_game_speed_scales_travel() -> void:
	var sim := _sim([1, 1, 2])
	sim.game_speed = 2.0
	sim.cmd_send(1, PackedInt32Array([0]), 1, 1.0)
	_run(sim, 0.25)
	assert_almost_eq(sim.fleets[0].progress, 45.0, 0.001)
	assert_almost_eq(sim.elapsed, 0.5, 0.001, "elapsed — игровое время")


func test_paused_does_not_advance() -> void:
	var sim := _sim([1, 1, 2], 10.0, 1.0)
	sim.cmd_send(1, PackedInt32Array([0]), 1, 0.5)
	sim.paused = true
	var before := sim.to_snapshot()
	_run(sim, 2.0)
	assert_eq(sim.to_snapshot(), before)
	assert_eq(sim.elapsed, 0.0)


func test_apply_command_matches_cmd_methods() -> void:
	var direct := _sim([1, 1, 2], 100.0)
	var by_dict := _sim([1, 1, 2], 100.0)
	assert_true(direct.cmd_send(1, PackedInt32Array([0, 1]), 2, 0.5))
	assert_true(direct.cmd_set_waypoint(1, 0, 1))
	assert_true(direct.cmd_set_waypoint(1, 1, 2))
	assert_true(direct.cmd_clear_waypoint(1, 1))
	assert_true(direct.cmd_upgrade(1, 0, StarState.Upgrade.SHIELD))
	for cmd: Dictionary in [
		{"t": "send", "p": 1, "src": [0, 1], "dst": 2, "pct": 0.5},
		{"t": "wp", "p": 1, "src": 0, "dst": 1},
		{"t": "wp", "p": 1, "src": 1, "dst": 2},
		{"t": "wpc", "p": 1, "src": 1},
		{"t": "up", "p": 1, "s": 0, "k": StarState.Upgrade.SHIELD},
	]:
		# через JSON, как по сети: все числа станут float
		assert_true(by_dict.apply_command(JSON.parse_string(JSON.stringify(cmd)) as Dictionary), str(cmd))
	assert_eq(by_dict.to_snapshot(), direct.to_snapshot())


func test_apply_command_rejects_malformed() -> void:
	var sim := _sim([1, 1, 2], 100.0)
	var before := sim.to_snapshot()
	for cmd: Dictionary in [
		{},
		{"t": 5, "p": 1},
		{"t": "boom", "p": 1},
		{"t": "send", "p": 1},
		{"t": "send", "p": "1", "src": [0], "dst": 1, "pct": 1.0},
		{"t": "send", "p": 1, "src": 0, "dst": 1, "pct": 1.0},
		{"t": "send", "p": 1, "src": ["0"], "dst": 1, "pct": 1.0},
		{"t": "send", "p": 1, "src": [0], "dst": 1.5, "pct": 1.0},
		{"t": "send", "p": 1, "src": [0], "dst": 1, "pct": "all"},
		{"t": "wp", "p": 1, "src": [0], "dst": 1},
		{"t": "wpc", "p": 1},
		{"t": "up", "p": 1, "s": 0, "k": 7},
		{"t": "up", "p": 1, "s": 0, "k": null},
	]:
		assert_false(sim.apply_command(cmd), str(cmd))
	assert_eq(sim.to_snapshot(), before)
