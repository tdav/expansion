extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c05"
	heading = "Апгрейды"


func play() -> void:
	open_level("upgrade")
	await at(0, 0.2)
	await double_click(0)
	mark(game.upgrade_menu.buttons[0], 3.0)
	mark(game.upgrade_menu.buttons[1], 3.0)
	await at(0, 0.65)
	show_key("Q — щит, E — производство", 3.5)
	await at(1)
	await move(game.upgrade_menu.buttons[1], 0.5)
	ripples.append({"pos": cursor, "at": now()})
	game.upgrade_menu.buttons[1].pressed.emit()
	caption("Уровень 1 — 20 кораблей", 2.0)
	await move(0, 0.5)
	await at(1, 0.45)
	key(&"upgrade_prod", "E — уровень 2, цена 40", 1.6)
	await at(1, 0.75)
	key(&"upgrade_prod", "E — уровень 3, цена 60", 1.8)
	await at(2)
	caption("Производство: ×1,5 → ×2 → ×2,5", 6.0)
	mark(0, 6.0, "5 кораблей в секунду вместо 2")
	await at(3)
	star(2).ships = 160.0
	await move(2, 0.5)
	caption("Щит: ×1,5 → ×2 → ×2,5 в обороне", 6.0)
	for i: int in 3:
		key(&"upgrade_shield", "Q — щит, уровень %d" % (i + 1), 1.0)
		await wait(0.7)
	# отправка за 6 с до слов про девяносто атакующих: столько летит флот
	await at(3, 0.28)
	star(2).ships = 40.0
	star(3).ships = 90.0
	enemy_send(3, 2)
	await move(Vector2(1000, 650), 0.5)
	mark(2, 7.0, "40 × 2,5 = сила 100")
	await at(4)
	await move(2, 0.5)
	caption("Только один вид апгрейда на звезде", 3.0)
	await at(4, 0.45)
	key(&"upgrade_prod", "E — перевод: щит → производство", 2.2)
	caption("Бесплатно, уровень становится 1", 4.0)
	await at(4, 0.7)
	await double_click(2)
	mark(game.upgrade_menu.buttons[0], 2.0, "перезарядка 5 с")
	await at(4, 0.97)
	await move(2, 0.3)
	key(&"upgrade_shield", "Q — обратно в щит", 1.6)
	await at(5)
	star(1).ships = 5.0
	star(1).upgrade = StarState.Upgrade.PROD
	star(1).upgrade_level = 2
	star(4).ships = 80.0
	mark(1, 5.0, "захват уничтожит апгрейд")
	enemy_send(4, 1)
