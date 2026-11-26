extends GutTest
## Скриптовый игрок проходит все 6 шагов обучения через события ввода и команды игры;
## плюс подключение AnomalyView и экран скинов.
## Звёзды: 0 — игрок, 1..3 — нейтралы, 4 — неприступный соперник.

const SCENE := preload("res://scenes/tutorial/Tutorial.tscn")
const SKINS := preload("res://scenes/menus/Skins.tscn")

var tutorial: Node
var game: Game
var controller: TutorialController
var commands: Array[Dictionary] = []


func before_each() -> void:
	commands.clear()
	tutorial = SCENE.instantiate()
	add_child_autofree(tutorial)
	game = tutorial.get("game")
	controller = tutorial.get("controller")
	game.command_issued.connect(func(cmd: Dictionary) -> void: commands.append(cmd))
	# партию двигают только сами тесты
	game.set_process(false)


func _screen(star_id: int) -> Vector2:
	return game.camera.world_to_screen(game.sim.star_by_id(star_id).pos)


func _button(button: MouseButton, pos: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = pos
	event.pressed = pressed
	game.input_controller.handle(event)


func _move(pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = pos
	game.input_controller.handle(event)


func _click(star_id: int) -> void:
	_button(MOUSE_BUTTON_LEFT, _screen(star_id), true)
	_button(MOUSE_BUTTON_LEFT, _screen(star_id), false)


func _key(key: Key) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.pressed = true
	game.input_controller.handle(event)


func _expect_step(step: int) -> void:
	await wait_process_frames(3)
	var current: TutorialController = tutorial.get("controller")  # на шестом шаге контроллер новый
	assert_eq(current.step, step)


## Проходит пять первых шагов обычными действиями.
func _pass_five_steps() -> void:
	assert_eq(game.mode, SceneRouter.Mode.TUTORIAL)
	await _expect_step(0)  # без действий шаг не меняется

	_click(0)
	await _expect_step(1)

	_click(4)  # соперник недостижим: отклонённая отправка не засчитывается
	await _expect_step(1)
	_click(1)
	await _expect_step(2)

	_button(MOUSE_BUTTON_RIGHT, _screen(0), true)
	_move(_screen(2))
	_button(MOUSE_BUTTON_RIGHT, _screen(2), false)
	await _expect_step(3)

	game.sim.star_by_id(0).ships = 30.0  # «подождал, пока накопятся корабли»
	_move(_screen(0))
	_key(KEY_Q)
	await _expect_step(4)

	_key(KEY_EQUAL)
	await _expect_step(4)
	_key(KEY_SPACE)
	await _expect_step(4)  # пауза ещё не снята
	_key(KEY_SPACE)
	await _expect_step(5)


func test_scripted_player_passes_first_five_steps() -> void:
	await _pass_five_steps()
	assert_eq(commands.map(func(c: Dictionary) -> String: return c["t"]), ["send", "send", "wp", "up"])


func test_tutorial_step6_requires_hover_all_kinds() -> void:
	await _pass_five_steps()
	game = tutorial.get("game")  # шестой шаг идёт на своём уровне
	controller = tutorial.get("controller")
	game.set_process(false)
	assert_eq(game.level.id, "tutorial_special")
	assert_eq(controller.step, 5)
	assert_true(controller.next_button.visible)

	var by_kind: Dictionary = {}
	for star: StarState in game.sim.stars:
		if star.kind != StarState.Kind.NORMAL:
			by_kind[star.kind] = star.id
	assert_eq(by_kind.size(), 4, "на уровне есть все типы особых звёзд")

	var texts: Dictionary = {}
	for kind: StarState.Kind in by_kind:
		assert_true(controller.next_button.disabled)
		controller.next_button.pressed.emit()  # рано: шаг не засчитан
		await _expect_step(5)
		var spot := _screen(by_kind[kind])
		assert_false(controller.panel.get_global_rect().has_point(spot), "панель не закрывает звезду")
		_move(spot)
		await wait_process_frames(3)
		texts[controller.hint.text] = true
	assert_eq(texts.size(), 4, "у каждого типа своя подсказка")
	assert_false(controller.next_button.disabled)
	await _expect_step(5)  # без «Дальше» шаг не засчитан

	controller.next_button.pressed.emit()
	await _expect_step(6)
	assert_false(controller.next_button.visible)
	assert_false(controller.hint.visible)
	assert_eq(controller.menu_button.theme_type_variation, &"PrimaryButton")


func test_tutorial_enemy_cannot_end_the_match() -> void:
	game.advance(0.5)
	assert_eq(game.state, Game.State.PLAYING)
	assert_eq(game.sim.winner(), -1)


func test_game_scene_has_anomaly_view() -> void:
	assert_eq(game.find_children("*", "AnomalyView", true, false).size(), 1)


func test_skins_screen_refuses_locked_skin() -> void:
	var path := SaveService.path
	var settings_path := SettingsService.path
	var levels := SaveService.levels
	var skin := SettingsService.skin
	SaveService.path = "user://test_skins_save.json"
	SettingsService.path = "user://test_skins_settings.cfg"
	SaveService.levels = {}
	SettingsService.skin = &"default"
	var screen: Node = SKINS.instantiate()
	add_child_autofree(screen)
	screen.call("choose", &"core")
	assert_eq(SettingsService.skin, &"default")
	for i: int in 4:
		SaveService.levels["l%d" % i] = {"stars": 3, "best_time": 1.0, "best_moves": 1}
	screen.call("choose", &"hex")  # 12 ★ из нужных 10
	assert_eq(SettingsService.skin, &"hex")
	DirAccess.remove_absolute(SettingsService.path)
	SaveService.path = path
	SaveService.levels = levels
	SettingsService.path = settings_path
	SettingsService.skin = skin
