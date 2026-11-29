extends GutTest

const SEEDS := 100
const MIN_START_PATH := 700.0  # px: около 8 с полёта


func _params(map_seed: int, star_count: int = 20, player_count: int = 2) -> MapGen.Params:
	var p := MapGen.Params.new()
	p.seed = map_seed
	p.star_count = star_count
	p.player_count = player_count
	return p


func _graph(level: LevelData) -> StarGraph:
	var graph := StarGraph.new()
	for lane: Vector2i in level.lanes:
		graph.add_lane(lane.x, lane.y)
	return graph


func test_same_seed_same_level() -> void:
	var first := LevelIO.to_json(MapGen.generate(_params(7)))
	assert_eq(LevelIO.to_json(MapGen.generate(_params(7))), first)
	assert_ne(LevelIO.to_json(MapGen.generate(_params(8))), first)


func test_graph_connected_100_seeds() -> void:
	for map_seed: int in SEEDS:
		var level := MapGen.generate(_params(map_seed))
		assert_eq(level.stars.size(), 20, "seed %d: число звёзд" % map_seed)
		var ids := PackedInt32Array(level.stars.map(func(s: StarState) -> int: return s.id))
		assert_true(_graph(level).is_connected_graph(ids), "seed %d: граф не связен" % map_seed)


func test_min_distance_respected() -> void:
	for map_seed: int in 20:
		var level := MapGen.generate(_params(map_seed, 40))
		assert_eq(level.stars.size(), 40, "seed %d: 40 звёзд должны помещаться" % map_seed)
		for a: StarState in level.stars:
			assert_true(Rect2(Vector2.ZERO, level.size).has_point(a.pos), "seed %d: звезда вне карты" % map_seed)
			for b: StarState in level.stars:
				if a.id < b.id:
					assert_gte(a.pos.distance_to(b.pos), MapGen.MIN_DISTANCE, "seed %d: %d-%d" % [map_seed, a.id, b.id])


func test_fairness_within_10pct_100_seeds() -> void:
	for player_count: int in [2, 3]:
		for map_seed: int in SEEDS:
			var level := MapGen.generate(_params(map_seed, 20, player_count))
			assert_lte(MapGen.fairness(level), 0.1, "seed %d, игроков %d" % [map_seed, player_count])


func test_fairness_5_and_6_players_100_seeds() -> void:
	for player_count: int in [5, 6]:
		for special: MapGen.Specials in [MapGen.Specials.NONE, MapGen.Specials.FEW, MapGen.Specials.MANY]:
			for map_seed: int in SEEDS:
				var level := MapGen.generate(_big_params(map_seed, player_count, special))
				var message := "seed %d, игроков %d, режим %d" % [map_seed, player_count, special]
				assert_lte(MapGen.fairness(level), 0.1, message)
				assert_eq(level.stars.size(), Balance.DEFAULT_STARS[player_count], message)
				assert_eq(_specials(level).size(), roundi(level.stars.size() * MapGen.SPECIAL_SHARE[special]), message)


## Разнос измеряется длиной пути: соседними по ребру старты быть могут, но тогда ребро длинное.
func test_starts_of_5_and_6_players_are_apart() -> void:
	for player_count: int in [5, 6]:
		for map_seed: int in SEEDS:
			var level := MapGen.generate(_big_params(map_seed, player_count))
			var starts := level.stars.filter(func(s: StarState) -> bool: return s.owner != 0)
			assert_eq(starts.size(), player_count, "seed %d" % map_seed)
			for first: StarState in starts:
				for second: StarState in starts:
					if first.id < second.id:
						assert_gte(_path_length(level, first.id, second.id), MIN_START_PATH,
								"seed %d: старты %d и %d рядом" % [map_seed, first.id, second.id])


## Параметры так, как их задаёт интерфейс: звёзды и размер по умолчанию для числа игроков.
func _big_params(map_seed: int, player_count: int, special: MapGen.Specials = MapGen.Specials.NONE) -> MapGen.Params:
	var p := _params(map_seed, Balance.DEFAULT_STARS[player_count], player_count)
	p.map_size = MapGen.SIZES[Balance.DEFAULT_MAP_SIZE[player_count]]
	p.special_stars = special
	return p


