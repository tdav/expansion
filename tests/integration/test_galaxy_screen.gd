extends GutTest
## Экран галактики на отдельном файле сохранения и сцене-заглушке боя: настоящую партию не трогаем.

const SCENE := "res://scenes/menus/ConquestGalaxy.tscn"
const PATH := "user://test_galaxy_screen.json"
const STUB := "res://tests/unit/router_stub/GameStub.tscn"

var real_path: String
var real_galaxy: Galaxy


func before_all() -> void:
	real_path = ConquestService.path
	real_galaxy = ConquestService.galaxy


func before_each() -> void:
	ConquestService.path = PATH
	ConquestService.last_battle = {}
	ConquestService.new_galaxy(31, 3, PackedInt32Array(), PlayerState.Difficulty.NORMAL, MapGen.Specials.NONE,
			Visibility.Mode.OFF)


func after_each() -> void:
	SceneRouter.game_scene = SceneRouter.GAME_SCENE
	if get_tree().current_scene != null:
		get_tree().current_scene.free()
	DirAccess.remove_absolute(PATH)


func after_all() -> void:
	ConquestService.path = real_path
	ConquestService.galaxy = real_galaxy
	ConquestService.last_battle = {}


func open() -> GalaxyScreen:
	var screen: GalaxyScreen = (load(SCENE) as PackedScene).instantiate()
	add_child_autofree(screen)
	return screen


func saved_pending() -> Dictionary:
	return (JSON.parse_string(FileAccess.get_file_as_string(PATH)) as Dictionary).pending


func test_map_has_no_node_per_constellation() -> void:
	var screen := open()
	assert_eq(screen.galaxy.constellations.size(), Balance.CONQUEST_CONSTELLATIONS)
	assert_eq(screen.view.get_child_count(), 2, "только слои названий и эффектов: 1000 точек рисуются одним _draw")


func test_player_turn_camera_shows_own_area() -> void:
	var screen := open()
	await wait_seconds(1.3)
	var camera := screen.camera
	var fit := camera.fit_zoom(Rect2(Vector2.ZERO, screen.galaxy.map_size))
	assert_gt(camera.zoom.x, fit * 1.5, "камера подлетела ближе вписанной галактики")
	var view := Rect2(Vector2.ZERO, camera.view_size())
	for id: int in screen.galaxy.owned_by(1):
		assert_true(view.has_point(camera.world_to_screen(screen.galaxy.constellations[id - 1].pos)),
				"своё созвездие %d в кадре" % id)


func test_menu_fades_out_before_leaving() -> void:
	var screen := open()
	var trail: Array[int] = []
	screen.leave(func() -> void: trail.append(1))
	screen.leave(func() -> void: trail.append(2))
	assert_eq(trail.size(), 0, "сразу сцена не меняется")
	await wait_seconds(GalaxyScreen.FADE_TIME + 0.1)
	assert_eq(trail, [1] as Array[int], "один уход, после затемнения")
	assert_almost_eq(screen.veil.modulate.a, 1.0, 0.01)


func test_player_turn_highlights_targets() -> void:
	var screen := open()
	assert_eq(screen.phase, GalaxyScreen.Phase.PLAYER)
	assert_eq(screen.view.highlighted, ConquestService.galaxy.targets(1))
	assert_true(screen.action_button.disabled, "без выбранной цели атаковать нечего")


func test_pick_target_starts_battle() -> void:
	SceneRouter.game_scene = STUB
	var screen := open()
	var target := ConquestService.galaxy.targets(1)[0]
	screen.view.picked.emit(target)
	assert_eq(screen.view.selected, target)
	assert_false(screen.action_button.disabled)
	screen.action_button.pressed.emit()
	await wait_seconds(GalaxyScreen.FADE_TIME + 0.1)  # бой начинается после затемнения экрана
	assert_eq(int(ConquestService.galaxy.pending.target), target)
	assert_eq(int(saved_pending().attacker), 1, "бой записан в файл до смены сцены")
	await wait_process_frames(2)  # смена сцены отложена: дать заглушке встать в дерево


func test_pick_own_constellation_cannot_attack() -> void:
	var screen := open()
	screen.view.picked.emit(ConquestService.galaxy.owned_by(1)[0])
	assert_true(screen.action_button.disabled)
	screen.view.picked.emit(-1)
	assert_eq(screen.view.selected, -1)


func test_ai_turn_offers_battle_with_ai_as_attacker() -> void:
	SceneRouter.game_scene = STUB
	ConquestService.galaxy.turn = 2
	var screen := open()
	assert_eq(screen.phase, GalaxyScreen.Phase.AI)
	assert_eq(screen.action_button.text, "В бой")
	assert_string_contains(screen.info_text.text, "Вы защищаете")
	screen.view.picked.emit(ConquestService.galaxy.targets(1)[0])
	assert_eq(screen.view.selected, -1, "в ход ИИ выбор цели игроком не действует")
	screen.action_button.pressed.emit()
	await wait_seconds(GalaxyScreen.FADE_TIME + 0.1)
	assert_eq(int(ConquestService.galaxy.pending.attacker), 2)
	assert_eq(int(ConquestService.galaxy.pending.target), ConquestService.galaxy.ai_target(2))
	await wait_process_frames(2)


