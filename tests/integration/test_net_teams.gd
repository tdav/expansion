extends "res://tests/integration/net_case.gd"
## Командная партия 2 на 2 по сети: хост и клиент против второго клиента и ИИ.


func test_net_team_match() -> void:
	if not await _server():
		return
	var results := await _play("teams", ["host", "client", "client2"])
	if results.values().any(func(r: Dictionary) -> bool: return r.has("error")):
		return
	var expected := [1.0, 1.0, 2.0, 2.0]
	for role: String in results:
		var result: Dictionary = results[role]
		assert_eq(result.get("lobby_teams"), expected, "%s: команды в лобби" % role)
		assert_eq(result["teams"], expected, "%s: команды в партии" % role)
		assert_eq(result.get("passed_ally"), true, "%s: проход через союзную звезду" % role)
		assert_eq(result.get("far_captured"), true, "%s: захват за союзной звездой" % role)
		assert_gt(float(result.get("reinforced", 0)), 0.0, "%s: подкрепление союзнику" % role)
		assert_eq(int(result["winner"]), 1, "%s: победила команда 1" % role)
		assert_eq(result["title"], "Победа команды 1", role)
	assert_eq(int(results["host"]["state"]), Game.State.VICTORY)
	var out: Dictionary = results["client"]
	assert_eq(int(out["state"]), Game.State.VICTORY, "победа команды — и для выбывшего")
	assert_eq(int(results["client2"]["state"]), Game.State.DEFEAT)
	assert_gt(float(out.get("snapshots_eliminated", 0)), 10.0, "выбывший продолжает получать снимки")
	assert_eq(int(out.get("eliminated_state", -1)), Game.State.PLAYING)
	assert_eq(out.get("eliminated_status"), "Вы выбыли — наблюдайте за боем")
	_assert_same_state(results, 20)