func test_fairness_detects_imbalance() -> void:
	var level := MapGen.generate(_params(1))
	for star: StarState in level.stars:
		if star.owner == 2:
			star.owner = 0
	assert_eq(MapGen.fairness(level), 1.0, "игрок без звёзд — полный перекос")


func test_neutral_garrison_in_range() -> void:
	for map_seed: int in SEEDS:
		for star: StarState in MapGen.generate(_params(map_seed, 30, 3)).stars:
			if star.owner == 0:
				assert_between(star.ships, 5.0, 40.0, "seed %d, звезда %d" % [map_seed, star.id])


func test_level_passes_levelio_validation() -> void:
	for player_count: int in [2, 3, 4]:
		var level := MapGen.generate(_params(11, 24, player_count))
		var result := LevelIO.parse(LevelIO.to_json(level))
		assert_true(result["ok"], str(result["errors"]))


func test_players_and_start_stars() -> void:
	var p := _params(3, 20, 4)
	p.human_players = 2
	p.difficulty = PlayerState.Difficulty.HARD
	var level := MapGen.generate(p)
	assert_eq(level.players.size(), 4)
	assert_eq(level.players.map(func(x: PlayerState) -> bool: return x.is_ai), [false, false, true, true])
	assert_eq(level.players[3].difficulty, PlayerState.Difficulty.HARD)
	assert_eq(level.players[3].prod_bonus, 1.1)
	assert_eq(level.players[0].prod_bonus, 1.0)
	for player: PlayerState in level.players:
		var owned := level.stars.filter(func(s: StarState) -> bool: return s.owner == player.id)
		assert_eq(owned.size(), 1, "у игрока %d одна стартовая звезда" % player.id)


func test_lane_density_adds_lanes() -> void:
	var sparse := _params(5, 30)
	sparse.lane_density = 0.0
	var dense := _params(5, 30)
	dense.lane_density = 1.0
	assert_gt(MapGen.generate(dense).lanes.size(), MapGen.generate(sparse).lanes.size())


func test_extreme_params_do_not_break() -> void:
	var tiny := _params(1, 1, 9)
	var level := MapGen.generate(tiny)
	assert_eq(level.players.size(), Balance.MAX_PLAYERS)
	assert_gte(level.stars.size(), Balance.MAX_PLAYERS)
	var crowded := _params(1, 100, 2)
	crowded.map_size = Vector2i(800, 600)
	var full := MapGen.generate(crowded)
	assert_lt(full.stars.size(), 100, "столько звёзд не помещается — ставим сколько влезло")
	assert_true(LevelIO.parse(LevelIO.to_json(full))["ok"])


# --- Ручная правка в окне MapGen ---

func _preview() -> MapPreview:
	var preview := MapPreview.new()
	preview.size = Vector2(960, 540)  # половина карты 1920x1080
	preview.level = MapGen.generate(_params(2, 8))
	add_child_autofree(preview)
	return preview


func _click(preview: MapPreview, at: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false, pressed: bool = true) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.button_index = button
	event.shift_pressed = shift
	event.pressed = pressed
	preview._gui_input(event)


func test_toggle_lane_adds_and_removes() -> void:
	var preview := _preview()
	var lane: Vector2i = preview.level.lanes[0]
	preview.toggle_lane(lane.y, lane.x)
	assert_false(preview.level.lanes.has(lane))
	preview.toggle_lane(lane.y, lane.x)
	assert_true(preview.level.lanes.has(lane))
	preview.toggle_lane(3, 3)
	assert_false(preview.level.lanes.has(Vector2i(3, 3)))


func test_remove_star_renumbers_and_keeps_level_valid() -> void:
	var preview := _preview()
	preview.level.stars[5].waypoint_target = 2
	preview.level.stars[6].waypoint_target = 7
	var last_pos := preview.level.stars[7].pos
	var kept := preview.level.lanes.filter(func(l: Vector2i) -> bool: return l.x != 2 and l.y != 2).size()
	preview.remove_star(2)
	assert_eq(preview.level.stars.size(), 7)
	assert_eq(preview.level.stars.map(func(s: StarState) -> int: return s.id), range(7))
	assert_eq(preview.level.lanes.size(), kept)
	assert_eq(preview.level.stars[6].pos, last_pos)
	assert_eq(preview.level.stars[4].waypoint_target, -1, "вейпоинт на удалённую звезду снят")
	assert_eq(preview.level.stars[5].waypoint_target, 6, "вейпоинт перенумерован")
	var result := LevelIO.parse(LevelIO.to_json(preview.level))
	assert_true(result["ok"], str(result["errors"]))


