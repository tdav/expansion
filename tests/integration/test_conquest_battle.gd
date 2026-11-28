extends GutTest
## Бой режима «Завоевание»: итог, сдача, выход и закрытие окна.
## Настоящий user://conquest.json не трогаем: у автолоада подменяется path.

const SCENE := preload("res://scenes/game/Game.tscn")
const PATH := "user://test_conquest_battle.json"

var saved_path: String


func before_all() -> void:
	saved_path = ConquestService.path


func before_each() -> void:
	DirAccess.remove_absolute(PATH)
	ConquestService.path = PATH
	ConquestService.new_galaxy(31, 3, PackedInt32Array(), PlayerState.Difficulty.NORMAL,
			MapGen.Specials.NONE, Visibility.Mode.AUTO)


func after_all() -> void:
	DirAccess.remove_absolute(PATH)
	ConquestService.path = saved_path
	ConquestService.load_data()


## Бой по начатому нападению; defending — ходит ИИ 2 и нападает на игрока.
func _battle(defending: bool = false, fog: int = Visibility.Mode.AUTO) -> Game:
	var galaxy := ConquestService.galaxy
	if defending:
		galaxy.pass_turn()
		var own := galaxy.owned_by(1)[0]
		var near := galaxy.neighbors(own)[0]
		galaxy.constellations[near - 1].owner = 2
		assert_true(galaxy.begin_attack(own))
	else:
		assert_true(galaxy.begin_attack(galaxy.targets(1)[0]))
	ConquestService.save()
	var game: Game = SCENE.instantiate()
	add_child_autofree(game)
	game.setup(MapGen.generate(galaxy.battle_params()), SceneRouter.Mode.CONQUEST,
			{"fog": fog, "local_player_id": 1})
	game.set_process(false)
	# смену сцены и выход из игры тесты только запоминают
	game.next_sink = func() -> void: pass
	game.menu_sink = func() -> void: pass
	game.quit_sink = func() -> void: pass
	return game


func _owner(constellation_id: int) -> int:
	return ConquestService.galaxy.constellations[constellation_id - 1].owner


func _dialog(game: Game) -> ModalDialog:
	for node: Node in game.find_children("*", "Control", true, false):
		if node is ModalDialog and not node.is_queued_for_deletion():
			return node
	return null


func _buttons(root: Node) -> PackedStringArray:
	var texts: PackedStringArray = []
	for button: Button in root.find_children("*", "Button", true, false):
		if button.visible:
			texts.append(button.text)
	return texts


func _press(root: Node, text: String) -> void:
	for button: Button in root.find_children("*", "Button", true, false):
		if button.text == text:
			button.pressed.emit()
			return
	fail_test("нет кнопки «%s»" % text)


func test_result_saved_before_panel() -> void:
	var game := _battle()
	game.finish(game.local_player_id)
	assert_true(ConquestService.galaxy.pending.is_empty())
	var file: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	assert_eq(file.pending as Dictionary, {})
	assert_false(game.result_panel.visible, "панель ещё не показана, а итог уже записан")


func test_attacker_win_captures() -> void:
	var game := _battle()
	var target := int(ConquestService.galaxy.pending.target)
	game.finish(game.local_player_id)
	assert_eq(_owner(target), 1)
	assert_eq(game.result_panel.title.text, "Созвездие захвачено")
	assert_eq(_buttons(game.result_panel), PackedStringArray(["К галактике"]))


func test_surrender_on_attack_keeps_owner() -> void:
	var game := _battle()
	var target := int(ConquestService.galaxy.pending.target)
	var before := _owner(target)
	game.surrender()
	assert_eq(game.state, Game.State.DEFEAT)
	assert_eq(_owner(target), before)
	assert_eq(game.result_panel.title.text, "Атака отбита")


func test_surrender_on_defence_gives_constellation() -> void:
	var game := _battle(true)
	var target := int(ConquestService.galaxy.pending.target)
	game.surrender()
	assert_eq(_owner(target), 2)
	assert_eq(game.result_panel.title.text, "Созвездие потеряно")


