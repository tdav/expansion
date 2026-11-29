extends Node
## Настройки (автолоад SettingsService), файл user://settings.cfg.
## Меняете поле — вызовите apply() (звук и окно) и save().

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
	load_settings()
	apply()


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
	var mode := DisplayServer.window_get_mode()
	var is_full := mode == DisplayServer.WINDOW_MODE_FULLSCREEN or mode == DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN
	# Развёрнутое окно без необходимости не трогаем.
	if fullscreen != is_full:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if fullscreen else DisplayServer.WINDOW_MODE_WINDOWED)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	get_tree().root.content_scale_factor = ui_scale
