extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c09"
	heading = "Туман войны"


func play() -> void:
	var params := MapGen.Params.new()
	params.seed = 3
	params.star_count = Balance.MAX_STARS
	params.player_count = Balance.MAX_PLAYERS
	params.map_size = MapGen.SIZES[MapGen.size_for(Balance.MAX_STARS)]
	var level := MapGen.generate(params)
	open_game(level)
	for node: Node in game.controllers.get_children():
		node.queue_free()  # ИИ не должен вмешиваться в показ
	game.camera.set_process(true)
	var own: Array[int] = []
	for item: StarState in game.sim.stars:
		if item.owner == 1:
			own.append(item.id)
	var home := own[0]
	await at(0, 0.4)
	mark(home, 4.0, "ваша звезда и соседи")
	await move(home, 0.8)

	# захват расходится от старта: обзор и камера растут следом
	await at(1)
	cursor_visible = false
	var pause := maxf((paragraphs[1].y - paragraphs[1].x) / 26.0, 0.15)
	var head := 0
	while own.size() < 22 and head < own.size():
		for next: int in game.sim.graph.neighbors(own[head]):
			if own.size() < 22 and not own.has(next):
				own.append(next)
				star(next).owner = 1
				star(next).ships = 20.0
				await wait(pause)
		head += 1

	# дальнюю часть отдаём нейтралам: она остаётся в памяти
	await at(2)
	for star_id: int in own.slice(8):
		star(star_id).owner = 0
	cursor_visible = true
	await at(2, 0.3)
	var remembered: int = own[own.size() - 1]
	mark(remembered, 6.0, "увидено раньше")
	await move(remembered, 1.0)

	await at(3)
	await move(game.camera.screen_to_world(Vector2(800.0, 420.0)), 0.5)
	for i: int in 5:
		wheel(true)
		await wait(0.35)
	await at(3, 0.42)
	for i: int in 12:
		wheel(false)
		await wait(0.12)
	for i: int in 4:
		wheel(true)
		await wait(0.12)
	await at(3, 0.72)
	# пустое место: ни одной звезды под курсором
	var empty := Vector2(130.0, 300.0)
	while game.input_controller.star_at(game.camera.screen_to_world(empty)) != -1:
		empty.y += 40.0
	await move(game.camera.screen_to_world(empty), 0.4)
	await double_click(game.camera.screen_to_world(empty))

	await at(4, 0.3)
	open_screen("res://scenes/menus/RandomBattle.tscn")
	(screen.get("seed_box") as SpinBox).value = 3
	(screen.get("players_box") as SpinBox).value = Balance.MAX_PLAYERS
	(screen.get("stars_box") as SpinBox).value = Balance.MAX_STARS
	var fog: OptionButton = screen.get("fog_option")
	mark(fog, 3.0, "Авто / Вкл / Выкл")
	await move(fog, 0.7)
	await at(4, 0.64)
	open_game(level)
	for node: Node in game.controllers.get_children():
		node.queue_free()
	mark(game.hud.forces, 5.0, "противники скрыты")
	await move(Vector2(1200.0, 600.0), 0.5)
