extends Node
## Снимки экрана галактики «Завоевания» (нужен рендер) в docs/shots/conquest/, суффикс — размер окна:
##   godot --path . --resolution 1600x900 -s tools/run_node.gd -- res://tools/conquest_shots.gd
##   godot --path . --resolution 1280x720 -s tools/run_node.gd -- res://tools/conquest_shots.gd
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


## Галактика 2 на 2 после шестидесяти боёв: видны свои, союзные, вражеские и нейтральные владения.
func _galaxy() -> Galaxy:
	var galaxy := Galaxy.create(7, 4, PackedInt32Array([1, 1, 2, 2]), PlayerState.Difficulty.NORMAL,
			MapGen.Specials.FEW, Visibility.Mode.OFF)
	var fight := 0
	while fight < 60 or galaxy.turn != 1:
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
	var screen := _open()
	await _save("overview", 1.2)
	var target := galaxy.targets(1)[0]
	screen.view.hovered = galaxy.targets(1)[1]
	screen._on_picked(target)
	screen.view.fly_to(target, 1.1)
	await _save("target", 1.0)
	screen.view.fly_to(galaxy.owned_by(1)[0], 1.8)
	await _save("zoom", 1.0)
	screen.queue_free()

	# ход ИИ-врага: плашка, перелёт и стрелка
	galaxy.turn = 3
	screen = _open()
	await _save("ai_turn", 1.1)
	screen.queue_free()
	galaxy.turn = 1

	# после боя: волна захвата и «отбито» — снимок посреди анимации
	var captured := galaxy.targets(1)[2]
	var before := galaxy.constellations[captured - 1].owner
	galaxy.constellations[captured - 1].owner = 1
	ConquestService.last_battle = {"attacker": 1, "target": captured, "captured": true}
	screen = _open()
	await _save("capture", GalaxyView.FLY_TIME + 0.3)
	screen.queue_free()
	galaxy.constellations[captured - 1].owner = before
	ConquestService.last_battle = {"attacker": 1, "target": captured, "captured": false}
	screen = _open()
	await _save("repelled", GalaxyView.FLY_TIME + 0.25)
	screen.queue_free()

	SettingsService.colorblind = true
	screen = _open()
	screen.view.fly_to(galaxy.owned_by(3)[0], 1.2)
	await _save("colorblind", 1.0)
	screen.queue_free()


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
		worst = maxf(worst, delta)
		if time - second_start >= 1.0:
			min_fps = minf(min_fps, second_frames / (time - second_start))
			second_frames = 0
			second_start = time
	var average := frames / (time - WARMUP)
	var line := "экран галактики %s: созвездий %d, линий %d; средний FPS %.1f, минимальный за секунду %.1f, худший кадр %.1f мс, кадров с зумом %d" % [
			suffix, ConquestService.galaxy.constellations.size(), ConquestService.galaxy.links.size(), average, min_fps,
			worst * 1000.0, redraws]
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


func _save(file: String, wait: float) -> void:
	await get_tree().create_timer(wait).timeout
	await RenderingServer.frame_post_draw
	var name_png := "conquest_%s%s.png" % [file, suffix]
	get_viewport().get_texture().get_image().save_png(DIR + name_png)
	print("сохранён ", name_png)
