extends GutTest
## SettingsService на отдельном файле; apply() не вызываем — окно и шины не трогаем.

const SettingsScript := preload("res://scripts/autoload/settings_service.gd")
const PATH := "user://test_settings.cfg"


func before_each() -> void:
	DirAccess.remove_absolute(PATH)


func after_all() -> void:
	before_each()


func make() -> SettingsScript:
	var service: SettingsScript = autofree(SettingsScript.new())
	service.path = PATH
	service.load_settings()
	return service


func test_settings_roundtrip() -> void:
	var service := make()
	assert_eq(service.ui_scale, 1.0, "значения по умолчанию")
	assert_true(service.vsync)
	service.master_volume = 0.4
	service.music_volume = 0.0
	service.sfx_volume = 2.0
	service.fullscreen = true
	service.vsync = false
	service.ui_scale = 3.0
	service.colorblind = true
	service.skin = &"hex"
	service.player_name = "Игрок \"1\""
	service.last_server = "192.168.0.5:5080"
	service.game_speed = 0
	service.save()
	var reloaded := make()
	assert_eq(reloaded.master_volume, 0.4)
	assert_eq(reloaded.music_volume, 0.0)
	assert_eq(reloaded.sfx_volume, 1.0, "громкость в пределах 0..1")
	assert_true(reloaded.fullscreen)
	assert_false(reloaded.vsync)
	assert_eq(reloaded.ui_scale, 1.5, "масштаб в пределах 1.0..1.5")
	assert_true(reloaded.colorblind)
	assert_eq(reloaded.skin, &"hex")
	assert_eq(reloaded.player_name, "Игрок \"1\"")
	assert_eq(reloaded.last_server, "192.168.0.5:5080")
	assert_eq(reloaded.game_speed, 0, "последняя выбранная скорость")
	var fresh: SettingsScript = autofree(SettingsScript.new())
	assert_eq(fresh.game_speed, Balance.GAME_SPEED_DEFAULT, "по умолчанию — «Нормальная»")