func test_drag_moves_star_inside_map() -> void:
	var preview := _preview()
	var star := preview.level.stars[0]
	_click(preview, preview.to_screen(star.pos))
	var motion := InputEventMouseMotion.new()
	motion.position = Vector2(100, 50)
	preview._gui_input(motion)
	assert_eq(star.pos, Vector2(200, 100))
	motion.position = Vector2(-500, 9000)
	preview._gui_input(motion)
	assert_eq(star.pos, Vector2(0, 1080))
	_click(preview, motion.position, MOUSE_BUTTON_LEFT, false, false)
	motion.position = Vector2(300, 300)
	preview._gui_input(motion)
	assert_eq(star.pos, Vector2(0, 1080), "после отпускания звезда не едет")


func test_shift_click_two_stars_toggles_lane() -> void:
	var preview := _preview()
	var lane: Vector2i = preview.level.lanes[0]
	for id: int in [lane.x, lane.y]:
		_click(preview, preview.to_screen(preview.level.stars[id].pos), MOUSE_BUTTON_LEFT, true)
	assert_false(preview.level.lanes.has(lane))


func test_right_click_requests_star_menu() -> void:
	var preview := _preview()
	watch_signals(preview)
	_click(preview, preview.to_screen(preview.level.stars[4].pos), MOUSE_BUTTON_RIGHT)
	assert_signal_emitted_with_parameters(preview, "star_menu_requested", [4])


# --- Особые звёзды ---

func _special_params(map_seed: int, special: MapGen.Specials, star_count: int = 20, player_count: int = 2) -> MapGen.Params:
	var p := _params(map_seed, star_count, player_count)
	p.special_stars = special
	return p


func _specials(level: LevelData) -> Array:
	return level.stars.filter(func(s: StarState) -> bool: return s.kind != StarState.Kind.NORMAL)


## id звезды -> число рёбер от source.
func _steps(level: LevelData, source: int) -> Dictionary:
	var graph := _graph(level)
	var steps: Dictionary = {source: 0}
	var queue: Array[int] = [source]
	var head := 0
	while head < queue.size():
		for next: int in graph.neighbors(queue[head]):
			if not steps.has(next):
				steps[next] = int(steps[queue[head]]) + 1
				queue.append(next)
		head += 1
	return steps


func _path_length(level: LevelData, from: int, to: int) -> float:
	var positions: Dictionary = {}
	for star: StarState in level.stars:
		positions[star.id] = star.pos
	var path := _graph(level).shortest_path(from, to, positions, func(_id: int) -> bool: return true)
	var length := 0.0
	for i: int in path.size() - 1:
		length += (positions[path[i]] as Vector2).distance_to(positions[path[i + 1]])
	return length


func test_special_none_has_only_normal() -> void:
	for map_seed: int in 20:
		var level := MapGen.generate(_special_params(map_seed, MapGen.Specials.NONE))
		assert_eq(_specials(level).size(), 0, "seed %d" % map_seed)
		assert_eq(LevelIO.to_json(level), LevelIO.to_json(MapGen.generate(_params(map_seed))), "NONE — значение по умолчанию")


func test_special_few_ratio() -> void:
	for player_count: int in [2, 3, 4]:
		for star_count: int in [20, 40]:
			for map_seed: int in 20:
				for entry: Array in [[MapGen.Specials.FEW, 0.1], [MapGen.Specials.MANY, 0.2]]:
					var level := MapGen.generate(_special_params(map_seed, entry[0], star_count, player_count))
					var message := "seed %d, звёзд %d, игроков %d, режим %d" % [map_seed, star_count, player_count, entry[0]]
					assert_eq(_specials(level).size(), roundi(level.stars.size() * float(entry[1])), message)


