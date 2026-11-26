extends GutTest
## SaveService на отдельном файле: настоящий user://save.json не трогаем.

const SaveScript := preload("res://scripts/autoload/save_service.gd")
const PATH := "user://test_save.json"
const GOALS := {"time_s": 60, "max_moves": 10}


func before_each() -> void:
	DirAccess.remove_absolute(PATH)
	DirAccess.remove_absolute(PATH + ".bak")


func after_all() -> void:
	before_each()


func make() -> SaveScript:
	var service: SaveScript = autofree(SaveScript.new())
	service.path = PATH
	service.campaign_ids = PackedStringArray(["a", "b", "c", "d"])
	service.load_data()
	return service


func write(text: String) -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_save_roundtrip_survives_reload() -> void:
	make().record_result("a", true, 50.5, 5, GOALS)
	var reloaded := make()
	assert_eq(reloaded.level_result("a"), {"stars": 3, "best_time": 50.5, "best_moves": 5})
	assert_eq(reloaded.total_stars(), 3)
	assert_true(reloaded.is_unlocked("b"))
	assert_false(reloaded.is_unlocked("c"))
	reloaded.reset_progress()
	assert_eq(make().total_stars(), 0)


func test_three_stars_when_time_and_moves_met() -> void:
	var service := make()
	assert_eq(service.record_result("a", false, 1.0, 1, GOALS), 0, "поражение")
	assert_false(service.is_unlocked("b"))
	assert_eq(service.record_result("a", true, 90.0, 20, GOALS), 1, "только победа")
	assert_eq(service.record_result("a", true, 60.0, 11, GOALS), 2, "время на границе")
	assert_eq(service.record_result("a", true, 60.0, 10, GOALS), 3, "обе цели на границе")
	assert_eq(service.record_result("a", true, 300.0, 50, GOALS), 1)
	assert_eq(service.level_result("a"), {"stars": 3, "best_time": 60.0, "best_moves": 10}, "лучшее не портится")


func test_skip_token_granted_per_three_stars() -> void:
	var service := make()
	assert_eq(service.skips(), 0)
	assert_false(service.use_skip("b"), "нет токенов")
	service.record_result("a", true, 10.0, 1, GOALS)
	service.record_result("a", true, 10.0, 1, GOALS)
	assert_eq(service.skips(), 1, "один токен за уровень")
	assert_false(service.use_skip("b"), "уже открыт")
	assert_false(service.use_skip("d"), "не следующий")
	assert_true(service.use_skip("c"))
	assert_eq(service.skips(), 0)
	assert_true(make().is_unlocked("c"))
	assert_eq(service.unlocked_skins(), [&"default"] as Array[StringName])


func test_migrates_save_without_version_field() -> void:
	write('{"levels":{"a":{"stars":2,"best_time":40,"best_moves":7}}}')
	var service := make()
	assert_eq(service.level_result("a"), {"stars": 2, "best_time": 40.0, "best_moves": 7})
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	assert_eq(int(data.get("version", 0)), SaveScript.VERSION)
	assert_false(FileAccess.file_exists(PATH + ".bak"))


func test_corrupted_save_resets_with_backup() -> void:
	for broken: String in ["{oops", "[1,2]", '{"version":1,"levels":{"a":5}}']:
		before_each()
		write(broken)
		var service := make()
		assert_eq(service.total_stars(), 0, broken)
		assert_eq(FileAccess.get_file_as_string(PATH + ".bak"), broken, broken)
		assert_true(JSON.parse_string(FileAccess.get_file_as_string(PATH)) is Dictionary, broken)