func test_unfinished_battle_resumes_same_fight() -> void:
	SceneRouter.game_scene = STUB
	var galaxy := ConquestService.galaxy
	galaxy.begin_attack(galaxy.targets(1)[0])
	var pending := galaxy.pending.duplicate()
	var screen := open()
	assert_eq(screen.phase, GalaxyScreen.Phase.PENDING)
	assert_eq(screen.info_title.text, "Бой не завершён")
	screen.action_button.pressed.emit()
	await wait_seconds(GalaxyScreen.FADE_TIME + 0.1)
	await wait_physics_frames(2)
	assert_eq(galaxy.pending, pending, "тот же бой: нападающий, цель и seed")
	var stub := get_tree().current_scene
	assert_not_null(stub)
	assert_eq(stub.get("calls"), 1, "бой поднят")


func test_last_battle_played_then_cleared() -> void:
	var galaxy := ConquestService.galaxy
	var target := galaxy.targets(1)[0]
	galaxy.begin_attack(target)
	ConquestService.finish_battle(true)
	assert_eq(galaxy.turn, 2)
	var screen := open()
	watch_signals(screen.view)
	assert_eq(screen.phase, GalaxyScreen.Phase.REPLAY)
	assert_true(ConquestService.last_battle.is_empty(), "повторно анимация не проиграется")
	await wait_for_signal(screen.view.played, 3.0)
	assert_signal_emitted(screen.view, "played")
	await wait_seconds(0.6)
	assert_eq(screen.phase, GalaxyScreen.Phase.AI, "после захвата — ход ИИ 2")


func test_star_count_words() -> void:
	var screen := open()
	var c := ConquestService.galaxy.constellations[0]
	for item: Array in [[171, "171 звезда"], [173, "173 звезды"], [175, "175 звёзд"], [112, "112 звёзд"], [100, "100 звёзд"]]:
		c.stars = item[0]
		assert_string_ends_with(screen.describe(c.id), item[1])


func test_backdrop_under_map() -> void:
	var screen := open()
	assert_not_null(screen.backdrop, "фон-спираль на экране")
	assert_eq(screen.backdrop.get_parent(), screen.view.get_parent(), "фон и карта на одном холсте")
	assert_lt(screen.backdrop.get_index(), screen.view.get_index(), "фон рисуется раньше линий и точек")
	assert_eq(screen.backdrop.mouse_filter, Control.MOUSE_FILTER_IGNORE, "фон не перехватывает щелчки по карте")


func test_backdrop_bound_to_map_rect() -> void:
	var screen := open()
	var rect := screen.backdrop.get_rect()
	var map := screen.galaxy.map_size
	assert_almost_eq(rect.get_center(), map / 2.0, Vector2.ONE * 0.01, "спираль по центру овала созвездий")
	var oval := Rect2(Vector2.ONE * Galaxy.MARGIN, map - Vector2.ONE * Galaxy.MARGIN * 2.0)
	assert_true(rect.encloses(oval), "спираль накрывает весь овал созвездий")
	for c: Galaxy.Constellation in screen.galaxy.constellations:
		assert_true(rect.has_point(c.pos), "созвездие %d над фоном" % c.id)


func test_backdrop_depends_on_seed() -> void:
	var make := func(seed: int) -> GalaxyBackdrop:
		var galaxy := Galaxy.new()
		galaxy.seed = seed
		galaxy.map_size = Vector2(3000.0, 1800.0)
		return GalaxyBackdrop.new(galaxy)
	var first: GalaxyBackdrop = autofree(make.call(31))
	var again: GalaxyBackdrop = autofree(make.call(31))
	var other: GalaxyBackdrop = autofree(make.call(32))
	assert_eq([again.spin, again.twist, again.offset], [first.spin, first.twist, first.offset], "одно зерно — один рисунок")
	assert_ne(other.spin, first.spin, "другое зерно — другой поворот")
	assert_ne(other.twist, first.twist, "другое зерно — другая закрутка")
	var shader_material := first.material as ShaderMaterial
	assert_eq(shader_material.get_shader_parameter("spin"), first.spin, "параметры уходят в шейдер")
	assert_eq(shader_material.get_shader_parameter("twist"), first.twist)


## Экран в окне view с партией на count участников.
func open_sized(view: Vector2i, count: int, teams: PackedInt32Array) -> GalaxyScreen:
	ConquestService.new_galaxy(31, count, teams, PlayerState.Difficulty.NORMAL, MapGen.Specials.NONE,
			Visibility.Mode.OFF)
	var viewport := SubViewport.new()
	viewport.size = view
	add_child_autofree(viewport)
	var screen: GalaxyScreen = (load(SCENE) as PackedScene).instantiate()
	viewport.add_child(screen)
	return screen


## «Команда 1 · ваша» — подзаголовок строкой, участник — числом id.
func table_order(screen: GalaxyScreen) -> Array:
	return screen.table.rows().map(func(row: Dictionary) -> Variant: return row.get("caption", row.get("id")))


