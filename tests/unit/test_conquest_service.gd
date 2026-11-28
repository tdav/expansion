extends GutTest
## ConquestService на отдельном файле и сцене-заглушке: настоящий user://conquest.json не трогаем.

const ServiceScript := preload("res://scripts/autoload/conquest_service.gd")
const PATH := "user://test_conquest.json"
const STUB := "res://tests/unit/router_stub/GameStub.tscn"


func before_each() -> void:
	DirAccess.remove_absolute(PATH)
	DirAccess.remove_absolute(PATH + ".tmp")


func after_each() -> void:
	SceneRouter.game_scene = SceneRouter.GAME_SCENE
	if get_tree().current_scene != null:
		get_tree().current_scene.free()


func after_all() -> void:
	before_each()


func make() -> ServiceScript:
	var service: ServiceScript = autofree(ServiceScript.new())
	service.path = PATH
	service.load_data()
	return service


func read_file() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(PATH))


func test_new_galaxy_writes_file() -> void:
	var service := make()
	assert_false(service.has_save())
	service.new_galaxy(21, 3, PackedInt32Array(), PlayerState.Difficulty.HARD, MapGen.Specials.MANY, Visibility.Mode.ON)
	assert_true(FileAccess.file_exists(PATH))
	assert_false(FileAccess.file_exists(PATH + ".tmp"), "временный файл переименован")
	assert_true(service.has_save())
	assert_eq(read_file(), JSON.parse_string(JSON.stringify(service.galaxy.to_dict())))


func test_load_restores_galaxy() -> void:
	var first := make()
	first.new_galaxy(22, 4, PackedInt32Array([1, 1, 2, 2]), PlayerState.Difficulty.NORMAL, MapGen.Specials.FEW, Visibility.Mode.AUTO)
	var second := make()
	assert_true(second.has_save())
	assert_eq(JSON.stringify(second.galaxy.to_dict()), JSON.stringify(first.galaxy.to_dict()))
	second.delete_save()
	assert_false(FileAccess.file_exists(PATH))
	assert_null(second.galaxy)
	assert_false(make().has_save())


func test_garbage_file_means_no_save() -> void:
	for text: String in ["", "{обрыв", "[1, 2]", "{\"version\": 0}"]:
		var file := FileAccess.open(PATH, FileAccess.WRITE)
		file.store_string(text)
		file.close()
		var service := make()
		assert_null(service.galaxy, "файл %s" % text)
		assert_false(service.has_save(), "файл %s" % text)
	# обрезанное настоящее сохранение
	var good := make()
	good.new_galaxy(23, 2, PackedInt32Array(), PlayerState.Difficulty.NORMAL, MapGen.Specials.NONE, Visibility.Mode.OFF)
	var whole := FileAccess.get_file_as_string(PATH)
	var cut := FileAccess.open(PATH, FileAccess.WRITE)
	cut.store_string(whole.left(whole.length() - 100))
	cut.close()
	assert_false(make().has_save(), "обрезанный файл")


func test_finish_battle_attacker_mapping() -> void:
	for player_wins: bool in [true, false]:
		var service := make()
		service.new_galaxy(24, 2, PackedInt32Array(), PlayerState.Difficulty.NORMAL, MapGen.Specials.NONE, Visibility.Mode.AUTO)
		var galaxy := service.galaxy
		galaxy.pass_turn()  # ходит ИИ 2, игрок защищается
		var target := galaxy.targets(2)[0]
		assert_true(galaxy.begin_attack(target))
		assert_false(service.player_attacks())
		service.finish_battle(player_wins)
		var expected := 0 if player_wins else 2
		assert_eq(galaxy.constellations[target - 1].owner, expected,
				"игрок защищается и %s" % ("побеждает" if player_wins else "проигрывает"))
		assert_eq(service.last_battle, {"attacker": 2, "target": target, "captured": not player_wins})
		assert_eq(galaxy.pending, {})
		assert_eq((read_file().pending as Dictionary), {}, "итог записан")
	var attacking := make()
	attacking.new_galaxy(25, 2, PackedInt32Array(), PlayerState.Difficulty.NORMAL, MapGen.Specials.NONE, Visibility.Mode.AUTO)
	var own_target := attacking.galaxy.targets(1)[0]
	assert_true(attacking.galaxy.begin_attack(own_target))
	assert_true(attacking.player_attacks())
	attacking.finish_battle(true)
	assert_eq(attacking.galaxy.constellations[own_target - 1].owner, 1, "игрок нападает и побеждает")


func test_finish_deletes_file_on_end() -> void:
	var service := make()
	service.new_galaxy(26, 2, PackedInt32Array(), PlayerState.Difficulty.NORMAL, MapGen.Specials.NONE, Visibility.Mode.AUTO)
	var galaxy := service.galaxy
	var enemy := galaxy.owned_by(2)[0]
	galaxy.constellations[galaxy.neighbors(enemy)[0] - 1].owner = 1
	assert_true(galaxy.begin_attack(enemy))
	service.save()
	service.finish_battle(true)
	assert_eq(galaxy.outcome(), Galaxy.Outcome.WON)
	assert_false(FileAccess.file_exists(PATH), "после конца партии файл удалён")
	assert_same(service.galaxy, galaxy, "галактика остаётся для экрана итога")
	assert_false(service.has_save())


func test_start_battle_saves_pending_before_scene_change() -> void:
	SceneRouter.game_scene = STUB
	var service := make()
	service.new_galaxy(27, 3, PackedInt32Array(), PlayerState.Difficulty.NORMAL, MapGen.Specials.FEW, Visibility.Mode.ON)
	var galaxy := service.galaxy
	galaxy.constellations[galaxy.owned_by(2)[0] - 1].owner = 0  # участник 2 выбыл: игрок боя 2 — участник 3
	var target := galaxy.targets(1)[0]
	service.start_battle(target)
	var saved: Dictionary = read_file().pending
	assert_eq(int(saved.get("attacker", 0)), 1, "pending в файле сразу, до смены сцены")
	assert_eq(int(saved.get("target", 0)), target)
	assert_eq(int(saved.get("seed", 0)), galaxy.pending.seed)
	await wait_process_frames(5)
	var scene := get_tree().current_scene
	assert_not_null(scene)
	assert_eq(scene.get("mode"), SceneRouter.Mode.CONQUEST)
	assert_eq(scene.get("options"), {"fog": Visibility.Mode.ON, "local_player_id": 1, "names": {"2": "ИИ 3"},
			"speed": Balance.GAME_SPEEDS[Balance.GAME_SPEED_DEFAULT]})
	var level: LevelData = scene.get("level")
	assert_eq(level.stars.size(), galaxy.constellations[target - 1].stars)
	assert_eq(level.players.size(), 2)
	assert_eq(level.players[0].team, 1)
	assert_eq(level.players[1].team, 2)
	assert_false(level.players[0].is_ai)
	assert_eq(LevelIO.to_json(level), LevelIO.to_json(MapGen.generate(galaxy.battle_params())), "тот же бой по pending")
