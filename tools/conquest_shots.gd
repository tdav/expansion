extends Node
## Снимки экрана галактики «Завоевания» (нужен рендер) в docs/shots/conquest/, суффикс — размер окна:
##   godot --path . --resolution 1600x900 --fixed-fps 60 -s tools/run_node.gd -- res://tools/conquest_shots.gd
##   godot --path . --resolution 1280x720 --fixed-fps 60 -s tools/run_node.gd -- res://tools/conquest_shots.gd
## --fixed-fps 60 обязателен для покадровых серий анимаций (anim_*/, только при 1280x720): иначе
## долгое сохранение кадра превращается в рывок игрового времени. Заодно снимаются меню, настройки и итог.
## CONQUEST_PERF=on — вместо снимков замер FPS без vsync: 10 с панорамы и масштаба по карте из 1000 созвездий,
## лог build/perf_conquest_shots.log. Настоящее сохранение партии не трогается: путь подменяется.

const DIR := "res://docs/shots/conquest/"
const SCENE := "res://scenes/menus/ConquestGalaxy.tscn"
const SAVE := "user://conquest_shots.json"
const LOG := "res://build/perf_conquest_shots.log"
const PERF_TIME := 10.0
const WARMUP := 1.0

var suffix: String = ""


func _ready() -> void:
	var size := get_window().size
	suffix = "_%dx%d" % [size.x, size.y]
	var real_path := ConquestService.path
	var real_galaxy := ConquestService.galaxy
	var colorblind := SettingsService.colorblind
	ConquestService.path = SAVE
	ConquestService.galaxy = _galaxy()
	ConquestService.last_battle = {}
	if OS.get_environment("CONQUEST_PERF") == "on":
		await _perf()
	else:
		await _shots()
	SettingsService.colorblind = colorblind
	ConquestService.path = real_path
	ConquestService.galaxy = real_galaxy
	ConquestService.last_battle = {}
	DirAccess.remove_absolute(SAVE)
	get_tree().quit()


## Галактика после fights боёв: по умолчанию 2 на 2, видны свои, союзные, вражеские и нейтральные владения.
func _galaxy(count: int = 4, teams: PackedInt32Array = PackedInt32Array([1, 1, 2, 2]), fights: int = 60) -> Galaxy:
	var galaxy := Galaxy.create(7, count, teams, PlayerState.Difficulty.NORMAL, MapGen.Specials.FEW, Visibility.Mode.OFF)
	var fight := 0
	while fight < fights or galaxy.turn != 1:
		var target := galaxy.ai_target(galaxy.turn)
		if target == -1:
			galaxy.pass_turn()
			continue
		galaxy.begin_attack(target)
		galaxy.resolve(posmod(hash([fight, 3]), 3) != 0)
		fight += 1
	return galaxy


func _shots() -> void:
	var galaxy := ConquestService.galaxy
	# вход: заслонка гаснет, камера долетает до своих владений
	var screen := _open()
	await _series("entry", 12, 6)
	await _save("overview", 0.4)
	screen.camera.fly_to_fit()
	await _save("overview_fit", 1.0)
	screen.view.fly_to_area(galaxy.owned_by(1), GalaxyScreen.OWN_ZOOM)
	await _wait(1.0)
	# наведение и выбор цели
	var target := galaxy.targets(1)[0]
	screen.view.hovered = galaxy.targets(1)[1]
	screen.view.hover_mix = 0.0
	screen.view.picked.emit(target)
	await _series("target", 10, 2)
	screen.view.fly_to(target, 1.1)
	await _save("target", 1.0)
	screen.view.fly_to(galaxy.owned_by(1)[0], 1.8)
	await _save("zoom", 1.0)
	# плашка смены хода и раунда
	screen.show_plate("Раунд %d · Ваш ход" % (galaxy.round + 1))
	await _series("turn", 12, 9)
	# уход с экрана в заслонку
	screen.leave(func() -> void: pass)
	await _series("leave", 8, 2)
	screen.queue_free()

	# ход ИИ-врага: плашка, перелёт и стрелка
	galaxy.turn = 3
	screen = _open()
	await _series("ai_turn", 12, 6)
	await _save("ai_turn", 0.0)
	screen.queue_free()
	galaxy.turn = 1

	# после боя: волна захвата и «отбито»
	var captured := galaxy.targets(1)[2]
	var before := galaxy.constellations[captured - 1].owner
	galaxy.constellations[captured - 1].owner = 1
	ConquestService.last_battle = {"attacker": 1, "target": captured, "captured": true}
	screen = _open()
	await _wait(GalaxyView.FLY_TIME - 0.05)
	await _series("capture", 12, 5)
	screen.queue_free()
	ConquestService.last_battle = {"attacker": 1, "target": captured, "captured": true}
	screen = _open()
	await _save("capture", GalaxyView.FLY_TIME + 0.3)
	screen.queue_free()
	galaxy.constellations[captured - 1].owner = before
	ConquestService.last_battle = {"attacker": 1, "target": captured, "captured": false}
	screen = _open()
	await _wait(GalaxyView.FLY_TIME - 0.05)
	await _series("repelled", 10, 5)
	screen.queue_free()
	ConquestService.last_battle = {"attacker": 1, "target": captured, "captured": false}
	screen = _open()
	await _save("repelled", GalaxyView.FLY_TIME + 0.25)
	screen.queue_free()

	SettingsService.colorblind = true
	screen = _open()
	await _wait(1.2)
	screen.camera.fly_to_fit()
	await _save("colorblind_fit", 1.0)
	screen.view.fly_to(galaxy.owned_by(3)[0], 1.2)
	await _save("colorblind", 1.0)
	screen.queue_free()
	SettingsService.colorblind = false

	await _tables()
	await _menus()