func test_specials_stay_away_from_starts() -> void:
	for map_seed: int in 30:
		var level := MapGen.generate(_special_params(map_seed, MapGen.Specials.MANY, 30, 3))
		for start: StarState in level.stars.filter(func(s: StarState) -> bool: return s.owner != 0):
			assert_eq(start.kind, StarState.Kind.NORMAL, "seed %d: старт обычный" % map_seed)
			var steps := _steps(level, start.id)
			for star: StarState in _specials(level):
				assert_gte(int(steps[star.id]), 2, "seed %d: звезда %d у старта %d" % [map_seed, star.id, start.id])


func test_special_kinds_and_phases() -> void:
	var kinds: Dictionary = {}
	var shifted := 0
	for map_seed: int in 30:
		for star: StarState in _specials(MapGen.generate(_special_params(map_seed, MapGen.Specials.MANY, 30))):
			kinds[star.kind] = true
			var period := 0.0
			if star.kind == StarState.Kind.PULSAR:
				period = Balance.PULSAR_PERIOD
			elif star.kind == StarState.Kind.BLOCKER:
				period = Balance.BLOCKER_OPEN + Balance.BLOCKER_CLOSED
			assert_between(star.phase, 0.0, period, "seed %d, звезда %d" % [map_seed, star.id])
			if star.phase > 0.0:
				shifted += 1
	assert_eq(kinds.size(), 4, "встречаются все четыре типа")
	assert_gt(shifted, 0)


func test_teleports_in_mutual_pairs() -> void:
	var pairs := 0
	for player_count: int in [2, 3, 4, 5, 6]:
		for map_seed: int in 40:
			var level := MapGen.generate(_special_params(map_seed, MapGen.Specials.MANY, 30, player_count))
			assert_true(LevelIO.parse(LevelIO.to_json(level))["ok"], "seed %d" % map_seed)
			var teleports := level.stars.filter(func(s: StarState) -> bool: return s.kind == StarState.Kind.TELEPORT)
			if teleports.is_empty():
				continue
			assert_eq(teleports.size(), 2, "seed %d: одна пара" % map_seed)
			pairs += 1
			var a: StarState = teleports[0]
			var b: StarState = teleports[1]
			assert_eq([a.pair, b.pair], [b.id, a.id], "seed %d: пара взаимна" % map_seed)
			# У самой удалённой по пути пары стартов каждому концу ближе свой старт
			var starts := level.stars.filter(func(s: StarState) -> bool: return s.owner != 0)
			var far: Array[int] = []
			var far_length := -1.0
			for first: StarState in starts:
				for second: StarState in starts:
					if first.id >= second.id:
						continue
					var length := _path_length(level, first.id, second.id)
					if length > far_length:
						far = [first.id, second.id]
						far_length = length
			var lean_a := _path_length(level, a.id, far[0]) - _path_length(level, a.id, far[1])
			var lean_b := _path_length(level, b.id, far[0]) - _path_length(level, b.id, far[1])
			assert_lt(lean_a * lean_b, 0.0, "seed %d: концы в разных половинах" % map_seed)
	assert_gt(pairs, 20, "пары должны встречаться часто")


func test_fairness_with_specials_100_seeds() -> void:
	for player_count: int in [2, 3, 4]:
		for special: MapGen.Specials in [MapGen.Specials.FEW, MapGen.Specials.MANY]:
			for map_seed: int in SEEDS:
				var level := MapGen.generate(_special_params(map_seed, special, 20, player_count))
				assert_lte(MapGen.fairness(level), 0.1, "seed %d, игроков %d, режим %d" % [map_seed, player_count, special])


func test_fairness_weighs_special_stars() -> void:
	var level := MapGen.generate(_params(1))
	var first: StarState = level.stars.filter(func(s: StarState) -> bool: return s.owner == 1)[0]
	var second: StarState = level.stars.filter(func(s: StarState) -> bool: return s.owner == 2)[0]
	# Радиус 0: в ценности только сами старты (оба L)
	assert_eq(MapGen.fairness(level, 0), 0.0)
	for kind: StarState.Kind in [StarState.Kind.PULSAR, StarState.Kind.TRAP, StarState.Kind.BLOCKER, StarState.Kind.TELEPORT]:
		first.kind = kind
		second.kind = StarState.Kind.NORMAL
		assert_gt(MapGen.fairness(level, 0), 0.0, "тип %d меняет ценность старта" % kind)
		second.kind = kind
		assert_eq(MapGen.fairness(level, 0), 0.0, "одинаковые типы — снова поровну")
	assert_gt(MapGen.KIND_WEIGHTS[StarState.Kind.TELEPORT], 1.0, "телепорт ценнее обычной звезды")
	assert_lt(MapGen.KIND_WEIGHTS[StarState.Kind.PULSAR], 1.0, "пульсар дешевле обычной звезды")


