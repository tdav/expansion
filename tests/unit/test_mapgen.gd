extends GutTest

const SEEDS := 100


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
	assert_eq(level.players.size(), 4)
	assert_gte(level.stars.size(), 4)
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
