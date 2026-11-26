extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c06"
	heading = "Особые звёзды"


## Таймеры пульсара и блокиратора подгоняются под речь сдвигом фазы звезды.
func pulse_in(star_id: int, seconds: float) -> void:
	star(star_id).phase = fposmod(Balance.PULSAR_PERIOD - seconds - game.sim.elapsed, Balance.PULSAR_PERIOD)


func close_in(star_id: int, seconds: float) -> void:
	star(star_id).phase = fposmod(Balance.BLOCKER_OPEN - seconds - game.sim.elapsed,
			Balance.BLOCKER_OPEN + Balance.BLOCKER_CLOSED)


## Перетаскиванием: щелчок по своей звезде только выделил бы её.
func send(src: int, dst: int) -> void:
	await drag(src, dst, MOUSE_BUTTON_LEFT, 0.6)


func play() -> void:
	open_level("sp_hover")
	var names: Dictionary = {1: "пульсар", 2: "ловушка", 3: "телепорт", 4: "телепорт", 5: "блокиратор"}
	await at(0, 0.15)
	for id_special: int in names:
		mark(id_special, 5.0, names[id_special])
	await at(0, 0.55)
	for id_special: int in [1, 2, 3, 5]:
		await move(id_special, 0.4)
		await wait(0.6)

	await at(1)
	open_level("sp_pulsar")
	game.send_pct = 0.5
	var pulse_at := paragraphs[1].x + 7.5
	pulse_in(1, pulse_at - now())
	caption("Пульсар: −30% каждые 20 секунд", 8.0)
	await move(1, 0.6)
	# к импульсу флот должен войти в радиус пульсара
	await wait_until(pulse_at - 5.0)
	await send(0, 1)
	await wait_until(pulse_at - 0.3)
	mark(1, 3.0, "−30% и гарнизону, и флоту рядом")

	await at(2)
	pulse_in(1, 5.0)
	star(1).ships = 70.0
	caption("Уводите корабли до импульса", 4.0)
	await wait(0.5)
	key(&"pct_4", "Клавиша 4 — 100%", 1.0)
	await send(1, 2)
	await at(2, 0.7)
	caption("Крупную атаку — сразу после вспышки", 3.0)
	await send(0, 3)

	await at(3)
	open_level("sp_teleport")
	caption("Телепорты работают парой", 3.0)
	mark(1, 3.0, "ваш")
	mark(2, 3.0, "пока нейтральный")
	await at(3, 0.15)
	await send(5, 2)
	# захват пары: 250 px пути при 90 px/с
	await wait(3.0)
	caption("Обе ваши — проход мгновенный", 4.0)
	star(1).ships = 70.0
	await send(1, 3)

	await at(4)
	open_level("sp_trap")
	caption("Одинаковые маршруты: обычный и к ловушке", 7.0)
	mark(3, 7.0, "ловушка: скорость ×0,5")
	await move(Vector2(700, 410), 0.5)
	await at(4, 0.15)
	game.issue({"t": "send", "p": 1, "src": [0], "dst": 2, "pct": 1.0})
	game.issue({"t": "send", "p": 1, "src": [1], "dst": 3, "pct": 1.0})

	await at(5)
	open_level("sp_blocker")
	game.send_pct = 0.5
	var close_at := paragraphs[5].x + 5.5
	close_in(2, close_at - now())
	caption("Блокиратор: 15 с открыт, 8 с закрыт", 4.5)
	await move(2, 0.5)
	mark(2, 3.0, "следите за таймером")
	await at(5, 0.15)
	await send(0, 3)
	await wait_until(close_at + 0.3)
	caption("Закрыт: отправить нельзя", 3.5)
	await send(1, 3)
	# транзит доходит до звезды 1 уже после закрытия и вливается в гарнизон
	await wait_until(close_at + 3.5)
	mark(1, 4.5, "транзитный флот остался здесь")
