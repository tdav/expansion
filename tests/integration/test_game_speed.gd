extends GutTest
## Скорость игры выбирается перед боем (дизайн 2026-11-28-speed-and-spiral, раздел 1):
## три ступени, в бою не меняется, последний выбор в SettingsService, все экраны передают её в бой.
## Настоящие user://settings.cfg и user://conquest.json не трогаем; бой — сцена-заглушка роутера.

const GAME := preload("res://scenes/game/Game.tscn")
const STUB := "res://tests/unit/router_stub/GameStub.tscn"
const SETTINGS_PATH := "user://test_game_speed.cfg"
const CONQUEST_PATH := "user://test_game_speed.json"
const DUEL := "res://data/levels/test/duel.json"
const SLOW := 0
const FAST := 2

var real_settings_path: String
var real_speed: int
var real_conquest_path: String
var visited: Array[String] = []


## Перехватывает то, что NetSession отправил бы серверу.
class SpyClient:
	extends SignalRClient

	func send(_target: String, _args: Array) -> void:
		pass


func before_all() -> void:
	real_settings_path = SettingsService.path
	real_speed = SettingsService.game_speed
	real_conquest_path = ConquestService.path


func before_each() -> void:
	visited.clear()
	DirAccess.remove_absolute(SETTINGS_PATH)
	DirAccess.remove_absolute(CONQUEST_PATH)
	SettingsService.path = SETTINGS_PATH
	SettingsService.game_speed = Balance.GAME_SPEED_DEFAULT
	ConquestService.path = CONQUEST_PATH
	ConquestService.load_data()
	SceneRouter.game_scene = STUB


func after_each() -> void:
	SceneRouter.game_scene = SceneRouter.GAME_SCENE
	if get_tree().current_scene != null and get_tree().current_scene.scene_file_path == STUB:
		get_tree().current_scene.free()


func after_all() -> void:
	DirAccess.remove_absolute(SETTINGS_PATH)
	DirAccess.remove_absolute(CONQUEST_PATH)
	SettingsService.path = real_settings_path
	SettingsService.game_speed = real_speed
	ConquestService.path = real_conquest_path
	ConquestService.load_data()


func _battle(options: Dictionary, mode: SceneRouter.Mode = SceneRouter.Mode.RANDOM) -> Game:
	var game: Game = GAME.instantiate()
	add_child_autofree(game)
	game.setup(LevelIO.load_file(DUEL)["level"], mode, options)
	game.set_process(false)
	return game


func _open(scene: String) -> Control:
	var screen: Control = (load(scene) as PackedScene).instantiate()
	if "navigate" in screen:
		screen.set("navigate", func(path: String) -> void: visited.append(path))
	add_child_autofree(screen)
	return screen


## Выбор ступени так, как его делает игрок: select + сигнал.
func _choose(option: OptionButton, index: int) -> void:
	option.select(index)
	option.item_selected.emit(index)


## Опции, с которыми роутер собрал бы бой (сцена-заглушка запоминает setup).
func _launched_options() -> Dictionary:
	await wait_process_frames(5)
	var scene := get_tree().current_scene
	assert_not_null(scene)
	assert_eq(scene.scene_file_path, STUB)
	return scene.get("options") if scene != null else {}


# --- ступени и бой ---

func test_three_steps_normal_by_default() -> void:
	assert_eq(Balance.GAME_SPEEDS, [0.25, 0.5, 1.0] as Array[float])
	assert_eq(Balance.GAME_SPEED_TITLES, ["Медленная", "Нормальная", "Очень быстрая"] as Array[String])
	assert_eq(Balance.GAME_SPEED_TITLES[Balance.GAME_SPEED_DEFAULT], "Нормальная")


func test_set_speed_snaps_to_nearest_step() -> void:
	var game := _battle({})
	for case: Array in [[0.25, 0.25], [0.5, 0.5], [1.0, 1.0], [0.3, 0.25], [0.4, 0.5], [0.8, 1.0], [3.0, 1.0], [0.0, 0.25], [-2.0, 0.25]]:
		game.set_speed(case[0])
		assert_eq(game.sim.game_speed, case[1], str(case[0]))


func test_speed_comes_from_options() -> void:
	assert_eq(_battle({"speed": 0.25}).sim.game_speed, 0.25)
	assert_eq(_battle({"speed": 0.7}).sim.game_speed, 0.5, "негодное значение — ближайшая ступень")


func test_tutorial_runs_at_normal() -> void:
	var tutorial: Node = (load("res://scenes/tutorial/Tutorial.tscn") as PackedScene).instantiate()
	SettingsService.game_speed = FAST  # выбор игрока на обучение не действует
	add_child_autofree(tutorial)
	assert_eq((tutorial.get("game") as Game).sim.game_speed, Balance.GAME_SPEEDS[Balance.GAME_SPEED_DEFAULT])


func test_hud_shows_fixed_speed_without_slider() -> void:
	var game := _battle({"speed": 1.0})
	assert_eq(game.hud.find_children("*", "Slider", true, false).size(), 0, "ползунка скорости нет")
	game.hud.refresh()
	assert_eq(game.hud.speed_label.text, "Скорость: Очень быстрая")
	game.set_speed(0.5)
	game.hud.refresh()
	assert_eq(game.hud.speed_label.text, "Скорость: Нормальная")