func test_same_seed_same_specials() -> void:
	var first := LevelIO.to_json(MapGen.generate(_special_params(7, MapGen.Specials.MANY)))
	assert_eq(LevelIO.to_json(MapGen.generate(_special_params(7, MapGen.Specials.MANY))), first)
	assert_ne(LevelIO.to_json(MapGen.generate(_special_params(8, MapGen.Specials.MANY))), first)


# --- Правка особых звёзд в окне MapGen ---

## Звезда, не соединённая с from обычным ребром и не из skip.
func _unconnected(preview: MapPreview, from: int, skip: int = -1) -> int:
	for id: int in preview.level.stars.size():
		if id != from and id != skip and not preview.level.lanes.has(Vector2i(mini(from, id), maxi(from, id))):
			return id
	return -1


func test_set_kind_resets_phase() -> void:
	var preview := _preview()
	var star := preview.level.stars[3]
	preview.set_kind(3, StarState.Kind.PULSAR)
	assert_eq(star.kind, StarState.Kind.PULSAR)
	star.phase = 5.0
	preview.set_kind(3, StarState.Kind.NORMAL)
	assert_eq([star.kind, star.phase], [StarState.Kind.NORMAL, 0.0])


func test_set_teleport_pair_is_mutual_and_drops_lane() -> void:
	var preview := _preview()
	var lane: Vector2i = preview.level.lanes[0]
	preview.set_teleport_pair(lane.x, lane.y)
	assert_false(preview.level.lanes.has(lane), "обычного ребра между парой быть не должно")
	assert_eq(preview.level.stars[lane.x].pair, lane.y)
	assert_eq(preview.level.stars[lane.y].pair, lane.x)
	preview.toggle_lane(lane.x, lane.y)
	assert_false(preview.level.lanes.has(lane), "ребро между парой не создаётся")


func test_repair_teleport_frees_old_partner() -> void:
	var preview := _preview()
	var second := _unconnected(preview, 0)
	var third := _unconnected(preview, 0, second)
	preview.set_teleport_pair(0, second)
	preview.set_teleport_pair(0, third)
	assert_eq([preview.level.stars[second].kind, preview.level.stars[second].pair], [StarState.Kind.NORMAL, -1])
	preview.set_kind(third, StarState.Kind.TRAP)
	assert_eq([preview.level.stars[0].kind, preview.level.stars[0].pair], [StarState.Kind.NORMAL, -1])
	assert_eq(preview.level.stars[third].pair, -1)


func test_remove_star_remaps_teleport_pair() -> void:
	var preview := _preview()
	preview.set_teleport_pair(4, 6)
	preview.remove_star(2)
	assert_eq([preview.level.stars[3].pair, preview.level.stars[5].pair], [5, 3])
	preview.remove_star(5)
	assert_eq([preview.level.stars[3].kind, preview.level.stars[3].pair], [StarState.Kind.NORMAL, -1])


func test_click_picks_teleport_pair() -> void:
	var preview := _preview()
	var second := _unconnected(preview, 0)
	preview.pick_pair(0)
	_click(preview, preview.to_screen(preview.level.stars[second].pos))
	assert_eq(preview.level.stars[0].pair, second)
	assert_eq(preview.pair_source_id, -1)
	assert_eq(preview.drag_id, -1, "клик выбора пары не тащит звезду")


func test_mapgen_window_generates_selected_specials() -> void:
	var app := MapGenApp.new()
	add_child_autofree(app)
	assert_eq(_specials(app.preview.level).size(), 0)
	app.special_option.select(MapGen.Specials.MANY)
	app.generate()
	assert_eq(_specials(app.preview.level).size(), 4)
	app.menu_star_id = 0
	app.set_star_kind(StarState.Kind.TRAP)
	assert_eq(app.preview.level.stars[0].kind, StarState.Kind.TRAP)


