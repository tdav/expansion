extends GutTest
## Единая боевая панель (W30): состав групп, цели, «Отправка», «Меню», туман, место на экране при
## крайних масштабах и мышь — щелчки по панели до карты не доходят, остальной экран — карта.

const GAME := preload("res://scenes/game/Game.tscn")
const TUTORIAL := preload("res://scenes/tutorial/Tutorial.tscn")
## Логические экраны: окно растягивается от 1600×900 и делится на масштаб интерфейса. 1280×720 и 1600×900
## при 100 % — это 1600×900, при 125 % — 1280×720, при 150 % — 1067×600; 2000×730 — 2466×900 и 1644×600.
const VIEWS: Array[Vector2i] = [Vector2i(1600, 900), Vector2i(1455, 818), Vector2i(1280, 720),
		Vector2i(1067, 600), Vector2i(2466, 900), Vector2i(1644, 600)]
const SMALL := Vector2i(1067, 600)


## Звезда i — игрока i + 1, все на одной линии по центру карты.
func _level(count: int, teams: Array = [], challenges: Dictionary = {}, title: String = "Тыловая нить") -> LevelData:
	var players: Array = []
	var stars: Array = []
	var lanes: Array = []
	for i: int in count:
		players.append({"id": i + 1, "team": teams[i] if not teams.is_empty() else 0})
		stars.append({"id": i, "pos": [200 + i * 300, 500], "size": "M", "ships": 10 * (i + 1), "owner": i + 1})
		if i > 0:
			lanes.append([i - 1, i])
	return LevelIO.parse(JSON.stringify({"name": title, "size": [1920, 1000], "players": players, "stars": stars,
			"lanes": lanes, "challenges": challenges}))["level"]


func _view(view: Vector2i) -> SubViewport:
	var viewport := SubViewport.new()
	viewport.size = view
	add_child_autofree(viewport)
	# без этого вьюпорт отдаёт движение мыши мимо интерфейса сразу карте — не как настоящее окно
	viewport.notification(Node.NOTIFICATION_VP_MOUSE_ENTER)
	return viewport


func _battle(level: LevelData, options: Dictionary = {}, view: Vector2i = Vector2i(1600, 900),
		mode: SceneRouter.Mode = SceneRouter.Mode.RANDOM) -> Game:
	var game: Game = GAME.instantiate()
	_view(view).add_child(game)
	game.setup(level, mode, options.merged({"local_player_id": 1, "fog": Visibility.Mode.OFF}))
	game.set_process(false)
	game.refresh_views()
	await wait_process_frames(3)
	return game


func _teams(count: int) -> Array:
	return range(count).map(func(i: int) -> int: return 1 if i < count / 2 else 2)


## Видимые узлы HUD с содержимым: подписи, кнопки, таблица и полоса.
func _items(game: Game) -> Array[Control]:
	var items: Array[Control] = []
	for node: Node in game.hud.root.find_children("*", "Control", true, false):
		var item := node as Control
		if item.is_visible_in_tree() and not item is Container:
			items.append(item)
	return items


func _texts(game: Game) -> Array:
	return _items(game).filter(func(c: Control) -> bool: return c is Label and not (c as Label).text.is_empty()) \
			.map(func(c: Control) -> String: return (c as Label).text)


