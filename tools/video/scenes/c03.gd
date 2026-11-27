extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c03"
	heading = "Маршруты и бой"


func play() -> void:
	open_level("routes")
	await at(0, 0.2)
	mark(Rect2(150, 450, 1320, 100), 2.5, "маршруты")
	await at(0, 0.4)
	await click(0)
	await move(2, 0.9)
	caption("Путь идёт через вашу звезду", 3.5)
	mark(1, 3.0, "транзит")
	await at(0, 0.82)
	key(&"pct_1", "Клавиша 1 — 25%", 1.0)
	await click(2)
	await at(1)
	await click(0)
	await move(3, 0.7)
	await at(1, 0.4)
	await click(3)
	caption("Промежуточная звезда не ваша — отказ", 3.5)
	mark(2, 3.0, "сначала захватите")
	await at(2)
	star(1).ships = 70.0
	star(2).ships = 25.0
	await click(Vector2(800, 150))
	key(&"pct_4", "Клавиша 4 — 100%", 1.0)
	await click(1)
	await click(2)
	caption("Размен 1:1 — атакующих больше, звезда ваша", 6.0)
	await at(2, 0.55)
	# соседняя звезда: флот долетает ещё в этом абзаце и явно слабее гарнизона цели
	star(2).ships = 15.0
	await click(2)
	await click(3)
	caption("Атакующих меньше — звезда держится", 5.0)
	await at(2, 0.82)
	mark(2, 2.5, "при захвате апгрейд и снабжение теряются")
	await at(3)
	open_level("clash")
	cursor_visible = false
	await at(3, 0.08)
	game.issue({"t": "send", "p": 1, "src": [0], "dst": 1, "pct": 1.0})
	enemy_send(1, 0)
	caption("Встречный бой прямо на маршруте", 8.0)
	await at(4)
	caption("Щит звезды в пути не помогает", 7.0)
	star(0).ships = 60.0
	star(0).upgrade = StarState.Upgrade.SHIELD
	star(0).upgrade_level = 2
	star(1).ships = 60.0
	mark(0, 4.0, "щит действует только здесь")
	enemy_send(1, 0)
	await at(4, 0.15)
	game.issue({"t": "send", "p": 1, "src": [0], "dst": 1, "pct": 0.5})