func test_random_battle_has_special_stars_option() -> void:
	var screen: Node = (load("res://scenes/menus/RandomBattle.tscn") as PackedScene).instantiate()
	add_child_autofree(screen)
	var option: OptionButton = screen.get("special_option")
	assert_eq(option.item_count, 3)
	var preview: MapPreview = screen.get("preview")
	assert_eq(_specials(preview.level).size(), 0)
	option.select(MapGen.Specials.MANY)
	option.item_selected.emit(MapGen.Specials.MANY)
	assert_eq(_specials(preview.level).size(), 4)


# --- большие карты (до Balance.MAX_STARS) ---

func test_200_stars_connected_and_fair() -> void:
	for player_count: int in range(2, Balance.MAX_PLAYERS + 1):
		for map_seed: int in range(1, 6):
			var p := _params(map_seed, Balance.MAX_STARS, player_count)
			p.map_size = MapGen.SIZES[MapGen.size_for(Balance.MAX_STARS)]
			var level := MapGen.generate(p)
			var message := "seed %d, игроков %d" % [map_seed, player_count]
			assert_eq(level.stars.size(), Balance.MAX_STARS, message)
			var graph := StarGraph.new()
			for lane: Vector2i in level.lanes:
				graph.add_lane(lane.x, lane.y)
			assert_true(graph.is_connected_graph(PackedInt32Array(range(level.stars.size()))), message)
			assert_lte(MapGen.fairness(level), MapGen.FAIRNESS_TARGET + 0.0001, message)
			var closest := INF
			for a: StarState in level.stars:
				for b: StarState in level.stars:
					if a.id < b.id:
						closest = minf(closest, a.pos.distance_to(b.pos))
			assert_gte(closest, MapGen.MIN_DISTANCE, message)
			assert_eq(LevelIO.parse(LevelIO.to_json(level))["errors"], PackedStringArray(), message)


func test_size_for_grows_with_star_count() -> void:
	assert_eq(MapGen.size_for(20), 0)
	assert_eq(MapGen.size_for(Balance.MAX_STARS), MapGen.SIZES.size() - 1)
	assert_lte(MapGen.size_for(60), MapGen.size_for(120))


func test_star_count_is_capped() -> void:
	var p := _params(1, Balance.MAX_STARS + 50)
	p.map_size = Vector2i(7680, 4320)
	assert_eq(MapGen.generate(p).stars.size(), Balance.MAX_STARS)


func test_level_with_too_many_stars_is_rejected() -> void:
	var stars: Array = range(Balance.MAX_STARS + 1).map(func(i: int) -> Dictionary:
		return {"id": i, "pos": [i * 10, 0], "size": "S"})
	assert_false(LevelIO.parse(JSON.stringify({"players": [{"id": 1}], "stars": stars}))["ok"])


func test_travel_lengths_match_sim_paths() -> void:
	var p := _special_params(3, MapGen.Specials.MANY, 40)
	var sim := Sim.from_level(MapGen.generate(p))
	for star: StarState in sim.stars:
		star.owner = 1 if star.id % 3 != 0 else 2
	sim.elapsed = 17.0
	for ignore: bool in [false, true]:
		var edges: Dictionary = {}
		for src: StarState in sim.stars:
			if src.owner != 1:
				continue
			var lengths := sim.travel_lengths(1, src.id, ignore, edges)
			for dst: StarState in sim.stars:
				var path := sim.path_for(1, src.id, dst.id, ignore)
				var message := "%d -> %d, без блокираторов %s" % [src.id, dst.id, ignore]
				assert_eq(lengths.has(dst.id), not path.is_empty(), message)
				if not path.is_empty():
					assert_almost_eq(float(lengths.get(dst.id, -1.0)), sim.path_time(path) * Balance.FLEET_SPEED, 0.01, message)


