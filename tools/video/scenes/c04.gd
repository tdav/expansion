extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c04"
	heading = "Вейпоинты"


func play() -> void:
	open_level("waypoint")
	await at(0, 0.45)
	show_key("Правая кнопка: протянуть", 3.0)
	await drag(0, 3, MOUSE_BUTTON_RIGHT, 1.4)
	await at(1)
	mark(0, 5.0, "гарнизон остаётся, новые корабли летят")
	await move(Vector2(700, 180), 0.5)
	game.sim.game_speed = 1.5  # ускорение ролика, а не выбор игрока
	await at(2)
	await drag(1, 3, MOUSE_BUTTON_RIGHT, 1.2)
	caption("Тыл снабжает передовую", 3.5)
	mark(3, 3.5, "фронт")
	await at(2, 0.45)
	star(5).ships = 50.0
	await drag(5, 1, MOUSE_BUTTON_RIGHT, 1.0)
	mark(5, 4.0, "полная звезда не пересылает")
	await at(3)
	show_key("Правый щелчок по источнику — снять", 3.5)
	await click(0, MOUSE_BUTTON_RIGHT)
	mark(0, 3.0, "снабжение снято")
