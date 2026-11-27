extends GutTest

const DUEL := "res://data/levels/test/duel.json"


# Минимальный корректный уровень в виде словаря: тесты портят в нём по одному полю
func _minimal() -> Dictionary:
	return {
		"id": "t", "name": "Тест", "size": [800, 600], "seed": 1,
		"players": [{"id": 1, "ai": false}],
		"stars": [
			{"id": 0, "pos": [100, 100], "size": "S", "owner": 1, "ships": 10},
			{"id": 1, "pos": [300, 100], "size": "M", "owner": 0, "ships": 5},
		],
		"lanes": [[0, 1]],
	}


func _errors_of(data: Dictionary) -> String:
	var result := LevelIO.parse(JSON.stringify(data))
	assert_false(result["ok"], "уровень должен быть отклонён")
	assert_null(result["level"])
	return "\n".join(result["errors"] as PackedStringArray)


func test_minimal_level_is_valid() -> void:
	var result := LevelIO.parse(JSON.stringify(_minimal()))
	assert_true(result["ok"], str(result["errors"]))


func test_parse_duel_roundtrip() -> void:
	var first := LevelIO.load_file(DUEL)
	assert_true(first["ok"], str(first["errors"]))
	var level: LevelData = first["level"]
	assert_eq(level.players.size(), 2)
	assert_eq(level.stars.size(), 7)
	assert_eq(level.lanes.size(), 8)
	assert_eq(level.size, Vector2i(1920, 1080))
	assert_eq(level.stars[4].size, StarState.Size.XL)
	assert_eq(level.players[1].difficulty, PlayerState.Difficulty.NORMAL)

	var second := LevelIO.parse(LevelIO.to_json(level))
	assert_true(second["ok"], str(second["errors"]))
	var copy: LevelData = second["level"]
	assert_eq(copy.id, level.id)
	assert_eq(copy.name, level.name)
	assert_eq(copy.seed, level.seed)
	assert_eq(copy.lanes, level.lanes)
	assert_eq(copy.challenges, level.challenges)
	assert_eq(copy.stars.map(func(s: StarState) -> Dictionary: return s.to_dict()),
		level.stars.map(func(s: StarState) -> Dictionary: return s.to_dict()))
	assert_eq(copy.players.map(func(p: PlayerState) -> Dictionary: return p.to_dict()),
		level.players.map(func(p: PlayerState) -> Dictionary: return p.to_dict()))


func test_save_file_then_load() -> void:
	var level: LevelData = LevelIO.load_file(DUEL)["level"]
	level.anomalies.append({"pos": [960.0, 780.0], "spawn_at": 60.0, "duration": 30.0, "effect": "bonus_ships", "amount": 10.0})
	var path := "user://test_level_roundtrip.json"
	assert_eq(LevelIO.save_file(level, path), OK)
	var result := LevelIO.load_file(path)
	assert_true(result["ok"], str(result["errors"]))
	assert_eq((result["level"] as LevelData).anomalies, level.anomalies)
	DirAccess.remove_absolute(path)


func test_load_missing_file_returns_error() -> void:
	var result := LevelIO.load_file("res://data/levels/test/net_takogo.json")
	assert_false(result["ok"])
	assert_gt((result["errors"] as PackedStringArray).size(), 0)


func test_rejects_lane_to_missing_star() -> void:
	var data := _minimal()
	data["lanes"] = [[0, 99]]
	assert_string_contains(_errors_of(data), "99")


func test_rejects_duplicate_star_id() -> void:
	var data := _minimal()
	data["stars"][1]["id"] = 0
	data["lanes"] = []
	assert_string_contains(_errors_of(data), "повтор")


func test_six_players_get_distinct_colors() -> void:
	var data := {"players": range(1, Balance.MAX_PLAYERS + 1).map(func(id: int) -> Dictionary: return {"id": id}),
			"stars": [{"id": 0, "pos": [10, 10], "size": "S"}]}
	var result := LevelIO.parse(JSON.stringify(data))
	assert_true(result["ok"], str(result["errors"]))
	assert_eq(PlayerState.DEFAULT_COLORS.size(), Balance.MAX_PLAYERS)
	var colors: Dictionary = {}
	for player: PlayerState in (result["level"] as LevelData).players:
		colors[player.color] = true
		assert_eq(player.color, Color(PlayerState.DEFAULT_COLORS[player.id - 1]))
	for color: Color in [Palette.NEUTRAL] + Palette.KIND_COLORS:
		colors[color] = true
	# 6 игроков + нейтраль + 4 особых типа (KIND_COLORS[0] — тот же нейтральный)
	assert_eq(colors.size(), Balance.MAX_PLAYERS + Palette.KIND_COLORS.size())


