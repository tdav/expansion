extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c08"
	heading = "Большие карты и кластеры"


## Плавный перелёт камеры к точке мира.
func fly(point: Vector2, zoom: float) -> void:
	game.camera.target_position = point
	game.camera.target_zoom = zoom
	game.camera.anchored = false
	game.camera.user_moved = true


func play() -> void:
	open_screen("res://scenes/menus/RandomBattle.tscn")
	var stars_box: SpinBox = screen.get("stars_box")
	(screen.get("players_box") as SpinBox).value = Balance.MAX_PLAYERS
	(screen.get("seed_box") as SpinBox).value = 3
	await at(0, 0.15)
	mark(stars_box, 3.0, "до 200 звёзд")
	await move(stars_box, 0.8)
	stars_box.value = Balance.MAX_STARS
	await at(0, 0.45)
	var size_option: OptionButton = screen.get("size_option")
	mark(size_option, 4.0, "размер «Огромная»")
	await move(size_option, 0.8)

	await at(1)
	var params := MapGen.Params.new()
	params.seed = 3
	params.star_count = Balance.MAX_STARS
	params.player_count = Balance.MAX_PLAYERS
	params.map_size = MapGen.SIZES[MapGen.size_for(Balance.MAX_STARS)]
	open_game(MapGen.generate(params), {"fog": Visibility.Mode.OFF})
	for node: Node in game.controllers.get_children():
		node.queue_free()  # ИИ не должен вмешиваться в показ
	game.camera.set_process(true)
	cursor_visible = false
	var cluster := game.sim.clusters[0]
	var middle := Vector2.ZERO
	for star_id: int in cluster.stars:
		middle += star(star_id).pos / cluster.stars.size()
	caption("Кластеры — на картах больше 100 звёзд", 5.0)
	await at(1, 0.5)
	fly(middle - Vector2(0.0, 70.0), 0.72)  # выше кластера — место под значок бонуса и подпись
	await at(1, 0.72)
	for entry: int in cluster.entry_stars():
		mark(entry, 3.5, "вход")

	# весь кластер, кроме одной внутренней звезды, — наш; последнюю берём настоящим приказом
	await at(2)
	var last := -1
	for star_id: int in cluster.stars:
		if not cluster.entry_stars().has(star_id):
			last = star_id
	var source := -1
	for next: int in game.sim.graph.neighbors(last):
		if cluster.stars.has(next):
			source = next
	for star_id: int in cluster.stars:
		star(star_id).owner = 1
		star(star_id).ships = 20.0
	star(source).ships = 90.0
	star(last).owner = 0
	star(last).ships = 5.0
	cursor_visible = true
	mark(last, 2.5, "осталась одна звезда")
	await click(source)
	await click(last)
	await at(2, 0.55)
	caption("Весь кластер ваш: +25 % производства", 5.0)
	await move(last, 0.5)
	await at(3)
	caption("Щит — на звёздах у входа", 4.0)
	for entry: int in cluster.entry_stars():
		star(entry).ships = 60.0
		mark(entry, 4.0, "вход")
		await move(entry, 0.5)
		key(&"upgrade_shield", "Q — щит", 1.2)
		await wait(0.4)