func test_defence_win_keeps_constellation() -> void:
	var game := _battle(true)
	var target := int(ConquestService.galaxy.pending.target)
	game.finish(game.local_player_id)
	assert_eq(_owner(target), 1)
	assert_eq(game.result_panel.title.text, "Созвездие удержано")


func test_default_next_leads_to_galaxy() -> void:
	var game := _battle()
	game.next_sink = Callable()
	game.finish(game.local_player_id)
	assert_eq(game.next_sink.get_bound_arguments(), [ConquestService.GALAXY_SCENE])


func test_end_of_party_leads_to_result_scene() -> void:
	# у участника 3 созвездий нет, у участника 2 — только цель
	var galaxy := ConquestService.galaxy
	var enemy := galaxy.owned_by(2)[0]
	for id: int in galaxy.owned_by(3):
		galaxy.constellations[id - 1].owner = 0
	galaxy.constellations[galaxy.neighbors(enemy)[0] - 1].owner = 1
	assert_true(galaxy.begin_attack(enemy))
	var game: Game = SCENE.instantiate()
	add_child_autofree(game)
	game.setup(MapGen.generate(galaxy.battle_params()), SceneRouter.Mode.CONQUEST, {"local_player_id": 1})
	game.set_process(false)
	game.finish(game.local_player_id)
	assert_eq(game.next_sink.get_bound_arguments(), [ConquestService.RESULT_SCENE])
	assert_eq(_buttons(game.result_panel), PackedStringArray(["Итог партии"]))


func test_restart_is_blocked() -> void:
	var game := _battle()
	var restarts: Array[int] = []
	game.restart_sink = func() -> void: restarts.append(1)
	game.restart()
	assert_eq(restarts.size(), 0, "бой нельзя переиграть")


func test_pause_menu_has_surrender_and_no_restart() -> void:
	var game := _battle()
	assert_eq(_buttons(game.pause_menu), PackedStringArray(["Продолжить", "Сдаться", "В меню"]))


func test_surrender_button_needs_confirm() -> void:
	var game := _battle()
	game.set_paused(true, true)
	_press(game.pause_menu, "Сдаться")
	assert_not_null(_dialog(game))
	assert_eq(game.state, Game.State.PAUSED)
	_press(_dialog(game), "Отмена")
	await wait_process_frames(2)
	assert_eq(game.state, Game.State.PAUSED, "меню паузы остаётся")
	_press(game.pause_menu, "Сдаться")
	_press(_dialog(game), "Сдаться")
	assert_eq(game.state, Game.State.DEFEAT)


func test_menu_button_surrenders_then_leaves() -> void:
	var game := _battle()
	var left: Array[int] = []
	game.menu_sink = func() -> void: left.append(1)
	game.set_paused(true, true)
	_press(game.pause_menu, "В меню")
	assert_eq(left.size(), 0)
	_press(_dialog(game), "Сдаться")
	assert_eq(left.size(), 1)
	assert_true(ConquestService.galaxy.pending.is_empty())


func test_menu_after_party_ending_surrender_leads_to_result() -> void:
	# у игрока одно созвездие, на него нападает ИИ 2: сдача на защите кончает партию
	var galaxy := ConquestService.galaxy
	var own := galaxy.owned_by(1)
	for id: int in own.slice(1):
		galaxy.constellations[id - 1].owner = 0
	var game := _battle(true)
	var trail: Array[String] = []
	game.menu_sink = func() -> void: trail.append("меню")
	game.next_sink = func() -> void: trail.append("итог")
	game.set_paused(true, true)
	_press(game.pause_menu, "В меню")
	_press(_dialog(game), "Сдаться")
	assert_eq(galaxy.outcome(), Galaxy.Outcome.LOST)
	assert_eq(trail, ["итог"] as Array[String], "после проигрыша партии — экран «Итог партии», а не меню")


func test_menu_without_party_end_still_goes_to_menu() -> void:
	var game := _battle()
	var trail: Array[String] = []
	game.menu_sink = func() -> void: trail.append("меню")
	game.next_sink = func() -> void: trail.append("итог")
	game.to_menu()
	assert_eq(trail, ["меню"] as Array[String])