## Таблица участников: двое, три на одного после боёв (ход ИИ), шестеро командами и режим дальтоников
## без команд с выбывшим участником.
func _tables() -> void:
	var real := ConquestService.galaxy
	var two := _galaxy(2, PackedInt32Array(), 0)
	var uneven := _galaxy(4, PackedInt32Array([1, 1, 1, 2]), 40)
	uneven.turn = 4
	var six := _galaxy(6, PackedInt32Array([1, 1, 1, 2, 2, 2]), 90)
	var blind := _galaxy(6, PackedInt32Array(), 90)
	for id: int in blind.owned_by(5):
		blind.constellations[id - 1].owner = 0
	for item: Array in [["two", two, false], ["teams", uneven, false], ["six", six, false], ["blind", blind, true]]:
		ConquestService.galaxy = item[1]
		SettingsService.colorblind = item[2]
		var screen := _open()
		await _wait(1.6)
		screen.camera.fly_to_fit()
		await _save("table_%s" % item[0], 2.0)  # плашка хода успевает погаснуть
		screen.queue_free()
		await get_tree().process_frame
	SettingsService.colorblind = false
	ConquestService.galaxy = real


## Меню режима, настройки и итог партии; переходы перехватываются.
func _menus() -> void:
	var stay := func(_path: String) -> void: pass
	var menu := _open_menu(SceneRouter.MENU_SCENE, stay)
	await _save("menus_main_menu", 0.5)
	menu.queue_free()
	ConquestService.save()
	menu = _open_menu(ConquestService.MENU_SCENE, stay)
	await _save("menus_menu", 0.5)
	(menu.get("new_button") as Button).pressed.emit()
	await _save("menus_menu_confirm", 0.5)
	menu.queue_free()
	DirAccess.remove_absolute(SAVE)
	menu = _open_menu(ConquestService.MENU_SCENE, stay)
	await _save("menus_menu_empty", 0.5)
	menu.queue_free()

	menu = _open_menu(ConquestService.SETUP_SCENE, stay)
	(menu.get("seed_box") as SpinBox).value = 878912
	await _save("menus_setup", 0.5)
	(menu.get("team_option") as OptionButton).select(1)
	menu.call("refresh")
	await _save("menus_setup_teams", 0.5)
	menu.set("team_choices", {2: 1, 3: 1, 4: 1})
	menu.call("refresh")
	await _save("menus_setup_invalid", 0.5)
	menu.queue_free()

	# итог партии: экран забывает партию при выходе — у каждого своя галактика
	var real := ConquestService.galaxy
	for won: bool in [true, false]:
		var galaxy := _galaxy()
		for c: Galaxy.Constellation in galaxy.constellations:
			if c.owner != 0 and galaxy.friendly(c.owner, 1) != won:
				c.owner = 0
		ConquestService.galaxy = galaxy
		menu = _open_menu(ConquestService.RESULT_SCENE, stay)
		var name := "result_%s" % ("won" if won else "lost")
		await _series(name, 10, 5)
		await _save("menus_" + name, 0.3)
		menu.queue_free()
		await get_tree().process_frame
	ConquestService.galaxy = real


