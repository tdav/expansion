extends Node
## Снимки фона: меню, бой (стоит и два кадра подряд при медленной панораме), галактика «Завоевания»,
## и серия кадров одного фона при дробной панораме (pan_00…pan_15) — по ней видно мерцание точек.
##   $env:SHOT_SIZE='1600x900'; godot --path . --position 6000,4000 --audio-driver Dummy --fixed-fps 60 -s tools/run_node.gd -- res://tools/background_shots.gd <папка>
## Файлы — <папка>/<сцена>_<размер>.png; размер окна в пикселях — SHOT_SIZE (на экране 150 % --resolution врёт).

const PAN := Vector2(0.37, 0.21)  # px мира за кадр: дробный сдвиг, на нём видно дрожание точек
const SERIES := 16


func _ready() -> void:
	var wanted := OS.get_environment("SHOT_SIZE").split("x")
	if wanted.size() == 2:
		get_window().size = Vector2i(wanted[0].to_int(), wanted[1].to_int())
	await get_tree().process_frame
	var out := OS.get_cmdline_user_args()[1] if OS.get_cmdline_user_args().size() > 1 else "res://build/background_shots"
	DirAccess.make_dir_recursive_absolute(out)
	var size := "%dx%d" % [get_window().size.x, get_window().size.y]

	var menu: Node = (load("res://scenes/menus/MainMenu.tscn") as PackedScene).instantiate()
	add_child(menu)
	await _save(out + "/menu_%s.png" % size, 1.0)
	menu.free()

	var params := MapGen.Params.new()
	params.seed = 1
	params.star_count = 120
	params.player_count = 4
	params.map_size = MapGen.SIZES[MapGen.size_for(120)]
	params.human_players = 1
	var game: Game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child(game)
	game.setup(MapGen.generate(params), SceneRouter.Mode.RANDOM, {"fog": Visibility.Mode.OFF})
	game.set_process(false)
	for node: Node in game.find_children("*", "AIDriver", true, false):
		node.set_process(false)
	await _save(out + "/battle_%s.png" % size, 0.5)
	for i: int in 2:
		game.camera.target_position += PAN
		game.camera.settle()
		await _save(out + "/battle_pan%d_%s.png" % [i + 1, size], 0.0)
	game.free()

	var background := Background.new()
	add_child(background)
	for i: int in SERIES:
		background.scroll = PAN * i
		await _save(out + "/pan_%02d_%s.png" % [i, size], 0.0)
	background.free()

	var real_path := ConquestService.path
	var real_galaxy := ConquestService.galaxy
	ConquestService.path = "user://background_shots.json"
	ConquestService.galaxy = Galaxy.create(7, 4, PackedInt32Array([1, 1, 2, 2]), PlayerState.Difficulty.NORMAL,
			MapGen.Specials.FEW, Visibility.Mode.OFF)
	ConquestService.last_battle = {}
	var screen: Node = (load("res://scenes/menus/ConquestGalaxy.tscn") as PackedScene).instantiate()
	add_child(screen)
	await _save(out + "/galaxy_%s.png" % size, 2.0)
	screen.free()
	ConquestService.path = real_path
	ConquestService.galaxy = real_galaxy
	DirAccess.remove_absolute("user://background_shots.json")
	get_tree().quit()


func _save(file: String, wait: float) -> void:
	if wait > 0.0:
		await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(file)
	print("снимок: ", file)
