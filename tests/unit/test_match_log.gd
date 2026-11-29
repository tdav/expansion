extends GutTest
## Запись партии (MatchLog): настройка, файл, команды, срезы, события, оборванный файл и разбор.

const SCENE := preload("res://scenes/game/Game.tscn")
const Report := preload("res://tools/match_report.gd")
const DIR := "user://test_match_logs"
const DUEL := "res://data/levels/test/duel.json"

var real_dir: String
var real_setting: bool
var real_web: bool


func before_all() -> void:
	real_dir = MatchLog.dir
	real_setting = SettingsService.match_log
	real_web = MenuScreen.web


func before_each() -> void:
	_clear()
	MatchLog.dir = DIR
	SettingsService.match_log = true
	MenuScreen.web = false


func after_all() -> void:
	_clear()
	MatchLog.dir = real_dir
	SettingsService.match_log = real_setting
	MenuScreen.web = real_web


func _clear() -> void:
	for file: String in _files():
		DirAccess.remove_absolute(DIR.path_join(file))
	DirAccess.remove_absolute(DIR)


func _files() -> PackedStringArray:
	return DirAccess.get_files_at(DIR) if DirAccess.dir_exists_absolute(DIR) else PackedStringArray()


func _game(level: LevelData = null) -> Game:
	if level == null:
		level = LevelIO.load_file(DUEL)["level"]
	var game: Game = SCENE.instantiate()
	add_child_autofree(game)
	game.setup(level, SceneRouter.Mode.RANDOM, {})
	game.set_process(false)
	return game


## Партию ведут сами тесты: ИИ думает и симуляция идёт кадрами по 0,1 с.
func _play(game: Game, seconds: float) -> void:
	var driver: AIDriver = null
	for node: Node in game.controllers.get_children():
		if node is AIDriver:
			driver = node
	while game.sim.elapsed < seconds and game.state == Game.State.PLAYING:
		if driver != null:
			driver._process(0.1)
		game.advance(0.1)


func _bots() -> LevelData:
	var params := MapGen.Params.new()
	params.seed = 3
	params.player_count = 4
	params.star_count = 40
	params.map_size = MapGen.SIZES[MapGen.size_for(40)]
	params.human_players = 0
	params.difficulty = PlayerState.Difficulty.EASY
	params.teams = PackedInt32Array([1, 1, 1, 2])
	return MapGen.generate(params)


func _of(records: Array[Dictionary], kind: String) -> Array:
	return records.filter(func(r: Dictionary) -> bool: return r["k"] == kind)


func test_disabled_writes_no_files() -> void:
	SettingsService.match_log = false
	var game := _game()
	game.issue({"t": "send", "p": 1, "src": [0], "dst": 2, "pct": 0.5})
	_play(game, 6.0)
	assert_null(game.match_log)
	assert_eq(_files().size(), 0)


func test_web_writes_no_files() -> void:
	MenuScreen.web = true
	var game := _game()
	assert_null(game.match_log)
	assert_eq(_files().size(), 0)


func test_header_commands_slices_and_events() -> void:
	var game := _game()
	assert_true(game.issue({"t": "send", "p": 1, "src": [0], "dst": 2, "pct": 1.0}))
	assert_false(game.issue({"t": "send", "p": 1, "src": [1], "dst": 2, "pct": 1.0}), "чужая звезда")
	_play(game, 12.0)
	game.surrender()
	assert_eq(_files().size(), 1)
	assert_true(_files()[0].ends_with("_random.json"), _files()[0])

	var records := MatchLog.read_file(game.match_log.path)
	var head: Dictionary = records[0]
	assert_eq(head["k"], "head")
	assert_eq(int(head["v"]), MatchLog.VERSION)
	assert_eq(head["mode"], "random")
	assert_eq(int(head["local"]), 1)
	for key: String in ["speed", "fog", "difficulty", "seed"]:
		assert_true(head.has(key), key)
	var players: Array = head["players"]
	assert_eq(players.size(), 2)
	for key: String in ["id", "team", "ai", "difficulty", "name"]:
		assert_true((players[0] as Dictionary).has(key), key)
	assert_true(LevelIO.parse(JSON.stringify(head["level"]))["ok"], "уровень целиком")

	# ИИ тоже шлёт команды — смотрим только на свои
	var mine := _of(records, "cmd").filter(func(r: Dictionary) -> bool: return int(r["c"]["p"]) == 1)
	assert_eq(mine.size(), 2)
	assert_true(mine[0]["ok"])
	assert_gt(int(mine[0]["n"]), 0, "сколько кораблей ушло")
	assert_eq(int(mine[0]["to"]), 0, "цель была нейтральной")
	assert_false(mine[1]["ok"], "отклонённая помечена")
	assert_eq(int(mine[1]["n"]), 0)

	var times: Array = _of(records, "snap").map(func(r: Dictionary) -> float: return r["t"])
	assert_eq(times.size(), 4, "0, 5, 10 с и итоговый: %s" % str(times))
	assert_almost_eq(float(times[1]), 5.0, 0.2)
	assert_almost_eq(float(times[2]), 10.0, 0.2)
	var first: Dictionary = _of(records, "snap")[0]["p"]["1"]
	for key: String in ["stars", "on_stars", "flying", "prod", "shield", "prod_up", "waypoints", "full", "idle"]:
		assert_true(first.has(key), key)
	assert_eq(int(first["stars"]), 1)
	assert_gt(float(first["prod"]), 0.0)

	var events := _of(records, "ev")
	assert_true(events.any(func(r: Dictionary) -> bool: return r["e"] == "capture" and int(r["new"]) == 1))
	var last: Dictionary = events.back()
	assert_eq(last["e"], "end")
	assert_eq(int(last["winner"]), 2)
	assert_false(last["won"])


