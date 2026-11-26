extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c01"
	heading = "Цель игры и звёзды"


func play() -> void:
	open_level("goal")
	await at(0, 0.3)
	caption("Захватите все звёзды соперника", 5.0)
	mark(6, 4.0, "противник")
	await at(1)
	for id_own: int in [0, 1, 2, 3]:
		mark(id_own, 2.8)
	caption("Голубые — ваши звёзды", 2.8)
	await at(1, 0.3)
	mark(6, 1.6, "враг")
	await at(1, 0.45)
	mark(4, 2.0, "нейтральная")
	mark(5, 2.0)
	await at(1, 0.65)
	await move(2, 0.8)
	mark(2, 3.0, "число — гарнизон")
	await at(2)
	await move(Vector2(1000, 450), 0.5)
	caption("Размер: производство и вместимость", 17.0)
	var notes: Array[String] = ["S: 0,5 корабля/с, до 50", "M: 1 корабль/с, до 100", "L: 1,5 корабля/с, до 150",
			"XL: 2 корабля/с, до 200"]
	var moments: Array[float] = [0.34, 0.54, 0.69, 0.84]
	for i: int in 4:
		await at(2, moments[i])
		mark(i, 2.6, notes[i])
	await at(3)
	star(0).ships = 47.0
	await move(0, 0.6)
	mark(0, 4.5, "заполнена — производство стоит")
	await at(4)
	mark(4, 3.5, "не строит корабли")
	await at(4, 0.35)
	await click(2)
	await click(4)
	caption("Лишние корабли остаются на захваченной звезде", 5.0)
	await wait(2.5)
	mark(4, 4.0, "теперь ваша")
