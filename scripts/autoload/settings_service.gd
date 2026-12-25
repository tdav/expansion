extends Node
## Настройки (автолоад SettingsService), файл user://settings.cfg.
## Меняете поле — вызовите apply() (звук и окно) и save().
## Полный экран переключает и сам Godot (действие ui_toggle_fullscreen: Alt+Enter, F11), и браузер (Esc):
## поле fullscreen и файл каждый кадр догоняют окно, флажок настроек слушает fullscreen_changed.

signal fullscreen_changed(on: bool)

const SECTION := "settings"
const UI_SCALE_MIN := 1.0
const UI_SCALE_MAX := 1.5
## Сохраняемые поля.
const KEYS: Array[String] = ["master_volume", "music_volume", "sfx_volume", "fullscreen", "vsync",
		"ui_scale", "colorblind", "skin", "player_name", "last_server", "game_speed", "match_log"]

var local_player_id: int = 1

## Тесты подменяют путь и вызывают load_settings().
var path: String = "user://settings.cfg"

## Громкости 0..1.
var master_volume: float = 1.0:
	set(value):
		master_volume = clampf(value, 0.0, 1.0)
var music_volume: float = 0.7:
	set(value):
		music_volume = clampf(value, 0.0, 1.0)
var sfx_volume: float = 1.0:
	set(value):
		sfx_volume = clampf(value, 0.0, 1.0)
var fullscreen: bool = false
var vsync: bool = true
var ui_scale: float = 1.0:
	set(value):
		ui_scale = clampf(value, UI_SCALE_MIN, UI_SCALE_MAX)
var colorblind: bool = false
## Писать каждый бой в user://match_logs (для разработчика); в веб-версии не действует.
var match_log: bool = false
var skin: StringName = &"default"
var player_name: String = "Игрок"
var last_server: String = ""
## Индекс в Balance.GAME_SPEEDS: последняя выбранная перед боем скорость.
var game_speed: int = Balance.GAME_SPEED_DEFAULT:
	set(value):
		game_speed = clampi(value, 0, Balance.GAME_SPEEDS.size() - 1)


func _ready() -> void:
	# Alt+Enter и F11 гасим и на паузе
	process_mode = Node.PROCESS_MODE_ALWAYS
	load_settings()
	apply()
	# в headless окна нет: сверка с ним затёрла бы сохранённый режим игрока
	set_process(DisplayServer.get_name() != "headless")


## Window переключил режим ещё до раздачи события. Дальше его не пускаем: Alt+Enter был бы и Enter
## («Заново» на итоге партии).
func _input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_toggle_fullscreen"):
		get_viewport().set_input_as_handled()


## Сверка по DisplayServer, а не по Window.mode: геттер Window перезаписывает своё поле, а в браузере
## режим меняется не сразу, а по событию fullscreenchange — встроенный переключатель сбился бы на шаг.
## Поле Window обновляем, только когда режим уже сменился: после выхода из полного экрана через Esc
## браузера Alt+Enter иначе сработал бы со второго раза.
func _process(_delta: float) -> void:
	# свёрнутое окно — ни полный экран, ни оконный: иначе свернул и закрыл — при запуске окно
	if DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_MINIMIZED:
		return
	var is_full := window_is_fullscreen()
	if is_full != fullscreen:
		var _refreshed := get_tree().root.mode  # геттер обновляет поле Window из DisplayServer
		fullscreen = is_full
		save()
		fullscreen_changed.emit(is_full)


func window_is_fullscreen() -> bool:
	var mode := DisplayServer.window_get_mode()
	return mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN


## Отсутствующие и неверного типа значения остаются по умолчанию.
func load_settings() -> void:
	var config := ConfigFile.new()
	if not FileAccess.file_exists(path) or config.load(path) != OK:
		return
	for key: String in KEYS:
		var value: Variant = config.get_value(SECTION, key, get(key))
		if typeof(value) == typeof(get(key)):
			set(key, value)


func save() -> void:
	var config := ConfigFile.new()
	for key: String in KEYS:
		config.set_value(SECTION, key, get(key))
	var error := config.save(path)
	if error != OK:
		push_error("SettingsService: не удалось записать %s: %s" % [path, error_string(error)])


## Применяет громкость, режим окна, VSync и масштаб интерфейса.
func apply() -> void:
	# Ноль громкости — около -80 дБ вместо минус бесконечности.
	AudioService.set_bus_volume_db(&"Master", linear_to_db(maxf(master_volume, 0.0001)))
	AudioService.set_bus_volume_db(&"Music", linear_to_db(maxf(music_volume, 0.0001)))
	AudioService.set_bus_volume_db(&"SFX", linear_to_db(maxf(sfx_volume, 0.0001)))
	# Развёрнутое окно без необходимости не трогаем. Режим — через Window: встроенный переключатель
	# смотрит на его поле mode, а не на DisplayServer.
	if fullscreen != window_is_fullscreen():
		get_tree().root.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	get_tree().root.content_scale_factor = ui_scale
