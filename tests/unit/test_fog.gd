extends GutTest
## Туман войны: видимость, память увиденного, отрисовка, пределы и плавность камеры, настройка.


# Цепочка 0-1-2-3-4 по горизонтали; 0 — игрока 1, 4 — игрока 2, остальные нейтральны
func _level() -> LevelData:
	var stars: Array = []
	for i: int in 5:
		stars.append({"id": i, "pos": [200 + i * 400, 500], "size": "M", "ships": 10,
				"owner": 1 if i == 0 else (2 if i == 4 else 0)})
	return LevelIO.parse(JSON.stringify({"size": [2200, 1000], "players": [{"id": 1}, {"id": 2}],
			"stars": stars, "lanes": [[0, 1], [1, 2], [2, 3], [3, 4]]}))["level"]


func _game(options: Dictionary = {"fog": Visibility.Mode.ON}, mode: SceneRouter.Mode = SceneRouter.Mode.RANDOM) -> Game:
	var game: Game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child_autofree(game)
	game.setup(_level(), mode, options)
	game.set_process(false)
	return game


func _drawn(game: Game) -> Array:
	var result: Array = game.star_views.keys().filter(
			func(id: int) -> bool: return (game.star_views[id] as StarView).visible)
	result.sort()
	return result


func test_visibility_own_and_neighbors() -> void:
	var sim := Sim.from_level(_level())
	assert_eq(Visibility.compute(sim, 1).keys(), [0, 1])
	sim.stars[2].owner = 1
	var seen: Array = Visibility.compute(sim, 1).keys()
	seen.sort()
	assert_eq(seen, [0, 1, 2, 3])


func test_visibility_eliminated_player_sees_all() -> void:
	var sim := Sim.from_level(_level())
	sim.stars[0].owner = 2
	assert_eq(Visibility.compute(sim, 1).size(), 5)


func test_visibility_fleet_on_visible_lane() -> void:
	var sim := Sim.from_level(_level())
	var visible := Visibility.compute(sim, 1)
	var fleet := FleetState.new()
	fleet.owner = 2
	fleet.path = PackedInt32Array([2, 1])
	assert_true(Visibility.fleet_visible(fleet, visible, 1), "один конец ребра виден")
	fleet.path = PackedInt32Array([4, 3])
	assert_false(Visibility.fleet_visible(fleet, visible, 1))
	fleet.owner = 1
	assert_true(Visibility.fleet_visible(fleet, visible, 1), "свои видны всегда")


func test_visibility_teleport_pair() -> void:
	var sim := Sim.from_level(_level())
	for ids: Vector2i in [Vector2i(0, 4), Vector2i(4, 0)]:
		sim.stars[ids.x].kind = StarState.Kind.TELEPORT
		sim.stars[ids.x].pair = ids.y
	sim._link_warps()
	assert_false(Visibility.compute(sim, 1).has(4), "чужой конец пары не виден")
	assert_false(Visibility.compute(sim, 1).has(3))
	sim.stars[4].owner = 1
	var visible := Visibility.compute(sim, 1)
	assert_true(visible.has(4) and visible.has(3), "обе свои — виден и дальний конец с соседом")


func test_fog_auto_threshold() -> void:
	assert_false(Visibility.enabled(Visibility.Mode.AUTO, 100))
	assert_true(Visibility.enabled(Visibility.Mode.AUTO, 101))
	assert_true(Visibility.enabled(Visibility.Mode.ON, 5))
	assert_false(Visibility.enabled(Visibility.Mode.OFF, 200))
	assert_null(_game({}).fog, "авто на пяти звёздах — без тумана")
	assert_not_null(_game().fog)
	for mode: SceneRouter.Mode in [SceneRouter.Mode.CAMPAIGN, SceneRouter.Mode.TUTORIAL]:
		assert_null(_game({"fog": Visibility.Mode.ON}, mode).fog, "кампания и обучение — без тумана")


func test_fog_setting_in_net_params() -> void:
	for mode: int in Visibility.TITLES.size():
		var data: Dictionary = JSON.parse_string(JSON.stringify({"k": "start", "fog": mode}))
		assert_eq(NetSession.fog_of(data), mode)
	for broken: Variant in [null, -1, 3, 1.5, "1", []]:
		assert_eq(NetSession.fog_of({"fog": broken}), Visibility.Mode.AUTO, str(broken))


func test_unseen_stars_not_drawn() -> void:
	var game := _game()
	assert_eq(_drawn(game), [0, 1])
	assert_eq(game.input_controller.star_at(game.sim.stars[3].pos), -1, "по неувиденной не щёлкнуть")
	assert_eq(game.input_controller.star_at(game.sim.stars[1].pos), 1)


func test_seen_star_remembers_last_owner_and_hides_garrison() -> void:
	var game := _game()
	game.sim.stars[1].owner = 1
	game.refresh_views(1.0)
	game.sim.stars[1].owner = 2
	game.sim.stars[0].owner = 2
	# единственной своей остаётся звезда на другом конце: 1 больше не видна
	game.sim.stars[4].owner = 1
	game.refresh_views(1.0)
	var view: StarView = game.star_views[1]
	assert_true(view.visible and view.fogged)
	assert_eq(view.owner_shown(), 1, "последний увиденный владелец")
	var text := game.hud.tooltip_text_for(game.sim.stars[1])
	assert_true(text.contains("Корабли: ?"))
	assert_false(text.contains("Апгрейд"))