func test_rejects_no_players() -> void:
	var data := _minimal()
	data["players"] = []
	assert_string_contains(_errors_of(data), "игрок")
	data.erase("players")
	assert_string_contains(_errors_of(data), "игрок")


func test_rejects_unknown_size() -> void:
	var data := _minimal()
	data["stars"][0]["size"] = "XXL"
	assert_string_contains(_errors_of(data), "XXL")


func test_rejects_owner_without_player() -> void:
	var data := _minimal()
	data["stars"][0]["owner"] = 3
	assert_string_contains(_errors_of(data), "3")


func test_rejects_broken_json_and_wrong_types() -> void:
	for text: String in ["", "{", "[]", "42", "null"]:
		assert_false(LevelIO.parse(text)["ok"], "текст: '%s'" % text)
	# Неверные типы не должны ронять разбор
	var broken: Array[Array] = [
		["players", 5], ["players", [7]], ["players", [{"id": "1"}]], ["players", [{"id": 1, "difficulty": 2}]],
		["players", [{"id": Balance.MAX_PLAYERS + 1}]], ["players", [{"id": 1}, {"id": 1}]],
		["stars", "нет"], ["stars", []], ["stars", [null]], ["stars", [{"id": 0}]],
		["stars", [{"id": 0.5, "pos": [0, 0], "size": "S"}]],
		["stars", [{"id": 0, "pos": [0], "size": "S"}]],
		["stars", [{"id": 0, "pos": ["a", 0], "size": "S"}]],
		["stars", [{"id": 0, "pos": [0, 0], "size": "S", "ships": "много"}]],
		["stars", [{"id": 0, "pos": [0, 0], "size": "S", "upgrade": "laser"}]],
		["stars", [{"id": 0, "pos": [0, 0], "size": "S", "upgrade_level": 4}]],
		["stars", [{"id": 0, "pos": [0, 0], "size": "S", "waypoint_target": 42}]],
		["lanes", {}], ["lanes", [[0]]], ["lanes", [["0", 1]]], ["lanes", [[0, 0]]], ["lanes", [[0, 1], [1, 0]]],
		["size", [800]], ["size", "big"], ["id", 5], ["seed", "x"],
		["anomalies", [1]], ["challenges", []],
	]
	for pair: Array in broken:
		var data := _minimal()
		data[pair[0]] = pair[1]
		var result := LevelIO.parse(JSON.stringify(data))
		assert_false(result["ok"], "поле %s = %s" % [pair[0], pair[1]])


func test_state_dicts_survive_json() -> void:
	var fleet := FleetState.new()
	fleet.id = 3
	fleet.owner = 2
	fleet.count = 17
	fleet.path = PackedInt32Array([0, 2, 4])
	fleet.leg = 1
	fleet.progress = 12.5
	var fleet_copy := FleetState.from_dict(JSON.parse_string(JSON.stringify(fleet.to_dict())))
	assert_eq(fleet_copy.to_dict(), fleet.to_dict())
	assert_eq(fleet_copy.path, fleet.path)

	var player := PlayerState.new()
	player.id = 2
	player.color = Color("#ab47bc")
	player.is_ai = true
	player.is_remote = true
	player.difficulty = PlayerState.Difficulty.HARD
	player.aggression = 0.75
	player.prod_bonus = 1.1
	var player_copy := PlayerState.from_dict(JSON.parse_string(JSON.stringify(player.to_dict())))
	assert_eq(player_copy.to_dict(), player.to_dict())
	assert_true(player_copy.is_remote and player_copy.is_ai)

	var star := StarState.new()
	star.id = 9
	star.pos = Vector2(12.5, 40)
	star.size = StarState.Size.L
	star.owner = 1
	star.ships = 33.5
	star.upgrade = StarState.Upgrade.SHIELD
	star.upgrade_level = 2
	star.waypoint_target = 4
	star.name = "Вега"
	var star_copy := StarState.from_dict(JSON.parse_string(JSON.stringify(star.to_dict())))
	assert_eq(star_copy.to_dict(), star.to_dict())
	assert_eq(star_copy.waypoint_target, 4)


func test_player_default_color_by_id() -> void:
	assert_eq(PlayerState.from_dict({"id": 1}).color, Color("#4fc3f7"))
	assert_eq(PlayerState.from_dict({"id": 4}).color, Color("#ab47bc"))