func test_result_panel_without_prepared_attack() -> void:
	# бой завоевания открыт напрямую: атаки нет, галактики нет — панель не падает
	var galaxy := ConquestService.galaxy
	ConquestService.galaxy = null
	ConquestService.last_battle = {}
	var params := MapGen.Params.new()
	params.seed = 5
	params.player_count = 2
	var game: Game = SCENE.instantiate()
	add_child_autofree(game)
	game.setup(MapGen.generate(params), SceneRouter.Mode.CONQUEST, {"local_player_id": 1})
	game.set_process(false)
	game.finish(game.local_player_id)
	assert_eq(game.result_panel.title.text, "Победа!")
	assert_eq(_buttons(game.result_panel), PackedStringArray(["К галактике"]))
	game.result_panel.open(false, 0, 1.0, 1, 0.0)
	assert_eq(game.result_panel.title.text, "Поражение")
	ConquestService.galaxy = galaxy


func test_fog_follows_option() -> void:
	assert_not_null(_battle(false, Visibility.Mode.ON).fog)
	ConquestService.galaxy.pending = {}
	assert_null(_battle(false, Visibility.Mode.OFF).fog)


func test_close_request_does_not_quit_without_confirm() -> void:
	var game := _battle()
	assert_false(get_tree().is_auto_accept_quit())
	game.notification(NOTIFICATION_WM_CLOSE_REQUEST)
	assert_true(game.is_inside_tree())
	assert_not_null(_dialog(game))
	assert_eq(game.state, Game.State.PAUSED)
	assert_false(ConquestService.galaxy.pending.is_empty(), "без согласия бой не засчитан")
	_press(_dialog(game), "Отмена")
	await wait_process_frames(2)
	assert_eq(game.state, Game.State.PLAYING, "отказ возвращает в бой")


func test_close_confirm_surrenders_and_quits() -> void:
	var game := _battle()
	var quits: Array[bool] = []
	# к моменту выхода итог уже записан
	game.quit_sink = func() -> void: quits.append(ConquestService.galaxy.pending.is_empty())
	game.notification(NOTIFICATION_WM_CLOSE_REQUEST)
	_press(_dialog(game), "Сдаться")
	assert_eq(quits, [true] as Array[bool])


func test_auto_quit_restored_after_finish_and_exit() -> void:
	var game := _battle()
	game.finish(game.local_player_id)
	assert_true(get_tree().is_auto_accept_quit())
	ConquestService.galaxy.turn = 1  # после первого боя ход ушёл к участнику 2
	var second := _battle()
	assert_false(get_tree().is_auto_accept_quit())
	remove_child(second)
	assert_true(get_tree().is_auto_accept_quit())
	add_child(second)


func test_other_modes_unchanged() -> void:
	var params := MapGen.Params.new()
	params.seed = 3
	params.player_count = 2
	for mode: SceneRouter.Mode in [SceneRouter.Mode.CAMPAIGN, SceneRouter.Mode.RANDOM,
			SceneRouter.Mode.NETWORK, SceneRouter.Mode.TUTORIAL]:
		var game: Game = SCENE.instantiate()
		add_child_autofree(game)
		game.setup(MapGen.generate(params), mode, {})
		game.set_process(false)
		assert_true(get_tree().is_auto_accept_quit(), "окно закрывается сразу, режим %d" % mode)
		assert_eq(_buttons(game.pause_menu), PackedStringArray(["Продолжить", "Заново", "В меню"]))
		game.notification(NOTIFICATION_WM_CLOSE_REQUEST)
		assert_null(_dialog(game))
		var restarts: Array[int] = []
		game.restart_sink = func() -> void: restarts.append(1)
		game.restart()
		assert_eq(restarts.size(), 1)
		# winner_id -1: SaveService в кампании не трогаем настоящим прогрессом
		if mode != SceneRouter.Mode.CAMPAIGN:
			game.finish(-1)
			assert_eq(game.result_panel.title.text, "Поражение")
			assert_eq(_buttons(game.result_panel), PackedStringArray(["Меню", "Ещё раз (R)"]))
	assert_false(ConquestService.galaxy == null)
