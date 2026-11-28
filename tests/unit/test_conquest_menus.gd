extends GutTest
## Меню «Завоевания»: главное меню, меню режима, настройки новой галактики, итог партии.
## Настоящий user://conquest.json не трогаем; переходы перехватываются — экрана галактики здесь может не быть.

const PATH := "user://test_conquest_menus.json"

var visited: Array[String] = []
var real_path: String


func before_all() -> void:
	real_path = ConquestService.path


func before_each() -> void:
	visited.clear()
	DirAccess.remove_absolute(PATH)
	ConquestService.path = PATH
	ConquestService.load_data()


func after_all() -> void:
	DirAccess.remove_absolute(PATH)
	ConquestService.path = real_path
	ConquestService.load_data()


func open(scene: String) -> Control:
	var screen: Control = (load(scene) as PackedScene).instantiate()
	if "navigate" in screen:
		screen.set("navigate", func(path: String) -> void: visited.append(path))
	add_child_autofree(screen)
	return screen


func captions(root: Node) -> Array[String]:
	var result: Array[String] = []
	for item: Node in root.find_children("*", "Button", true, false):
		if not item is OptionButton:
			result.append((item as Button).text)
	return result


func new_galaxy() -> void:
	ConquestService.new_galaxy(31, 2, PackedInt32Array(), PlayerState.Difficulty.NORMAL,
			MapGen.Specials.NONE, Visibility.Mode.AUTO)


func test_main_menu_has_conquest_after_campaign() -> void:
	var texts := captions(open(SceneRouter.MENU_SCENE))
	assert_eq(texts.find("Завоевание"), texts.find("Кампания") + 1)


func test_continue_disabled_without_save() -> void:
	var menu := open(ConquestService.MENU_SCENE)
	var continue_button: Button = menu.get("continue_button")
	assert_true(continue_button.disabled)
	(menu.get("new_button") as Button).pressed.emit()
	assert_eq(visited, [ConquestService.SETUP_SCENE] as Array[String], "без сохранения — сразу к настройкам")


func test_broken_save_disables_continue() -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("{обрыв")
	file.close()
	ConquestService.load_data()
	assert_true((open(ConquestService.MENU_SCENE).get("continue_button") as Button).disabled)


func test_continue_shows_round_and_goes_to_galaxy() -> void:
	new_galaxy()
	var continue_button: Button = open(ConquestService.MENU_SCENE).get("continue_button")
	assert_false(continue_button.disabled)
	assert_string_contains(continue_button.text, "Раунд 1 · созвездий: 1")
	continue_button.pressed.emit()
	assert_eq(visited, [ConquestService.GALAXY_SCENE] as Array[String])


func test_new_galaxy_asks_confirmation_with_save() -> void:
	new_galaxy()
	var menu := open(ConquestService.MENU_SCENE)
	(menu.get("new_button") as Button).pressed.emit()
	assert_eq(visited.size(), 0, "до подтверждения никуда не уходим")
	var dialogs := menu.find_children("*", "ModalDialog", false, false)
	assert_eq(dialogs.size(), 1)
	assert_eq(captions(dialogs[0]), ["Отмена", "Создать новую"] as Array[String])
	(dialogs[0] as ModalDialog).confirmed.emit()
	assert_eq(visited, [ConquestService.SETUP_SCENE] as Array[String])
	assert_true(ConquestService.has_save(), "старая партия цела, пока не создана новая")


func test_setup_defaults() -> void:
	var setup := open(ConquestService.SETUP_SCENE)
	assert_eq(int((setup.get("players_box") as SpinBox).value), 4)
	assert_eq((setup.get("difficulty_option") as OptionButton).selected, PlayerState.Difficulty.NORMAL)
	assert_eq(setup.call("teams"), PackedInt32Array())


func test_setup_creates_galaxy_with_chosen_members_and_teams() -> void:
	var setup := open(ConquestService.SETUP_SCENE)
	(setup.get("players_box") as SpinBox).value = 4
	(setup.get("seed_box") as SpinBox).value = 77
	(setup.get("difficulty_option") as OptionButton).select(PlayerState.Difficulty.HARD)
	(setup.get("special_option") as OptionButton).select(MapGen.Specials.MANY)
	(setup.get("fog_option") as OptionButton).select(Visibility.Mode.ON)
	var team_option: OptionButton = setup.get("team_option")
	team_option.select(1)
	team_option.item_selected.emit(1)
	((setup.get("team_grid") as GridContainer).get_child(1) as Button).pressed.emit()
	(setup.get("start_button") as Button).pressed.emit()
	assert_eq(visited, [ConquestService.GALAXY_SCENE] as Array[String])
	var galaxy := ConquestService.galaxy
	assert_not_null(galaxy)
	assert_true(FileAccess.file_exists(PATH))
	assert_eq(galaxy.seed, 77)
	assert_eq(galaxy.difficulty, PlayerState.Difficulty.HARD)
	assert_eq(galaxy.special_stars, MapGen.Specials.MANY)
	assert_eq(galaxy.fog, Visibility.Mode.ON)
	assert_eq(galaxy.members.map(func(m: Galaxy.Member) -> int: return m.team), [1, 2, 2, 2])


func test_setup_blocks_invalid_teams() -> void:
	var setup := open(ConquestService.SETUP_SCENE)
	(setup.get("players_box") as SpinBox).value = 2
	var team_option: OptionButton = setup.get("team_option")
	team_option.select(1)
	team_option.item_selected.emit(1)
	var start: Button = setup.get("start_button")
	var second := (setup.get("team_grid") as GridContainer).get_child(1) as Button
	assert_false(start.disabled)
	second.pressed.emit()  # оба в первой команде
	assert_true(start.disabled)
	assert_ne(start.tooltip_text, "")
	second.pressed.emit()
	assert_false(start.disabled)
	assert_null(ConquestService.galaxy, "без нажатия «Создать галактику» партии нет")


func test_result_titles_stats_and_cleanup() -> void:
	for won: bool in [true, false]:
		new_galaxy()
		var galaxy := ConquestService.galaxy
		galaxy.constellations[galaxy.owned_by(2 if won else 1)[0] - 1].owner = 0
		galaxy.round = 12
		galaxy.battles = 23
		var screen := open(ConquestService.RESULT_SCENE)
		assert_eq(screen.get("title"), "Галактика завоёвана" if won else "Галактика потеряна")
		await wait_seconds(1.3)  # цифры отсчитываются от нуля
		var texts: Array = screen.find_children("*", "Label", true, false).map(
				func(label: Node) -> String: return (label as Label).text)
		for expected: String in ["Раундов", "12", "Боёв", "23", "Ваших созвездий", "1" if won else "0"]:
			assert_has(texts, expected)
		assert_eq(captions(screen), ["В меню", "Новая галактика"] as Array[String], "основная кнопка справа")
		remove_child(screen)
		assert_null(ConquestService.galaxy, "по выходе партия забыта")


func test_result_new_galaxy_goes_to_setup() -> void:
	new_galaxy()
	var screen := open(ConquestService.RESULT_SCENE)
	var buttons := screen.find_children("*", "Button", true, false)
	(buttons.back() as Button).pressed.emit()
	assert_eq(visited, [ConquestService.SETUP_SCENE] as Array[String])
