extends GutTest
## Уровни кампании data/levels/campaign (проходимость и кривую проверяет tools/campaign_check.gd).

const DIR := "res://data/levels/campaign"
const COUNT := 30


func _level(number: int) -> LevelData:
	var loaded := LevelIO.load_file("%s/c%02d.json" % [DIR, number])
	assert_true(loaded["ok"], "c%02d: %s" % [number, loaded["errors"]])
	return loaded["level"]


## [мин. звёзд, макс. звёзд, мин. врагов, макс. врагов, сложность] по разделу W4-A плана
func _band(number: int) -> Array:
	if number <= 5:
		return [5, 8, 1, 1, PlayerState.Difficulty.EASY]
	if number <= 15:
		return [9, 20, 1 if number < 12 else 2, 1 if number < 12 else 2, PlayerState.Difficulty.NORMAL]
	if number <= 25:
		return [18, 30, 2, 3, PlayerState.Difficulty.HARD]
	return [30, 45, 3, 3, PlayerState.Difficulty.HARD]


func test_all_campaign_levels_valid() -> void:
	for number: int in range(1, COUNT + 1):
		var level := _level(number)
		if level == null:
			continue
		var id := "c%02d" % number
		var band := _band(number)
		assert_between(level.stars.size(), band[0] as int, band[1] as int, id + ": звёзды")
		assert_between(level.players.size() - 1, band[2] as int, band[3] as int, id + ": враги")
		for player: PlayerState in level.players:
			assert_eq(player.is_ai, player.id != 1, id + ": человек — только игрок 1")
			if player.is_ai:
				assert_eq(player.difficulty, band[4] as PlayerState.Difficulty, id + ": сложность")
			assert_true(level.stars.any(func(s: StarState) -> bool: return s.owner == player.id),
				"%s: у игрока %d нет звезды" % [id, player.id])

		var graph := StarGraph.new()
		for lane: Vector2i in level.lanes:
			graph.add_lane(lane.x, lane.y)
		var seen: Array[int] = [level.stars[0].id]
		var index := 0
		while index < seen.size():
			for next: int in graph.neighbors(seen[index]):
				if not seen.has(next):
					seen.append(next)
			index += 1
		assert_eq(seen.size(), level.stars.size(), id + ": граф несвязен")

		var bounds := Rect2(Vector2.ZERO, Vector2(level.size))
		for star: StarState in level.stars:
			assert_true(bounds.has_point(star.pos), "%s: звезда %d вне карты" % [id, star.id])

		assert_gt(int(level.challenges.get("time_s", 0)), 0, id + ": time_s")
		assert_gt(int(level.challenges.get("max_moves", 0)), 0, id + ": max_moves")

		assert_eq(level.anomalies.is_empty(), number < 18, id + ": аномалии с c18")
		for anomaly: Dictionary in level.anomalies:
			var pos: Array = anomaly["pos"]
			assert_true(bounds.has_point(Vector2(pos[0] as float, pos[1] as float)), id + ": аномалия вне карты")
			assert_gt(float(anomaly["duration"]), 0.0, id + ": duration")
			assert_gte(float(anomaly["spawn_at"]), 0.0, id + ": spawn_at")
			assert_gte(float(anomaly["amount"]), 1.0, id + ": amount")
			assert_eq(anomaly["effect"], "bonus_ships", id + ": effect")


## Особые звёзды вводятся по одной (c12, c14, c16, c19), с c21 — смешанно.
func test_special_stars_introduced_on_schedule() -> void:
	var first := {
		StarState.Kind.PULSAR: 12, StarState.Kind.TRAP: 14,
		StarState.Kind.BLOCKER: 16, StarState.Kind.TELEPORT: 19,
	}
	var seen: Dictionary = {}  # тип -> номер первого уровня
	for number: int in range(1, COUNT + 1):
		var level := _level(number)
		if level == null:
			continue
		var kinds: Dictionary = {}
		for star: StarState in level.stars:
			if star.kind == StarState.Kind.NORMAL:
				continue
			kinds[star.kind] = true
			assert_eq(star.owner, 0, "c%02d: особая звезда %d на старте" % [number, star.id])
			if not seen.has(star.kind):
				seen[star.kind] = number
		if number >= 21:
			assert_gte(kinds.size(), 2, "c%02d: нужно смешение типов" % number)
		elif first.values().has(number):
			assert_eq(kinds.size(), 1, "c%02d: уровень вводит один тип" % number)
	assert_eq(seen, first)


func test_campaign_ids_sequential_c01_c30() -> void:
	var files := Array(DirAccess.get_files_at(DIR)).filter(func(f: String) -> bool: return f.get_extension() == "json")
	files.sort()
	assert_eq(files.size(), COUNT)
	for number: int in range(1, COUNT + 1):
		var id := "c%02d" % number
		assert_has(files, id + ".json")
		var level := _level(number)
		if level != null:
			assert_eq(level.id, id)


func test_names_unique_and_russian() -> void:
	var russian := RegEx.create_from_string("^[А-ЯЁ][а-яё -]+$")
	var names: Dictionary = {}
	for number: int in range(1, COUNT + 1):
		var level := _level(number)
		if level == null:
			continue
		assert_not_null(russian.search(level.name), "c%02d: «%s»" % [number, level.name])
		assert_false(names.has(level.name.to_lower()), "повтор названия «%s»" % level.name)
		names[level.name.to_lower()] = true
