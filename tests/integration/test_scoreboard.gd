extends GutTest
## Табличка игроков в бою (дизайн 2026-11-28-scoreboard-and-web, раздел 1): состав и порядок строк,
## блоки команд, «?» под туманом, выбывший игрок, мышь сквозь табличку и место на 1280×720.

const GAME := preload("res://scenes/game/Game.tscn")


## По звезде на игрока в цепочке: звезда i принадлежит игроку i + 1, кораблей на ней ships[i].
## teams[i] — команда игрока i + 1 (0 — без команды).
func _level(ships: Array, teams: Array = []) -> LevelData:
	var players: Array = []
	var stars: Array = []
	var lanes: Array = []
	for i: int in ships.size():
		players.append({"id": i + 1, "team": teams[i] if not teams.is_empty() else 0})
		stars.append({"id": i, "pos": [200 + i * 350, 500], "size": "M", "ships": ships[i], "owner": i + 1})
		if i > 0:
			lanes.append([i - 1, i])
	return LevelIO.parse(JSON.stringify({"size": [2400, 1000], "players": players, "stars": stars,
			"lanes": lanes}))["level"]


func _battle(level: LevelData, options: Dictionary = {}, parent: Node = self) -> Game:
	var game: Game = GAME.instantiate()
	if parent == self:
		add_child_autofree(game)
	else:
		parent.add_child(game)
	game.setup(level, SceneRouter.Mode.RANDOM,
			options.merged({"local_player_id": 1, "fog": Visibility.Mode.OFF}))
	game.set_process(false)
	return game


func _ids(rows: Array[Dictionary]) -> Array:
	return rows.map(func(row: Dictionary) -> int: return row["id"])


func test_without_teams_one_block_by_ships() -> void:
	var game := _battle(_level([10, 30, 20]))
	game.sim.fleets.clear()
	var rows := game.hud.scoreboard.rows()
	assert_eq(_ids(rows), [2, 3, 1])
	assert_eq(rows.map(func(r: Dictionary) -> int: return r["team"]), [0, 0, 0])
	assert_eq(rows[2], {"team": 0, "id": 1, "name": "Вы", "ships": 10, "stars": 1, "hidden": false,
			"out": false, "local": true})
	assert_false(rows[0]["local"])


## Корабли — на звёздах и в полёте, звёзды — те, что игрок держит сейчас.
func test_refresh_counts_fleets_and_held_stars() -> void:
	var game := _battle(_level([40, 30, 20]))
	assert_true(game.sim.cmd_send(1, PackedInt32Array([0]), 1, 0.5))
	game.sim.step(Balance.FIXED_DT)
	game.sim.stars[2].owner = 1
	game.hud.scoreboard.refresh()
	var mine: Dictionary = game.hud.scoreboard.rows()[0]
	assert_eq(mine["id"], 1)
	assert_eq(mine["ships"], game.hud.ships_of(1))
	assert_gt(mine["ships"], 40, "флот и захваченная звезда посчитаны")
	assert_eq(mine["stars"], 2)


func test_teams_own_block_first() -> void:
	var game := _battle(_level([10, 50, 30, 20], [2, 1, 2, 1]))
	var rows := game.hud.scoreboard.rows()
	assert_eq(rows.map(func(r: Dictionary) -> int: return r["team"]), [2, 2, 1, 1])
	assert_eq(_ids(rows), [3, 1, 2, 4], "своя команда сверху, внутри блока — по убыванию кораблей")


func test_fog_hides_opponents_and_their_order() -> void:
	var game := _battle(_level([10, 20, 90, 50]), {"fog": Visibility.Mode.ON})
	assert_not_null(game.fog)
	var rows := game.hud.scoreboard.rows()
	assert_eq(_ids(rows), [1, 2, 3, 4], "скрытые идут по id, а не по силе")
	assert_false(rows[0]["hidden"])
	for row: Dictionary in rows.slice(1):
		assert_true(row["hidden"])
		assert_eq([row["ships"], row["stars"]], [0, 0], "числа противника не попадают и в строки")
	game.sim.stars[1].ships = 99.0
	game.sim.stars[3].ships = 1.0
	game.hud.scoreboard.refresh()
	assert_eq(_ids(game.hud.scoreboard.rows()), [1, 2, 3, 4])


func test_fog_shows_allies() -> void:
	var game := _battle(_level([10, 20, 90, 50], [1, 2, 1, 2]), {"fog": Visibility.Mode.ON})
	var rows := game.hud.scoreboard.rows()
	assert_eq(_ids(rows), [3, 1, 2, 4])
	assert_eq(rows.map(func(r: Dictionary) -> bool: return r["hidden"]), [false, false, true, true])
	assert_eq(rows[0]["ships"], 90)


