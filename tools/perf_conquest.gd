extends Node
## Замер FPS экрана галактики (нужен рендер): 1000 созвездий с владениями, 10 с панорамы по кругу и
## масштаба туда-обратно. Лог — build/perf_conquest.log, exit 1 при FPS ниже порога.
##   $env:PERF_VSYNC = 'off'
##   & $env:GODOT --path . --resolution 1600x900 -s tools/run_node.gd -- res://tools/perf_conquest.gd
## Настоящее сохранение партии не трогается: путь подменяется.

const SCENE := "res://scenes/menus/ConquestGalaxy.tscn"
const SAVE := "user://conquest_perf.json"
const LOG := "res://build/perf_conquest.log"
const WARMUP := 2.0
const SAMPLE := 10.0
const MIN_FPS := 58.0
const FIGHTS := 60  # боёв до замера: на пустой карте нечего рисовать
const ZOOM_PERIOD := 0.12  # с между щелчками «колеса»
const ZOOM_TOP := 1.6

var screen: GalaxyScreen
var lines: PackedStringArray = []
var real_path: String
var time: float = 0.0
var next_zoom: float = 0.0
var zoom_in: bool = true
var frame_times: PackedFloat64Array = []
var second_start: float = 0.0
var second_frames: int = 0
var min_fps: float = INF
var zoom_frames: int = 0
var seen_zoom: float = 0.0
var draw_calls: int = 0


func _ready() -> void:
	# SettingsService при старте включает vsync и перебивает --disable-vsync
	if OS.get_environment("PERF_VSYNC") == "off":
		DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	real_path = ConquestService.path
	ConquestService.path = SAVE
	var galaxy := Galaxy.create(7, 4, PackedInt32Array([1, 1, 2, 2]), PlayerState.Difficulty.NORMAL,
			MapGen.Specials.FEW, Visibility.Mode.OFF)
	var fight := 0
	while fight < FIGHTS or galaxy.turn != 1:
		var target := galaxy.ai_target(galaxy.turn)
		if target == -1:
			galaxy.pass_turn()
			continue
		galaxy.begin_attack(target)
		galaxy.resolve(posmod(hash([fight, 3]), 3) != 0)
		fight += 1
	ConquestService.galaxy = galaxy
	ConquestService.last_battle = {}
	screen = (load(SCENE) as PackedScene).instantiate()
	add_child(screen)
	seen_zoom = screen.camera.zoom.x
	_line("экран галактики: окно %s, созвездий %d, линий %d, боёв до замера %d" % [get_window().size,
			galaxy.constellations.size(), galaxy.links.size(), galaxy.battles])


func _process(delta: float) -> void:
	time += delta
	var camera := screen.camera
	camera.pan(Vector2.from_angle(time * 1.3) * 900.0 * delta / camera.zoom.x)
	if time >= next_zoom:
		next_zoom = time + ZOOM_PERIOD
		var factor := CameraRig.ZOOM_STEP if zoom_in else 1.0 / CameraRig.ZOOM_STEP
		camera.zoom_at(camera.view_size() * Vector2(0.5 + 0.3 * sin(time), 0.5 + 0.2 * cos(time)), factor)
		if camera.target_zoom >= ZOOM_TOP:
			zoom_in = false
		elif camera.target_zoom <= camera.fit_zoom(Rect2(Vector2.ZERO, ConquestService.galaxy.map_size)) * 1.01:
			zoom_in = true
	if time < WARMUP:
		second_start = time
		seen_zoom = camera.zoom.x
		return
	frame_times.append(delta)
	second_frames += 1
	if not is_equal_approx(camera.zoom.x, seen_zoom):
		seen_zoom = camera.zoom.x
		zoom_frames += 1
	draw_calls = maxi(draw_calls, int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)))
	if time - second_start >= 1.0:
		var fps := second_frames / (time - second_start)
		min_fps = minf(min_fps, fps)
		_line("t=%2.0f с  FPS %.0f  масштаб %.2f" % [time - WARMUP, fps, camera.zoom.x])
		second_start = time
		second_frames = 0
	if time - WARMUP >= SAMPLE:
		_finish()


func _finish() -> void:
	var average := frame_times.size() / (time - WARMUP)
	# 1 % low — средний FPS по самому медленному проценту кадров
	frame_times.sort()
	var slow := frame_times.slice(frame_times.size() - maxi(1, frame_times.size() / 100))
	var slow_sum := 0.0
	for frame: float in slow:
		slow_sum += frame
	var passed := average >= MIN_FPS and min_fps >= MIN_FPS
	_line("PERF %s: %.0f с, средний FPS %.1f, минимальный за секунду %.1f (порог %.0f), 1 %% low %.1f, худший кадр %.1f мс, кадров с зумом %d из %d, draw calls до %d" % [
			"OK" if passed else "FAIL", time - WARMUP, average, min_fps, MIN_FPS, slow.size() / slow_sum,
			frame_times[-1] * 1000.0, zoom_frames, frame_times.size(), draw_calls])
	_line("GPU %s, монитор %.0f Гц, vsync %d" % [RenderingServer.get_video_adapter_name(),
			DisplayServer.screen_get_refresh_rate(), DisplayServer.window_get_vsync_mode()])
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(LOG).get_base_dir())
	var file := FileAccess.open(LOG, FileAccess.WRITE)
	file.store_string("\n".join(lines) + "\n")
	file.close()
	set_process(false)
	screen.queue_free()
	DirAccess.remove_absolute(SAVE)
	ConquestService.path = real_path
	ConquestService.load_data()
	get_tree().quit(0 if passed else 1)


func _line(text: String) -> void:
	lines.append(text)
	print(text)