func member_row(screen: GalaxyScreen, id: int) -> Dictionary:
	return screen.table.rows().filter(func(row: Dictionary) -> bool: return row.get("id") == id)[0]


func test_table_team_blocks_own_first() -> void:
	var screen := open_sized(Vector2i(1280, 720), 4, PackedInt32Array([2, 1, 2, 1]))
	assert_eq(table_order(screen), ["Команда 2 · ваша", 1, 3, "Команда 1 · враги", 2, 4])
	assert_eq(member_row(screen, 1)["name"], "Вы")
	assert_eq(member_row(screen, 3)["name"], "ИИ 3")
	assert_eq([member_row(screen, 1)["shape"], member_row(screen, 3)["shape"], member_row(screen, 2)["shape"]],
			[GalaxyView.Shape.CIRCLE, GalaxyView.Shape.DIAMOND, GalaxyView.Shape.SQUARE], "формы как на карте")


func test_table_without_teams_one_list() -> void:
	var screen := open()
	assert_eq(table_order(screen), [1, "Враги", 2, 3])


func test_table_numbers_title_and_neutral() -> void:
	var galaxy := ConquestService.galaxy
	galaxy.constellations[galaxy.targets(1)[0] - 1].owner = 1
	galaxy.members[1].attacks = 5
	galaxy.members[1].wins = 3
	galaxy.members[1].losses = 2
	var screen := open()
	for member: Galaxy.Member in galaxy.members:
		assert_eq(member_row(screen, member.id)["held"], galaxy.owned_by(member.id).size())
	var second := member_row(screen, 2)
	assert_eq([second["attacks"], second["wins"], second["losses"]], [5, 3, 2])
	assert_eq(screen.table.title, "Раунд 1 · Ход: Вы")
	assert_eq(screen.table.neutral, galaxy.owned_by(0).size())


func test_table_marks_turn_and_eliminated() -> void:
	var galaxy := ConquestService.galaxy
	galaxy.turn = 2
	galaxy.constellations[galaxy.owned_by(3)[0] - 1].owner = 0
	var screen := open()
	assert_eq(screen.table.title, "Раунд 1 · Ход: ИИ 2")
	assert_eq([member_row(screen, 1)["turn"], member_row(screen, 2)["turn"], member_row(screen, 3)["turn"]],
			[false, true, false])
	assert_eq([member_row(screen, 2)["out"], member_row(screen, 3)["out"]], [false, true], "без созвездий — серым")


## Самый тесный случай: 6 участников двумя командами в окне 1280×720.
func test_table_six_members_fit_1280x720() -> void:
	var screen := open_sized(Vector2i(1280, 720), 6, PackedInt32Array([1, 1, 1, 2, 2, 2]))
	await wait_seconds(0.5)  # панели въезжают с краёв
	var board := screen.table.get_global_rect()
	assert_true(Rect2(0, 0, 1280, 720).encloses(board), "таблица целиком на экране: %s" % board)
	assert_gt(board.position.x, 640.0, "справа")
	assert_lt(board.position.y, 40.0, "сверху")
	assert_lt(board.size.x, 400.0, "не полоса на всю ширину")
	assert_lt(board.end.y, screen.bottom_bar.get_global_rect().position.y, "не налезает на нижнюю панель")
	assert_true(Rect2(0, 0, 1280, 720).encloses(screen.bottom_bar.get_global_rect()),
			"нижняя панель после въезда целиком на экране: %s" % screen.bottom_bar.get_global_rect())
	assert_almost_eq(screen.table.modulate.a, 1.0, 0.01, "проявилась")
	assert_eq(screen.table.mouse_filter, Control.MOUSE_FILTER_IGNORE, "щелчки проходят к карте")


## Ни вписанная галактика, ни вид своих владений не уходят под таблицу.
func test_map_stays_clear_of_table() -> void:
	for view: Vector2i in [Vector2i(1280, 720), Vector2i(1600, 900)]:
		var screen := open_sized(view, 6, PackedInt32Array())
		await wait_seconds(0.5)
		screen.view._stop_flight()
		screen.camera.fit()
		var board := screen.table.get_global_rect()
		var covered := 0
		for c: Galaxy.Constellation in screen.galaxy.constellations:
			if board.has_point(screen.camera.world_to_screen(c.pos)):
				covered += 1
		assert_eq(covered, 0, "%s: созвездий под таблицей" % view)
		# самые широкие владения: ряд в ширину всей досягаемости скопления
		var middle := screen.galaxy.map_size / 2.0
		var reach := Galaxy.SPACING * GalaxyView.AREA_REACH
		for i: int in 3:
			screen.view.positions[i] = middle + Vector2((i - 1) * reach, 0.0)
		screen.view.fly_to_area(PackedInt32Array([2, 1, 3]), 2.0)
		await wait_seconds(GalaxyView.FLY_TIME * 1.5 + 0.5)
		var right := screen.camera.world_to_screen(screen.view.positions[2])
		assert_lt(right.x, board.position.x, "%s: крайнее своё созвездие левее таблицы" % view)