func test_explored_area_grows_on_capture() -> void:
	var game := _game()
	var before := game.fog.area
	assert_eq((game.star_views[2] as StarView).visible, false)
	game.sim.stars[1].owner = 1
	game.refresh_views(0.1)
	assert_eq(_drawn(game), [0, 1, 2])
	assert_true(game.fog.area.encloses(before) and game.fog.area.size.x > before.size.x)
	# появление плавное
	var view: StarView = game.star_views[2]
	assert_between(view.modulate.a, 0.01, 0.5)
	game.refresh_views(FogOfWar.FADE_TIME)
	assert_eq(view.modulate.a, 1.0)
	game.sim.stars[1].owner = 2
	game.refresh_views(0.1)
	assert_eq(_drawn(game), [0, 1, 2], "увиденное остаётся открытым")


func test_camera_bounds_follow_explored_rect() -> void:
	var game := _game()
	var camera := game.camera
	assert_eq(camera.bounds, game.fog.area, "на старте — только своё окружение")
	assert_almost_eq(camera.zoom.x, camera.fit_zoom(game.fog.area), 0.001)
	# область по центру экрана, а если задевает табличку игроков справа — вплотную левее неё
	var half := game.fog.area.size.x * camera.zoom.x / 2.0
	var view_width := camera.view_size().x
	assert_gt(camera.right_reserve, 0.0)
	assert_almost_eq(camera.world_to_screen(game.fog.area.get_center()).x,
			minf(view_width / 2.0, view_width - camera.right_reserve - half), 0.5)
	var start_zoom := camera.zoom.x
	for i: int in 30:
		camera.zoom_at(Vector2(800, 450), 1.0 / CameraRig.ZOOM_STEP)
	assert_almost_eq(camera.target_zoom, start_zoom, 0.001, "дальше открытой области не отъехать")
	camera.pan(Vector2(100000, 100000))
	camera.settle()
	assert_true(camera.position.x <= game.fog.area.end.x and camera.position.y <= game.fog.area.end.y)
	var view_zoom := camera.target_zoom
	var view_position := camera.target_position
	game.sim.stars[1].owner = 1
	game.sim.stars[2].owner = 1
	game.refresh_views(0.1)
	assert_eq(camera.area, game.fog.area)
	camera._process(1.0 / 60.0)
	assert_lt(camera.bounds.size.x, game.fog.area.size.x, "пределы растут не скачком")
	for i: int in 240:
		camera._process(1.0 / 60.0)
	assert_eq(camera.bounds, game.fog.area)
	assert_eq(camera.target_zoom, view_zoom, "рост открытого не меняет масштаб")
	assert_eq(camera.target_position, view_position, "и не двигает вид")
	camera.fly_to_fit()
	camera.settle()
	assert_lt(camera.zoom.x, start_zoom)


## Камера вписывается один раз — на старте; дальше увиденное расширяет только пределы.
## И после «вписать всё» (Home, двойной клик) она не начинает снова ездить за областью.
func test_explored_growth_does_not_move_camera() -> void:
	var game := _game()
	var camera := game.camera
	for touch: int in 2:
		if touch == 1:
			camera.fly_to_fit()
			camera.settle()
		var view_zoom := camera.target_zoom
		var view_position := camera.target_position
		var limits := camera.bounds
		var start_position := camera.position
		var start_zoom := camera.zoom
		game.sim.stars[1 + touch * 2].owner = 1
		game.refresh_views(0.1)
		var still := true  # без ввода ни одного кадра со сдвигом камеры или фона
		for i: int in 240:
			camera._process(1.0 / 60.0)
			still = still and camera.position == start_position and camera.zoom == start_zoom \
					and game.background.scroll == start_position
		assert_true(still, "камера и фон стоят каждый кадр")
		assert_gt(camera.bounds.size.x, limits.size.x, "пределы панорамы растут")
		assert_eq(camera.target_zoom, view_zoom, "масштаб тот же")
		assert_eq(camera.target_position, view_position, "положение то же")
		assert_almost_eq(camera.zoom.x, view_zoom, 0.0001)


## Потеря звезды — вспышка без тряски камеры.
func test_star_loss_does_not_shake_camera() -> void:
	var game := _game()
	game.sim.star_captured.emit(0, 1, 2)
	for i: int in 10:
		game.camera._process(1.0 / 60.0)
		assert_eq(game.camera.offset, Vector2.ZERO)


func test_zoom_interpolates() -> void:
	var game := _game({"fog": Visibility.Mode.OFF})
	var camera := game.camera
	var cursor := Vector2(500, 300)
	var from := camera.zoom.x
	var anchor := camera.screen_to_world(cursor)
	camera.zoom_at(cursor, 1.5)
	assert_eq(camera.zoom.x, from, "масштаб не прыгает сразу")
	var previous := from
	var frames := 0
	while not is_equal_approx(camera.zoom.x, camera.target_zoom) and frames < 120:
		camera._process(1.0 / 60.0)
		assert_true(camera.zoom.x >= previous and camera.zoom.x <= camera.target_zoom + 0.0001, "без перескока")
		assert_almost_eq(camera.screen_to_world(cursor), anchor, Vector2.ONE * 0.01)
		previous = camera.zoom.x
		if frames == 11:
			assert_gt((camera.zoom.x - from) / (camera.target_zoom - from), 0.9, "за 0,2 с почти у цели")
		frames += 1
	assert_almost_eq(camera.zoom.x, camera.target_zoom, 0.0001)
	assert_between(frames, 6, 30, "0,1-0,5 с")