func test_no_speed_keys_in_battle() -> void:
	for action: StringName in [&"speed_up", &"speed_down", &"speed_reset"]:
		assert_false(InputMap.has_action(action), str(action))
	var game := _battle({"speed": 0.5})
	for key: Key in [KEY_EQUAL, KEY_MINUS, KEY_KP_ADD, KEY_KP_SUBTRACT, KEY_F]:
		var event := InputEventKey.new()
		event.physical_keycode = key
		event.keycode = key
		event.pressed = true
		game.input_controller.handle(event)
		assert_eq(game.sim.game_speed, 0.5, OS.get_keycode_string(key))
	var pause := InputEventKey.new()
	pause.physical_keycode = KEY_SPACE
	pause.keycode = KEY_SPACE
	pause.pressed = true
	game.input_controller.handle(pause)
	assert_eq(game.state, Game.State.PAUSED, "пауза осталась")


func test_campaign_next_level_keeps_speed() -> void:
	var campaign := GAME.instantiate() as Game
	add_child_autofree(campaign)
	var first := LevelIO.load_file(SaveService.CAMPAIGN_DIR.path_join(SaveService.campaign_ids[0] + ".json"))
	campaign.setup(first["level"], SceneRouter.Mode.CAMPAIGN, {"speed": 0.25})
	campaign.set_process(false)
	assert_true(campaign.next_sink.is_valid())
	campaign.next_sink.call()
	assert_eq((await _launched_options()).get("speed"), 0.25)


# --- настройки ---

func test_settings_remember_choice() -> void:
	SettingsService.game_speed = FAST
	SettingsService.save()
	SettingsService.game_speed = SLOW
	SettingsService.load_settings()
	assert_eq(SettingsService.game_speed, FAST)
	SettingsService.game_speed = 99
	assert_eq(SettingsService.game_speed, Balance.GAME_SPEEDS.size() - 1, "индекс в пределах ступеней")


# --- экраны ---

func test_random_battle_passes_speed() -> void:
	SettingsService.game_speed = FAST
	var screen := _open("res://scenes/menus/RandomBattle.tscn")
	var option: OptionButton = screen.get("speed_option")
	assert_eq(option.selected, FAST, "подставлен последний выбор")
	_choose(option, SLOW)
	assert_eq(SettingsService.game_speed, SLOW, "выбор запомнен")
	screen.call("start")
	assert_eq((await _launched_options()).get("speed"), 0.25)


func test_level_select_passes_speed() -> void:
	SettingsService.game_speed = SLOW
	var screen := _open("res://scenes/menus/LevelSelect.tscn")
	var option: OptionButton = screen.get("speed_option")
	assert_eq(option.selected, SLOW)
	_choose(option, FAST)
	assert_eq(SettingsService.game_speed, FAST)
	screen.call("on_card", SaveService.campaign_levels()[0])
	assert_eq((await _launched_options()).get("speed"), 1.0)


func test_conquest_setup_stores_speed_in_galaxy() -> void:
	SettingsService.game_speed = SLOW
	var screen := _open(ConquestService.SETUP_SCENE)
	var option: OptionButton = screen.get("speed_option")
	assert_eq(option.selected, SLOW)
	_choose(option, FAST)
	(screen.get("start_button") as Button).pressed.emit()
	assert_eq(visited, [ConquestService.GALAXY_SCENE] as Array[String])
	assert_eq(ConquestService.galaxy.speed, FAST)
	assert_eq(SettingsService.game_speed, FAST)
	# каждый бой партии — на скорости галактики, даже если в настройках уже другая
	SettingsService.game_speed = SLOW
	ConquestService.load_data()
	ConquestService.start_battle(ConquestService.galaxy.targets(1)[0])
	assert_eq((await _launched_options()).get("speed"), 1.0)


func test_old_conquest_save_plays_at_normal() -> void:
	ConquestService.new_galaxy(31, 2, PackedInt32Array(), PlayerState.Difficulty.NORMAL,
			MapGen.Specials.NONE, Visibility.Mode.AUTO)
	# сохранение до W18: поля speed нет
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CONQUEST_PATH))
	data.erase("speed")
	var file := FileAccess.open(CONQUEST_PATH, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	ConquestService.load_data()
	assert_true(ConquestService.has_save(), "старое сохранение открывается")
	assert_eq(ConquestService.galaxy.speed, Balance.GAME_SPEED_DEFAULT)
	ConquestService.start_battle(ConquestService.galaxy.targets(1)[0])
	assert_eq((await _launched_options()).get("speed"), 0.5)


func test_net_lobby_host_chooses_speed() -> void:
	SettingsService.game_speed = FAST
	NetSession.player_id = "h"
	NetSession.room = {"id": "r", "name": "Комната", "hostId": "h", "members": [{"id": "h", "name": "Хост"}]}
	var lobby := _open("res://scenes/menus/net/NetLobby.tscn")
	lobby.set("choices", {2: PlayerState.Difficulty.NORMAL})
	var original := NetSession.client
	NetSession.client = autofree(SpyClient.new())
	lobby.call("update_map")
	var option: OptionButton = lobby.get("speed_option")
	assert_eq(option.selected, FAST)
	assert_true(option.is_visible_in_tree(), "хост видит выбор скорости")
	_choose(option, SLOW)
	lobby.call("start")
	var options := await _launched_options()
	NetSession.client = original
	NetSession.close()
	assert_eq(options.get("speed"), 0.25)
	assert_eq(SettingsService.game_speed, SLOW)


func test_net_host_without_choice_gets_normal() -> void:
	NetSession.player_id = "h"
	var original := NetSession.client
	NetSession.client = autofree(SpyClient.new())
	var slots: Array[Dictionary] = [{"p": 1, "member": "h", "difficulty": -1}, {"p": 2, "member": "", "difficulty": 1}]
	NetSession.start_match(LevelIO.load_file(DUEL)["level"], slots)
	var options := await _launched_options()
	NetSession.client = original
	NetSession.close()
	assert_eq(options.get("speed"), 0.5)
