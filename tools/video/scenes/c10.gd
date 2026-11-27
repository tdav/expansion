extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c10"
	heading = "Команды"


func play() -> void:
	open_screen("res://scenes/menus/RandomBattle.tscn")
	(screen.get("seed_box") as SpinBox).value = 11
	var players_box: SpinBox = screen.get("players_box")
	var team_option: OptionButton = screen.get("team_option")
	await at(0, 0.2)
	mark(players_box, 2.0, "до 6 игроков")
	await move(players_box, 0.6)
	players_box.value = Balance.MAX_PLAYERS
	await at(0, 0.45)
	mark(team_option, 2.0, "2 команды")
	await move(team_option, 0.6)
	team_option.select(1)
	screen.call("generate")
	mark(screen.get("team_grid") as Control, 4.0, "кто в какой команде")

	await at(1)
	open_level("teams")
	await at(1, 0.15)
	for star_id: int in [0, 1, 3]:
		mark(star_id, 2.5, "команда 1")
	await at(1, 0.55)
	for star_id: int in [2, 4, 5]:
		mark(star_id, 2.5, "команда 2")

	await at(2)
	mark(1, 3.5, "союзник")
	await click(0)
	await move(2, 0.8)
	caption("Путь идёт через союзную звезду", 3.5)
	await at(2, 0.4)
	await click(2)

	await at(3)
	star(0).ships = 80.0
	key(&"pct_2", "Клавиша 2 — половина", 1.6)
	await click(0)
	await click(3)
	caption("Подкрепление союзнику", 3.5)
	mark(3, 3.5)

	await at(4, 0.35)
	mark(game.hud.forces, 5.0, "силы по командам")
	await move(Vector2(800.0, 130.0), 0.8)
