extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c02"
	heading = "Управление"


func play() -> void:
	open_level("controls")
	await at(0, 0.15)
	await click(0)
	await at(0, 0.5)
	await move(3, 1.0)
	caption("Подсвечен путь к цели", 2.5)
	await at(0, 0.8)
	await click(3)
	await at(1, 0.1)
	await click(Vector2(780, 150))
	await drag(1, 0, MOUSE_BUTTON_LEFT, 1.4)
	caption("Подкрепление своей звезде", 2.5)
	await at(2)
	await drag(Vector2(80, 100), Vector2(640, 700), MOUSE_BUTTON_LEFT, 1.3)
	await at(2, 0.5)
	show_key("Shift + щелчок", 2.0)
	await click(2, MOUSE_BUTTON_LEFT, true)
	await at(2, 0.75)
	await move(Vector2(700, 150), 0.4)
	key(&"select_all", "Ctrl + A — все ваши звёзды", 2.2)
	await at(3)
	for i: int in 4:
		await at(3, 0.18 + 0.13 * i)
		key(InputController.PCT_ACTIONS[i], "Клавиша %d — %d%%" % [i + 1, (i + 1) * 25], 1.2)
		mark(game.hud.pct_buttons[i], 1.0)
	await at(3, 0.7)
	await move(game.hud.pct_buttons[1], 0.5)
	ripples.append({"pos": cursor, "at": now()})
	game.hud.pct_buttons[1].pressed.emit()
	mark(game.hud.pct_buttons[1], 1.2, "кнопки внизу экрана")
	await at(3, 0.86)
	await move(Vector2(800, 300), 0.4)
	wheel(true, true)
	await at(4)
	await move(3, 0.5)
	for i: int in 4:
		wheel(true)
		await wait(0.3)
	await at(4, 0.4)
	show_key("W A S D — камера", 2.0)
	for direction: Vector2 in [Vector2.RIGHT, Vector2.DOWN, Vector2.LEFT]:
		for i: int in 8:
			game.camera.pan(direction * 24.0)
			game.camera.settle()
			await get_tree().process_frame
	await at(4, 0.64)
	show_key("Средняя кнопка — перетаскивание карты", 2.0)
	press(MOUSE_BUTTON_MIDDLE)
	await move(cursor + Vector2(220, 90), 0.6)
	await move(cursor - Vector2(300, 60), 0.6)
	release(MOUSE_BUTTON_MIDDLE)
	mouse_tag = ""
	await at(4, 0.87)
	key(&"camera_home", "Home — общий вид")
	await at(5)
	mark(game.hud.speed_label, 5.5)
	for i: int in 6:
		key(&"speed_up", "Клавиша «+» — быстрее", 1.0)
		await wait(0.3)
	await at(5, 0.5)
	for i: int in 8:
		key(&"speed_down", "Клавиша «−» — медленнее", 1.0)
		await wait(0.15)
	await at(5, 0.82)
	key(&"speed_reset", "Клавиша F — обычная скорость")
	await at(6)
	key(&"pause", "Пробел — тактическая пауза", 2.2)
	await at(6, 0.45)
	key(&"pause", "Пробел — продолжить", 1.0)
	await at(6, 0.65)
	key(&"pause_menu", "Esc — меню паузы", 3.0)