func test_max_attempts_default_keeps_result() -> void:
	for map_seed: int in [1, 5, 9]:
		var p := _params(map_seed, 60, 4)
		p.special_stars = MapGen.Specials.FEW
		var explicit := _params(map_seed, 60, 4)
		explicit.special_stars = MapGen.Specials.FEW
		explicit.max_attempts = MapGen.MAX_ATTEMPTS
		assert_eq(p.max_attempts, MapGen.MAX_ATTEMPTS, "по умолчанию — прежнее число попыток")
		assert_eq(LevelIO.to_json(MapGen.generate(explicit)), LevelIO.to_json(MapGen.generate(p)), "seed %d" % map_seed)


func test_max_attempts_limits_work() -> void:
	var p := _params(5, 150, 5)
	p.teams = PackedInt32Array([1, 2, 2, 2, 2])
	p.map_size = MapGen.SIZES[MapGen.size_for(150)]
	p.max_attempts = 5
	var level := MapGen.generate(p)
	assert_not_null(level)
	assert_eq(level.stars.size(), 150)
	assert_eq(level.stars.filter(func(s: StarState) -> bool: return s.owner != 0).size(), 5, "5 стартов")
	# 1 против 4 честности 0.1 не достигает: при одной попытке берётся первая же раскладка
	p.max_attempts = 1
	var first := _params(5, 150, 5)
	first.teams = p.teams
	first.map_size = p.map_size
	first.max_attempts = 0
	assert_eq(LevelIO.to_json(MapGen.generate(first)), LevelIO.to_json(MapGen.generate(p)), "меньше 1 — как 1")


# Доля команды 1 (большей) в суммарной ценности стартовых зон — так же, как считает fairness.
func _large_share(level: LevelData) -> float:
	var graph := _graph(level)
	var values: Array[float] = [0.0, 0.0]
	for team: int in [1, 2]:
		var owned: Array[int] = []
		for star: StarState in level.stars:
			if star.owner != 0 and level.players[star.owner - 1].team == team:
				owned.append(star.id)
		var near := MapGen._hops(graph, owned)
		for star: StarState in level.stars:
			if near.has(star.id) and near[star.id] <= 2:
				values[team - 1] += Balance.PROD[star.size] * MapGen.KIND_WEIGHTS[star.kind]
	return values[0] / (values[0] + values[1])


func test_unequal_teams_get_larger_share() -> void:
	for teams: Array in [[1, 1, 1, 2], [1, 1, 2]]:
		for star_count: int in [Balance.DEFAULT_STARS[teams.size()], 120]:
			var sum := 0.0
			var fair := 0
			for map_seed: int in 20:
				var p := _params(map_seed, star_count, teams.size())
				p.map_size = MapGen.SIZES[maxi(Balance.DEFAULT_MAP_SIZE[teams.size()], MapGen.size_for(star_count))]
				p.teams = PackedInt32Array(teams)
				var level := MapGen.generate(p)
				var share := _large_share(level)
				sum += share
				if MapGen.fairness(level) <= MapGen.FAIRNESS_TARGET:
					fair += 1
					# отклонение не больше FAIRNESS_TARGET от целевых долей 70 на 30
					assert_between(share, 0.67, 0.73, "%s, звёзд %d, seed %d" % [teams, star_count, map_seed])
			gut.p("%s, звёзд %d: средняя доля большой команды %.3f, честных карт %d из 20" % [teams, star_count, sum / 20, fair])
			assert_almost_eq(sum / 20, Balance.TEAM_SHARE_LARGER, 0.02, "%s, звёзд %d" % [teams, star_count])
			assert_gte(fair, 18, "%s, звёзд %d: генератор достигает 70 на 30" % [teams, star_count])


func test_side_shares_equal_sides_unchanged() -> void:
	assert_eq(MapGen._side_shares([1, 1, 1, 1]), PackedFloat64Array([1.0, 1.0, 1.0, 1.0]), "без команд — поровну")
	assert_eq(MapGen._side_shares([2, 2]), PackedFloat64Array([1.0, 1.0]), "равные команды — поровну")
	var shares := MapGen._side_shares([3, 1])
	assert_almost_eq(shares[0], 0.7, 1e-9)
	assert_almost_eq(shares[1], 0.3, 1e-9)
	shares = MapGen._side_shares([1, 2])
	assert_almost_eq(shares[0], 0.3, 1e-9, "порядок сторон любой")
	assert_almost_eq(shares[1], 0.7, 1e-9)
