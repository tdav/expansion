extends Node
## Снимки спутников производства (нужен рендер):
##   godot --path . -s tools/run_node.gd -- res://tools/prod_orbit_shots.gd
## Пишет docs/shots/prod_orbit_*.png и 8 кадров вращения в docs/shots/prod_orbit_anim/.

const OUT := "res://docs/shots/"
const FRAMES := 8
const FRAME_STEP := 0.1  # с между кадрами серии
const ZOOM := 1.6
const CROP := Rect2i(0, 130, 1600, 300)  # верхний ряд (производство и щит) в кадрах серии


func _ready() -> void:
	get_window().size = Vector2i(1600, 900)
	DirAccess.make_dir_recursive_absolute(OUT + "prod_orbit_anim")
	var stage := _stage(false)
	await _save("prod_orbit_levels.png")
	# серия: время шагаем руками, чтобы кадры не зависели от FPS
	for orbit: ProdOrbit in stage.find_children("*", "ProdOrbit", true, false).filter(func(n: Node) -> bool:
			return (n as ProdOrbit).moving):
		orbit.set_process(false)
	for i: int in FRAMES:
		await _save("prod_orbit_anim/frame_%d.png" % i, CROP)
		for node: Node in stage.find_children("*", "ProdOrbit", true, false):
			if (node as ProdOrbit).moving:
				(node as ProdOrbit)._process(FRAME_STEP)
	stage.free()
	stage = _stage(true)
	await _save("prod_orbit_colorblind.png")
	stage.free()
	for count: int in [60, 200]:
		var game := _game(count)
		await get_tree().create_timer(1.0).timeout
		await _save("prod_orbit_game_%d.png" % count)
		game.free()
	get_tree().quit()


## Ряд 1: производство 1–3 и щит 3. Ряд 2: те же уровни у крупных звёзд других игроков.
## Ряд 3: скины, туман и упрощённый вид.
func _stage(colorblind: bool) -> Node2D:
	var palette := Palette.new(colorblind)
	var stage := Node2D.new()
	add_child(stage)
	stage.add_child(Background.new())
	var world := Node2D.new()
	world.scale = Vector2.ONE * ZOOM * get_viewport().get_visible_rect().size.x / 1600.0
	stage.add_child(world)
	var prod := StarState.Upgrade.PROD
	var shield := StarState.Upgrade.SHIELD
	# [x, y, размер, владелец, апгрейд, уровень, подпись, скин, туман, упрощённый]
	var rows: Array = [
		[130, 180, 1, 1, prod, 1, "уровень 1", &"default", false, false],
		[370, 180, 1, 1, prod, 2, "уровень 2", &"default", false, false],
		[610, 180, 1, 1, prod, 3, "уровень 3", &"default", false, false],
		[860, 180, 1, 1, shield, 3, "щит 3", &"default", false, false],
		[130, 360, 0, 2, prod, 1, "S, уровень 1", &"default", false, false],
		[370, 360, 2, 3, prod, 2, "L, уровень 2", &"default", false, false],
		[610, 360, 3, 4, prod, 3, "XL, уровень 3", &"default", false, false],
		[860, 360, 3, 2, shield, 2, "XL, щит 2", &"default", false, false],
	]
	for i: int in Skins.ALL.size():
		rows.append([80 + i * 135, 495, 1, 1, prod, 3, str(Skins.ALL[i]), Skins.ALL[i], false, false])
	rows.append([775, 495, 1, 2, prod, 3, "туман", &"default", true, false])
	rows.append([900, 495, 1, 2, prod, 3, "дальний зум", &"default", false, true])
	for row: Array in rows:
		var star := StarState.new()
		star.id = world.get_child_count()
		star.pos = Vector2(row[0], row[1])
		star.size = row[2]
		star.owner = row[3]
		star.upgrade = row[4]
		star.upgrade_level = row[5]
		star.ships = 128
		var view := StarView.new()
		view.skin = row[7]
		view.fogged = row[8]
		view.known_owner = star.owner
		view.simple = row[9]
		world.add_child(view)
		view.bind(star, palette)
		var caption := Label.new()
		caption.text = row[6]
		caption.add_theme_font_override("font", palette.font)
		caption.add_theme_font_size_override("font_size", 12)
		caption.position = Vector2(-60.0, -86.0 if row[1] < 400 else 48.0)
		caption.size = Vector2(120.0, 16.0)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		view.add_child(caption)
		caption.rotation = 0.0
	return stage


## Настоящая партия: у каждой занятой звезды производство случайного уровня.
func _game(count: int) -> Game:
	var params := MapGen.Params.new()
	params.seed = 3
	params.star_count = count
	params.player_count = 4
	params.map_size = MapGen.SIZES[MapGen.size_for(count)]
	params.human_players = 0
	var level := MapGen.generate(params)
	var game := (load("res://scenes/game/Game.tscn") as PackedScene).instantiate() as Game
	add_child(game)
	game.setup(level, SceneRouter.Mode.RANDOM, {"fog": Visibility.Mode.OFF})
	for star: StarState in game.sim.stars:
		star.owner = star.id % 4 + 1
		star.upgrade = StarState.Upgrade.SHIELD if star.id % 4 == 3 else StarState.Upgrade.PROD
		star.upgrade_level = star.id % 3 + 1
	return game


func _save(file: String, crop: Rect2i = Rect2i()) -> void:
	for i: int in 3:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var image := get_viewport().get_texture().get_image()
	if crop.has_area():
		var factor := image.get_width() / 1600.0
		image = image.get_region(Rect2i(Vector2i(Vector2(crop.position) * factor), Vector2i(Vector2(crop.size) * factor)))
	var err := image.save_png(OUT + file)
	if err != OK:
		push_error("не удалось сохранить %s: %s" % [file, error_string(err)])
	print("скриншот: ", OUT + file)