func test_elimination_is_written_once() -> void:
	var game := _game()
	var star := game.sim.star_by_id(1)
	star.owner = 1
	_play(game, 1.0)
	var out := _of(MatchLog.read_file(game.match_log.path), "ev").filter(
			func(r: Dictionary) -> bool: return r["e"] == "out")
	assert_eq(out.size(), 1)
	assert_eq(int(out[0]["p"]), 2)


func test_sink_replaced_from_outside_is_still_logged() -> void:
	var game := _game()
	game.command_sink = func(_cmd: Dictionary) -> bool: return false
	assert_false(game.issue({"t": "wpc", "p": 1, "src": 0}))
	var commands := _of(MatchLog.read_file(game.match_log.path), "cmd")
	assert_eq(commands.size(), 1)
	assert_false(commands[0]["ok"])


func test_host_logs_commands_of_remote_players() -> void:
	var game := _game()
	# партия без сети: хосту для приёма команды нужны только игра и слот отправителя
	var host: NetGameController = autofree(NetGameController.new())
	autofree(host.status)  # в дерево подпись добавляет setup, а он здесь не зовётся
	host.game = game
	host.members = {"guest": 2}
	assert_true(host.on_client_payload("guest", {"c": {"t": "send", "p": 2, "src": [1], "dst": 5, "pct": 1.0}}))
	# мусор из сети отклоняется и не роняет запись
	assert_false(host.on_client_payload("guest", {"c": {"t": 5, "p": 2, "dst": "x"}}))
	var commands := _of(MatchLog.read_file(game.match_log.path), "cmd").filter(
			func(r: Dictionary) -> bool: return int(r["c"]["p"]) == 2)
	assert_eq(commands.size(), 2)
	assert_true(commands[0]["ok"])
	assert_gt(int(commands[0]["n"]), 0)
	assert_false(commands[1]["ok"])


func test_log_does_not_change_the_match() -> void:
	var level := _bots()
	var logged := _game(level)
	_play(logged, 60.0)
	assert_not_null(logged.match_log)
	assert_gt(_of(MatchLog.read_file(logged.match_log.path), "cmd").size(), 0, "команды ИИ записаны")
	SettingsService.match_log = false
	var plain := _game(level)
	_play(plain, 60.0)
	assert_eq(JSON.stringify(logged.sim.to_snapshot()), JSON.stringify(plain.sim.to_snapshot()))


func test_torn_file_is_readable_while_battle_runs() -> void:
	var game := _game()
	_play(game, 11.0)
	var path := game.match_log.path
	var text := FileAccess.get_file_as_string(path)
	assert_gt(MatchLog.read_file(path).size(), 3, "строки на диске до конца боя")
	var torn := DIR.path_join("torn.json")
	var file := FileAccess.open(torn, FileAccess.WRITE)
	file.store_string(text + "{\"k\":\"snap\",\"t\":15.0,\"p\":{\"1\":{\"sta")
	file.close()
	var records := MatchLog.read_file(torn)
	assert_eq(records.size(), MatchLog.read_file(path).size(), "оборванная строка отброшена")
	assert_string_contains(Report.build(records), "Партия оборвана")


func test_two_battles_get_different_files() -> void:
	var one := _game()
	var two := _game()
	assert_ne(one.match_log.path, two.match_log.path)
	assert_eq(_files().size(), 2)


func test_report_sections() -> void:
	var game := _game(_bots())
	_play(game, 90.0)
	game.surrender()
	var text := Report.build(MatchLog.read_file(game.match_log.path))
	for title: String in ["Срезы по сторонам", "Кто вышел вперёд", "Простаивающие корабли", "Атаки",
			"Атаки союзников", "Потерянные звёзды", "Победил"]:
		assert_string_contains(text, title)


func test_result_panel_shows_real_path() -> void:
	var game := _game()
	game.surrender()
	assert_true(game.result_panel.log_label.visible)
	assert_eq(game.result_panel.log_label.text, "Запись: " + ProjectSettings.globalize_path(game.match_log.path))
	SettingsService.match_log = false
	var plain := _game()
	plain.surrender()
	assert_false(plain.result_panel.log_label.visible)


func _toggle_captions() -> Array:
	var menu: Control = (load("res://scenes/menus/Settings.tscn") as PackedScene).instantiate()
	add_child_autofree(menu)
	return menu.find_children("*", "Label", true, false).map(func(l: Label) -> String: return l.text)


func test_settings_toggle_on_desktop_only() -> void:
	assert_has(_toggle_captions(), "Запись партии (для разработчика)")
	MenuScreen.web = true
	assert_does_not_have(_toggle_captions(), "Запись партии (для разработчика)")


func test_setting_is_off_by_default_and_saved() -> void:
	const SettingsScript := preload("res://scripts/autoload/settings_service.gd")
	var path := "user://test_settings_match_log.cfg"
	DirAccess.remove_absolute(path)
	var service: SettingsScript = autofree(SettingsScript.new())
	service.path = path
	assert_false(service.match_log)
	service.match_log = true
	service.save()
	var reloaded: SettingsScript = autofree(SettingsScript.new())
	reloaded.path = path
	reloaded.load_settings()
	assert_true(reloaded.match_log)
	DirAccess.remove_absolute(path)