func _key(game: Game, key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = true
	game.input_controller.handle(event)


## Настоящие события мыши через вьюпорт: сначала интерфейс, потом _unhandled_input карты.
func _move(game: Game, pos: Vector2, mask: int = 0) -> void:
	var event := InputEventMouseMotion.new()
	event.position = pos
	event.global_position = pos
	event.button_mask = mask as MouseButtonMask
	game.get_viewport().push_input(event, true)


func _press(game: Game, pos: Vector2, pressed: bool, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = pos
	event.global_position = pos
	event.pressed = pressed
	game.get_viewport().push_input(event, true)


func _click(game: Game, pos: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	_move(game, pos)
	_press(game, pos, true, button)
	_press(game, pos, false, button)


func _screen(game: Game, star_id: int) -> Vector2:
	return game.camera.world_to_screen(game.sim.star_by_id(star_id).pos)


# --- состав ---

func test_everything_is_inside_the_panel() -> void:
	for mode: SceneRouter.Mode in [SceneRouter.Mode.CAMPAIGN, SceneRouter.Mode.RANDOM, SceneRouter.Mode.NETWORK,
			SceneRouter.Mode.CONQUEST, SceneRouter.Mode.TUTORIAL]:
		var game := await _battle(_level(2, [], {"time_s": 120, "max_moves": 109}), {}, Vector2i(1600, 900), mode)
		var panel := game.hud.panel.get_global_rect()
		assert_gt(panel.position.x, 800.0, "справа")
		assert_lt(panel.position.y, 40.0, "наверху")
		for item: Control in _items(game):
			assert_true(panel.grow(0.5).encloses(item.get_global_rect()), "%s вне панели: %s" % [item, item.get_global_rect()])
		var buttons := game.hud.root.find_children("*", "Button", true, false)
		assert_eq(buttons, [game.hud.menu_button, game.hud.send_button] as Array[Node], "ни «II», ни кнопок процентов")


func test_groups_and_rows() -> void:
	var game := await _battle(_level(2, [], {"time_s": 120, "max_moves": 109}), {"speed": 0.5})
	game.sim.elapsed = 17.0
	game.hud.refresh()
	assert_eq(_texts(game), ["Тыловая нить", "Партия", "Время", "00:17", " / 02:00", "Ходы", "0", " / 109",
			"Скорость", "Нормальная", "Флот", "Отправка (1–4)", "Силы"])
	assert_eq(game.hud.menu_button.text, "Меню")
	assert_eq(game.hud.send_button.text, "100%")
	assert_eq(game.hud.scoreboard.rows().size(), 2)
	assert_eq(game.hud.time_goal_label.get_theme_color("font_color"), Scoreboard.DIM, "цель приглушена")


func test_goals_only_when_level_has_them() -> void:
	var none := await _battle(_level(2))
	assert_null(none.hud.time_goal_label)
	assert_null(none.hud.moves_goal_label)
	for text: String in _texts(none):
		assert_false(text.contains("/"), text)
	var moves := await _battle(_level(2, [], {"max_moves": 20}))
	assert_null(moves.hud.time_goal_label)
	assert_eq(moves.hud.moves_goal_label.text, " / 20")


func test_long_title_is_trimmed_and_full_in_tooltip() -> void:
	var title := "Очень длинное название уровня, которое не поместится"
	var game := await _battle(_level(2, [], {}, title))
	assert_almost_eq(game.hud.panel.size.x, Hud.WIDTH, 0.5, "панель не растянулась")
	assert_eq(game.hud.title_label.text_overrun_behavior, TextServer.OVERRUN_TRIM_ELLIPSIS)
	assert_lt(game.hud.title_label.get_global_rect().end.x, game.hud.menu_button.get_global_rect().position.x)
	assert_eq(game.hud.title_label.tooltip_text, title)
	assert_ne(game.hud.title_label.mouse_filter, Control.MOUSE_FILTER_IGNORE, "иначе подсказки не будет")


# --- управление ---

func test_send_button_cycles_and_keys_set_share() -> void:
	var game := await _battle(_level(2))
	var button := game.hud.send_button
	for expected: float in [0.25, 0.5, 0.75, 1.0, 0.25]:
		_click(game, button.get_global_rect().get_center())
		assert_eq(game.send_pct, expected)
		game.hud.refresh()
		assert_eq(button.text, "%d%%" % roundi(expected * 100.0))
	for i: int in 4:
		_key(game, (KEY_1 + i) as Key)
		game.hud.refresh()
		assert_eq(button.text, "%d%%" % (25 * (i + 1)))
	assert_eq(button.focus_mode, Control.FOCUS_NONE)
	assert_eq(button.tooltip_text, "Доля кораблей при отправке: клавиши 1–4 или щелчок")


func test_shift_wheel_still_changes_share() -> void:
	var game := await _battle(_level(2))
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.shift_pressed = true
	game.input_controller.handle(wheel)
	game.hud.refresh()
	assert_eq(game.hud.send_button.text, "75%")


## Цвет кнопки — игрока, текст читается на любом из цветов.
func test_send_button_text_contrasts_with_player_color() -> void:
	for id: int in range(1, Balance.MAX_PLAYERS + 1):
		var game := await _battle(_level(Balance.MAX_PLAYERS), {"local_player_id": id})
		for state: String in ["normal", "hover", "pressed"]:
			var fill: Color = (game.hud.send_button.get_theme_stylebox(state) as StyleBoxFlat).bg_color
			var ink := game.hud.send_button.get_theme_color("font_color" if state == "normal" else "font_%s_color" % state)
			var lights: Array[float] = [fill.srgb_to_linear().get_luminance(), ink.srgb_to_linear().get_luminance()]
			lights.sort()
			assert_gt((lights[1] + 0.05) / (lights[0] + 0.05), 4.4, "игрок %d, %s" % [id, state])
		var own := game.palette.color_of(id)
		var shown: Color = (game.hud.send_button.get_theme_stylebox("hover") as StyleBoxFlat).bg_color
		assert_almost_eq(shown.h, own.h, 0.01, "цвет игрока %d" % id)


func test_menu_button_pauses_and_continue_resumes() -> void:
	var game := await _battle(_level(2))
	_click(game, game.hud.menu_button.get_global_rect().get_center())
	assert_eq(game.state, Game.State.PAUSED)
	assert_true(game.pause_menu.visible)
	game.hud.refresh()
	assert_false(game.hud.paused_label.visible, "под меню надписи нет")
	for node: Node in game.pause_menu.find_children("*", "Button", true, false):
		if (node as Button).text == "Продолжить":
			(node as Button).pressed.emit()
	assert_eq(game.state, Game.State.PLAYING)
	_key(game, KEY_SPACE)
	game.hud.refresh()
	assert_true(game.hud.paused_label.visible, "пробел — пауза без меню")
	assert_false(game.pause_menu.visible)
	_key(game, KEY_ESCAPE)
	assert_true(game.pause_menu.visible, "Esc — меню")


# --- туман ---

func test_fog_forces_text_does_not_tell_enemy_strength() -> void:
	var game := await _battle(_level(4), {"fog": Visibility.Mode.ON})
	assert_eq(game.hud.forces_text(), "ваши: 10 · остальные: ?")
	game.sim.stars[3].ships = 900.0
	game.hud.scoreboard.refresh()
	assert_eq(game.hud.forces_text(), "ваши: 10 · остальные: ?", "сила противника не влияет")
	var team := await _battle(_level(4, [1, 2, 1, 2]), {"fog": Visibility.Mode.ON})
	assert_eq(team.hud.forces_text(), "ваша команда: 40 · противники: ?")
	var open := await _battle(_level(4))
	assert_eq(open.hud.forces_text(), "", "без тумана — полоса")


func test_fog_text_fits_width() -> void:
	var game := await _battle(_level(4, [1, 2, 1, 2]), {"fog": Visibility.Mode.ON}, SMALL)
	var text := "ваша команда: 88888 · противники: ?"
	var width := game.hud.forces.size.x - 20.0
	var size := game.hud.fit_size(text, width)
	assert_gt(size, 11, "не мельче читаемого")
	assert_lte(game.palette.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x, width)


func test_forces_redraw_only_on_change() -> void:
	var game := await _battle(_level(2))
	watch_signals(game.hud.scoreboard)
	game.hud.scoreboard.refresh()
	game.hud.refresh()
	assert_signal_emit_count(game.hud.scoreboard, "changed", 0)
	game.sim.stars[0].ships = 55.0
	game.hud.scoreboard.refresh()
	assert_signal_emit_count(game.hud.scoreboard, "changed", 1)


# --- место на экране ---

func test_panel_fits_any_screen() -> void:
	for view: Vector2i in VIEWS:
		for count: int in [2, 4, 6]:
			for teams: Array in [[], _teams(count)]:
				var game := await _battle(_level(count, teams, {"time_s": 1200, "max_moves": 2335}), {"speed": 1.0}, view)
				var note := "%s, игроков %d, команды %s" % [view, count, not teams.is_empty()]
				var panel := game.hud.panel.get_global_rect()
				assert_true(Rect2(Vector2.ZERO, view).encloses(panel), "%s: %s" % [note, panel])
				assert_almost_eq(panel.size.x, Hud.WIDTH, 0.5, note)
				var end := 0.0
				for item: Control in _items(game):
					assert_true(panel.grow(0.5).encloses(item.get_global_rect()), "%s: %s" % [note, item])
					if item is Label and item != game.hud.title_label:
						assert_gte(item.size.x, item.get_minimum_size().x, "%s: обрезано «%s»" % [note, (item as Label).text])
					end = maxf(end, item.get_global_rect().end.y)
				assert_lte(end, game.hud.forces.get_global_rect().end.y + 0.5, "%s: «Силы» — последние" % note)
				assert_eq(game.hud.compact, view.y == 600 and count == 6 and not teams.is_empty(), "%s: компактность" % note)


## Мелкий экран: панель уступает место полями и таблицей, а увеличение окна возвращает её обратно.
func test_compact_panel_returns_to_normal() -> void:
	var game := await _battle(_level(6, _teams(6)), {}, SMALL)
	var small := game.hud.panel.size.y
	assert_true(game.hud.compact)
	(game.get_viewport() as SubViewport).size = Vector2i(1600, 900)
	await wait_process_frames(3)
	assert_false(game.hud.compact)
	assert_gt(game.hud.panel.size.y, small)
	assert_almost_eq(game.hud.panel.get_global_rect().end.x, 1600.0 - Hud.MARGIN, 0.5)


func test_neighbours_keep_clear_of_panel() -> void:
	for view: Vector2i in VIEWS:
		var game := await _battle(_level(6, _teams(6)), {}, view)
		var panel := game.hud.panel.get_global_rect()
		game.set_paused(true)
		game.hud.refresh()
		assert_false(game.hud.paused_label.get_global_rect().intersects(panel), "%s: «ПАУЗА»" % view)
		game.set_paused(false)
		# звезда вплотную к панели
		var star := game.sim.star_by_id(0)
		star.pos = game.camera.screen_to_world(Vector2(panel.position.x - 30.0, panel.get_center().y))
		game.input_controller.mouse_pos = game.camera.world_to_screen(star.pos)
		game.refresh_views()
		assert_true(game.hud.tooltip.visible)
		assert_false(Rect2(game.hud.tooltip.position, game.hud.tooltip.size).intersects(panel), "%s: тултип" % view)
		game.upgrade_menu.open(0)
		await wait_process_frames(2)
		game.upgrade_menu.refresh()
		for button: Button in game.upgrade_menu.buttons:
			assert_false(button.get_global_rect().intersects(panel), "%s: меню улучшений" % view)
			assert_false(button.get_global_rect().has_point(game.camera.world_to_screen(star.pos)), "звезда видна")
		# в «Записи» — самая широкая строка итога
		game.result_panel.log_label.text = "Запись: C:/Users/player/AppData/Roaming/Godot/match_logs/2026-11-30_random.json"
		game.result_panel.open(true, 0, 10.0, 5, 0.0, 1)
		game.result_panel.log_label.visible = true
		game.result_panel.visible = true
		await wait_process_frames(3)
		game.result_panel._place()
		await wait_process_frames(2)
		var result := game.result_panel.panel.get_global_rect()
		assert_false(result.intersects(panel), "%s: итог %s" % [view, result])
		assert_gte(result.position.x, 0.0)


func test_tutorial_keeps_clear_of_panel() -> void:
	for view: Vector2i in VIEWS:
		var tutorial: Node = TUTORIAL.instantiate()
		_view(view).add_child(tutorial)
		await wait_process_frames(3)
		var game: Game = tutorial.get("game")
		var controller: TutorialController = tutorial.get("controller")
		controller.set_process(false)
		for i: int in TutorialController.STEPS.size() + 1:
			controller.step = i
			controller._show_step()
			await wait_process_frames(2)
			var lesson := controller.panel.get_global_rect()
			assert_false(lesson.intersects(game.hud.panel.get_global_rect()), "%s, шаг %d: %s" % [view, i, lesson])
			assert_true(Rect2(Vector2.ZERO, view).encloses(lesson), "%s, шаг %d на экране: %s" % [view, i, lesson])


# --- мышь ---

func test_click_on_panel_does_not_reach_map() -> void:
	var game := await _battle(_level(2))
	game.input_controller.select([0])
	var panel := game.hud.panel.get_global_rect()
	for item: Control in _items(game):
		if not item is Button:
			_click(game, item.get_global_rect().get_center())
	_click(game, panel.position + Vector2(2.0, panel.size.y / 2.0))
	assert_eq(game.input_controller.selection, [0] as Array[int], "щелчок по пустому месту карты снял бы выделение")
	# звезда под панелью: ни выбора, ни отправки, ни вейпоинта
	game.sim.stars[1].pos = game.camera.screen_to_world(game.hud.timer_label.get_global_rect().get_center())
	watch_signals(game)
	var spot := _screen(game, 1)
	_click(game, spot)
	_click(game, spot, MOUSE_BUTTON_RIGHT)
	assert_signal_not_emitted(game, "command_issued")
	assert_eq(game.input_controller.hovered, -1)
	# протянуть к ней от своей звезды тоже нельзя
	_move(game, _screen(game, 0))
	_press(game, _screen(game, 0), true)
	_move(game, spot, MOUSE_BUTTON_MASK_LEFT)
	_press(game, spot, false)
	assert_signal_not_emitted(game, "command_issued")


## Бывшая нижняя полоса и левый верх — карта: щелчок до самого края доходит.
func test_rest_of_screen_is_map() -> void:
	for view: Vector2i in [Vector2i(1600, 900), SMALL]:
		var game := await _battle(_level(2), {}, view)
		for spot: Vector2 in [Vector2(view.x / 2.0, view.y - 1.0), Vector2(1.0, view.y - 1.0), Vector2(view) - Vector2.ONE,
				Vector2(60.0, view.y - 60.0), Vector2(20.0, 20.0), Vector2(view.x / 2.0, 20.0)]:
			game.input_controller.select([0])
			_click(game, spot)
			assert_eq(game.input_controller.selection, [] as Array[int], "%s: щелчок в %s снимает выделение" % [view, spot])
		# звезда у нижнего края выбирается
		game.sim.stars[0].pos = game.camera.screen_to_world(Vector2(120.0, view.y - 3.0))
		_click(game, Vector2(120.0, view.y - 3.0))
		assert_eq(game.input_controller.selection, [0] as Array[int])
		var zoom := game.camera.target_zoom
		_press(game, Vector2(100.0, view.y - 5.0), true, MOUSE_BUTTON_WHEEL_UP)
		assert_gt(game.camera.target_zoom, zoom, "колесо внизу")


## Рамка, заехавшая на панель, не замирает: движение идёт дальше, и отпустить кнопку можно над панелью.
func test_box_select_continues_over_panel() -> void:
	var game := await _battle(_level(2))
	var end := game.hud.forces.get_global_rect().end - Vector2(2.0, 2.0)
	var start := Vector2(game.hud.panel.get_global_rect().position.x - 300.0, end.y - 100.0)
	game.sim.stars[0].pos = game.camera.screen_to_world(Vector2(start.x + 150.0, end.y - 40.0))
	_move(game, start)
	_press(game, start, true)
	_move(game, game.hud.panel.get_global_rect().position + Vector2(5.0, 5.0), MOUSE_BUTTON_MASK_LEFT)
	_move(game, end, MOUSE_BUTTON_MASK_LEFT)
	assert_almost_eq(game.input_controller.mouse_pos, end, Vector2.ONE, "рамка идёт за курсором")
	_press(game, end, false)
	assert_eq(game.input_controller.selection, [0] as Array[int])
