extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c07"
	heading = "Аномалии"


func play() -> void:
	open_level("anomaly")
	game.send_pct = 0.25
	await at(0, 0.15)
	mark(Rect2(680, 300, 80, 80), 3.0, "аномалия")
	await at(0, 0.35)
	await click(0)
	await click(1)
	caption("Первый пролетевший флот получает корабли", 5.0)
	await at(1)
	mark(Rect2(680, 460, 80, 80), 4.0, "ещё одна — успейте первым")
	await at(1, 0.3)
	await click(0)
	await click(2)
	duration = maxf(duration, paragraphs[1].y + 3.0)
