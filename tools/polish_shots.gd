extends Node
## Снимки обратной связи §C.4 на маленькой постановочной партии (нужен рендер, не headless):
##   godot --path . -s tools/run_node.gd -- res://tools/polish_shots.gd
## Пишет docs/shots/polish_*.png и строки наблюдений в stdout.

const OUT := "res://docs/shots/polish_%s.png"

var game: Game
var mouse_world: Vector2 = Vector2(-10000.0, -10000.0)


func _ready() -> void:
	game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(_level(), SceneRouter.Mode.RANDOM, {})
	game.menu_sink = get_tree().quit
	get_tree().process_frame.connect(_hold_mouse)
	run()


## Настоящая мышь над окном не должна сбивать постановку.
func _hold_mouse() -> void:
	game.input_controller.mouse_pos = game.camera.world_to_screen(mouse_world)


func run() -> void:
	var sim := game.sim
	var controller := game.input_controller
	await _wait(1.8)
	_log("старт боя")

	mouse_world = sim.star_by_id(2).pos
	await _wait(0.4)
	await _shot("hover")

	controller.select([0, 1])
	await _wait(0.6)
	await _shot("preview")

	controller.press_action = &"select"
	controller.press_star = 0
	controller.dragging = true
	mouse_world = Vector2(760.0, 760.0)
	await _wait(0.3)
	await _shot("drag")
	controller.cancel_drag()
	controller.select([])

	mouse_world = Vector2(-10000.0, -10000.0)
	game.upgrade(1, StarState.Upgrade.SHIELD)
	await _wait(0.04)
	await _shot("deny")
	await _wait(0.8)

	sim.star_by_id(2).ships = 1.0
	sim.cmd_send(1, PackedInt32Array([0]), 2, 1.0)
	await _captured(2, 1)
	await _wait(0.12)
	await _shot("capture")
	_log("после захвата нейтрала, смещение камеры %s" % game.camera.offset)
	await _wait(1.2)

	sim.star_by_id(2).ships = 1.0
	sim.cmd_send(2, PackedInt32Array([3]), 2, 1.0)
	await _captured(2, 2)
	await _wait(0.08)
	await _shot("loss")
	_log("потеря звезды, смещение камеры %s (тряска)" % game.camera.offset)
	await _wait(1.2)

	# у врага остаётся одна звезда: 4-я переходит нам, 2-я возвращается
	sim.star_by_id(4).owner = 0
	sim.star_by_id(2).ships = 0.0
	sim.star_by_id(0).ships = 60.0
	sim.cmd_send(1, PackedInt32Array([0]), 2, 0.5)
	await _captured(2, 1)
	sim.star_by_id(3).ships = 3.0
	await _wait(0.3)
	sim.star_by_id(2).ships = 40.0
	sim.cmd_send(1, PackedInt32Array([2]), 3, 1.0)
	await _wait(0.2)
	_log("перед последним захватом")
	await _captured(3, 1)
	await _wait(0.12)
	_log("slow-mo: time_scale %.2f, осталось %.2f с" % [Engine.time_scale, game.fx.slow_mo.left])
	await _shot("slowmo")
	await _wait(2.2)
	_log("окно победы, time_scale %.2f" % Engine.time_scale)
	await _shot("victory")
	get_tree().quit()


func _captured(star_id: int, owner_id: int) -> void:
	var limit := Time.get_ticks_msec() + 40000
	while game.sim.star_by_id(star_id).owner != owner_id:
		if Time.get_ticks_msec() > limit:
			printerr("SCRIPT ERROR: звезда %d не захвачена" % star_id)
			get_tree().quit(1)
		await get_tree().process_frame


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _log(text: String) -> void:
	var track := AudioService.music_player.stream.resource_path.get_file()
	print("POLISH %s | музыка %s, состояние %s" % [text, track, Game.State.keys()[game.state]])


func _shot(shot_name: String) -> void:
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path(OUT % shot_name)
	var error := get_viewport().get_texture().get_image().save_png(path)
	print("POLISH снимок %s: %s" % [path, error_string(error)])


func _level() -> LevelData:
	var level := LevelData.new()
	level.id = "polish"
	level.name = "Проверка эффектов"
	level.size = Vector2i(1600, 900)
	# x, y, размер, владелец, корабли
	for row: Array in [[300, 480, 2, 1, 60], [520, 220, 1, 1, 12], [700, 480, 1, 0, 15],
			[1100, 480, 2, 2, 40], [1320, 230, 1, 2, 8]]:
		var star := StarState.new()
		star.id = level.stars.size()
		star.pos = Vector2(row[0], row[1])
		star.size = row[2] as StarState.Size
		star.owner = row[3]
		star.ships = row[4]
		level.stars.append(star)
	level.lanes = [Vector2i(0, 1), Vector2i(0, 2), Vector2i(1, 2), Vector2i(2, 3), Vector2i(3, 4)]
	for id: int in [1, 2]:
		var player := PlayerState.new()
		player.id = id
		player.color = Color(PlayerState.DEFAULT_COLORS[id - 1])
		level.players.append(player)
	return level