func test_eliminated_player_stays_with_zeros() -> void:
	for fog: Visibility.Mode in [Visibility.Mode.OFF, Visibility.Mode.ON]:
		var game := _battle(_level([10, 20, 30]), {"fog": fog})
		game.sim.stars[1].owner = 3
		game.hud.scoreboard.refresh()
		var rows := game.hud.scoreboard.rows()
		var last: Dictionary = rows[-1]
		assert_eq(rows.size(), 3, "выбывший остаётся в списке")
		assert_eq(last["id"], 2, "выбывший — внизу блока")
		assert_true(last["out"])
		assert_eq([last["ships"], last["stars"], last["hidden"]], [0, 0, false])


func test_updates_by_timer() -> void:
	var game := _battle(_level([10, 20]))
	game.sim.stars[0].ships = 70.0
	assert_eq(game.hud.scoreboard.rows()[1]["ships"], 10, "до тика таймера строки прежние")
	await wait_seconds(Scoreboard.PERIOD * 2.0)
	assert_eq(game.hud.scoreboard.rows()[0]["ships"], 70)


func test_mouse_passes_through() -> void:
	var game := _battle(_level([10, 20]))
	var board := game.hud.scoreboard
	assert_eq(board.mouse_filter, Control.MOUSE_FILTER_IGNORE)
	for child: Node in board.find_children("*", "Control", true, false):
		assert_eq((child as Control).mouse_filter, Control.MOUSE_FILTER_IGNORE, child.name)


## В положении «вся карта» ни одна звезда не лежит под панелью, а карта не мельче, чем при прежней
## раскладке с полосами сверху (60) и снизу (130): место под ними теперь её.
func test_fit_keeps_stars_clear_of_board() -> void:
	for view: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 900)]:
		for map_seed: int in [1, 2, 7]:
			var viewport := SubViewport.new()
			viewport.size = view
			add_child_autofree(viewport)
			var params := MapGen.Params.new()
			params.seed = map_seed
			params.star_count = 72
			params.player_count = 6
			params.map_size = MapGen.SIZES[MapGen.size_for(params.star_count)]
			params.teams = PackedInt32Array([1, 1, 1, 2, 2, 2])
			var game := _battle(MapGen.generate(params), {}, viewport)
			await wait_process_frames(3)
			game.camera.fit()
			var board := game.hud.panel.get_global_rect()
			var covered: Array[int] = []
			for star: StarState in game.sim.stars:
				var radius := StarView.RADII[star.size] * game.camera.zoom.x
				var spot := game.camera.world_to_screen(star.pos)
				if Rect2(spot - Vector2.ONE * radius, Vector2.ONE * radius * 2.0).intersects(board):
					covered.append(star.id)
				assert_true(Rect2(Vector2.ZERO, view).has_point(spot), "звезда %d на экране" % star.id)
			assert_eq(covered, [] as Array[int], "%s, seed %d: звёзды под панелью" % [view, map_seed])
			var map := game.camera.map_size
			var before := minf((view.x - 276.0) / map.x, (view.y - 190.0) / map.y)
			assert_gt(game.camera.zoom.x, before, "карта не мельче прежней")


## Больше всего строк: 6 игроков в двух командах — таблица целиком внутри панели, ниже «Меню».
func test_six_players_fit_1280x720() -> void:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(1280, 720)
	add_child_autofree(viewport)
	var game := _battle(_level([10, 20, 30, 40, 50, 60], [1, 1, 1, 2, 2, 2]), {}, viewport)
	await wait_process_frames(3)
	var board := game.hud.scoreboard.get_global_rect()
	var menu := game.hud.menu_button
	assert_eq(menu.text, "Меню")
	assert_eq(game.hud.scoreboard.rows().size(), 6)
	assert_true(Rect2(0, 0, 1280, 720).encloses(board), "табличка целиком на экране: %s" % board)
	assert_true(game.hud.panel.get_global_rect().encloses(board), "внутри панели")
	assert_almost_eq(board.size.y, 9 * game.hud.scoreboard.row_height, 0.5, "шапка, 2 команды и 6 строк")
	assert_lt(board.end.y, game.hud.forces.get_global_rect().position.y, "не налезает на «Силы»")
	assert_false(board.intersects(menu.get_global_rect()), "не закрывает «Меню»")
	assert_gt(board.position.y, menu.get_global_rect().end.y, "висит под «Меню»")
	assert_gt(board.position.x, 640.0, "справа")
