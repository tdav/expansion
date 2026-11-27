extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c11"
	heading = "Стратегия"


func play() -> void:
	open_level("strategy")
	await at(0, 0.35)
	mark(Rect2(700, 340, 120, 140), 6.0, "ФРОНТ")
	await at(0, 0.62)
	mark(Rect2(100, 160, 420, 560), 3.5, "ТЫЛ")
	await at(1)
	caption("Производство — в тылу", 4.0)
	await move(0, 0.5)
	key(&"upgrade_prod", "E — производство", 1.2)
	await wait(1.0)
	await move(1, 0.5)
	key(&"upgrade_prod", "E — производство", 1.2)
	await at(2)
	star(3).ships = 100.0
	caption("Щит — на узком месте", 6.0)
	await move(3, 0.6)
	mark(Rect2(480, 370, 240, 80), 4.0, "единственный маршрут в тыл")
	for i: int in 2:
		await wait(0.8)
		key(&"upgrade_shield", "Q — щит", 1.0)
	await at(3)
	caption("Вейпоинты: тыл → фронт", 4.5)
	await drag(0, 3, MOUSE_BUTTON_RIGHT, 0.7)
	await drag(1, 3, MOUSE_BUTTON_RIGHT, 0.7)
	await at(4)
	caption("Экономика: ранняя нейтральная звезда окупается", 5.0)
	key(&"pct_1", "Клавиша 1 — 25%", 1.2)
	await click(1)
	await click(4)
	await at(4, 0.4)
	caption("Не тратьте на апгрейды весь гарнизон", 4.0)
	mark(3, 3.5)
	await at(4, 0.68)
	caption("Враг отправил флот — его звезда ослабла", 5.0)
	enemy_send(5, 7)
	star(5).ships = 12.0
	mark(5, 4.0, "ослаблена — бейте")
	await at(5)
	star(2).ships = 80.0
	star(3).ships = 120.0
	await click(Vector2(900, 150))
	caption("Удар с нескольких звёзд одним приказом", 5.0)
	await click(2)
	await click(3, MOUSE_BUTTON_LEFT, true)
	key(&"pct_2", "Клавиша 2 — половина остаётся в обороне", 2.5)
	await wait(0.8)
	await click(5)
	await at(6)
	open_level("sp_hover")
	for id_own: int in [1, 2, 3, 4, 5]:
		star(id_own).owner = 1
	# блокиратор должен закрыться за секунду до слов о передышке
	var close_at := lerpf(paragraphs[6].x, paragraphs[6].y, 0.68) - 1.0
	star(5).phase = fposmod(Balance.BLOCKER_OPEN - (close_at - now()) - game.sim.elapsed,
			Balance.BLOCKER_OPEN + Balance.BLOCKER_CLOSED)
	caption("Особые звёзды — тоже оружие", 3.0)
	await at(6, 0.2)
	mark(3, 3.0, "переброска резерва")
	mark(4, 3.0)
	await click(3)
	await move(4, 0.8)
	await at(6, 0.48)
	mark(1, 2.4, "ловите врага под импульс")
	await move(1, 0.6)
	await at(6, 0.68)
	mark(5, 2.0, "закрыт — передышка")
	await move(5, 0.6)
	await at(6, 0.84)
	mark(2, 2.5, "время для подкрепления")
	await move(2, 0.6)