func _perf() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var screen := _open()
	var camera := screen.camera
	var view_size := camera.view_size()
	var time := 0.0
	var frames := 0
	var second_frames := 0
	var second_start := 0.0
	var min_fps := INF
	var worst := 0.0
	var worst_note := ""
	var long_frames := 0
	var zoom_in := true
	var next_zoom := 0.0
	var redraws := 0
	var seen_zoom := camera.zoom.x
	while time < PERF_TIME + WARMUP:
		await get_tree().process_frame
		var delta := get_process_delta_time()
		time += delta
		# панорама по кругу и масштаб к курсору туда-обратно: базовый холст перерисовывается при зуме
		camera.pan(Vector2.from_angle(time * 1.3) * 900.0 * delta / camera.zoom.x)
		if time >= next_zoom:
			next_zoom = time + 0.12
			var factor := CameraRig.ZOOM_STEP if zoom_in else 1.0 / CameraRig.ZOOM_STEP
			camera.zoom_at(view_size * Vector2(0.5 + 0.3 * sin(time), 0.5 + 0.2 * cos(time)), factor)
			if camera.target_zoom >= 1.6:
				zoom_in = false
			elif camera.target_zoom <= camera.fit_zoom(Rect2(Vector2.ZERO, ConquestService.galaxy.map_size)) * 1.01:
				zoom_in = true
		if absf(camera.zoom.x - seen_zoom) > 0.0001:
			seen_zoom = camera.zoom.x
			redraws += 1
		if time < WARMUP:
			second_start = time
			continue
		frames += 1
		second_frames += 1
		if delta > worst:
			worst = delta
			worst_note = "на %.2f с, масштаб %.2f" % [time - WARMUP, camera.zoom.x]
		if delta > 1.0 / 58.0:
			long_frames += 1
		if time - second_start >= 1.0:
			min_fps = minf(min_fps, second_frames / (time - second_start))
			second_frames = 0
			second_start = time
	var average := frames / (time - WARMUP)
	var line := "экран галактики %s: созвездий %d, линий %d; средний FPS %.1f, минимальный за секунду %.1f, худший кадр %.1f мс (%s), кадров длиннее 17 мс %d, кадров с зумом %d" % [
			suffix, ConquestService.galaxy.constellations.size(), ConquestService.galaxy.links.size(), average, min_fps,
			worst * 1000.0, worst_note, long_frames, redraws]
	print(line)
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOG).get_base_dir())
	var file := FileAccess.open(LOG, FileAccess.READ_WRITE if FileAccess.file_exists(LOG) else FileAccess.WRITE)
	file.seek_end()
	file.store_line(line)
	file.close()
	print("PERF %s" % ("OK" if min_fps >= 58.0 else "LOW"))
	screen.queue_free()


func _open() -> GalaxyScreen:
	var screen: GalaxyScreen = (load(SCENE) as PackedScene).instantiate()
	add_child(screen)
	return screen


func _open_menu(scene: String, navigate: Callable) -> Control:
	var screen: Control = (load(scene) as PackedScene).instantiate()
	if "navigate" in screen:
		screen.set("navigate", navigate)
	add_child(screen)
	return screen


func _wait(seconds: float) -> void:
	if seconds > 0.0:
		await get_tree().create_timer(seconds).timeout


func _save(file: String, wait: float) -> void:
	await _wait(wait)
	await RenderingServer.frame_post_draw
	var name_png := ("%s%s.png" if file.begins_with("menus_") else "conquest_%s%s.png") % [file, suffix]
	get_viewport().get_texture().get_image().save_png(DIR + name_png)
	print("сохранён ", name_png)


## Покадровая серия анимации в docs/shots/conquest/anim_<name>/: frames снимков через every кадров.
## Запуск с --fixed-fps 60: каждый кадр — ровно 1/60 с игрового времени, сохранение JPEG не сбивает темп.
## Серии пишутся только при 1280x720; папка с .gdignore — Godot не импортирует кадры.
func _series(name: String, frames: int, every: int) -> void:
	if suffix != "_1280x720":
		await _wait(frames * every / 60.0)
		return
	var path := ProjectSettings.globalize_path(DIR + "anim_" + name)
	DirAccess.make_dir_recursive_absolute(path)
	FileAccess.open(path + "/.gdignore", FileAccess.WRITE).close()
	for i: int in frames:
		for frame: int in every:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		var image := get_viewport().get_texture().get_image()
		image.resize(image.get_width() * 3 / 4, image.get_height() * 3 / 4, Image.INTERPOLATE_LANCZOS)
		image.save_jpg(path + "/%02d.jpg" % i, 0.85)
	print("серия anim_%s: %d кадров через %d мс" % [name, frames, roundi(every * 1000.0 / 60.0)])
