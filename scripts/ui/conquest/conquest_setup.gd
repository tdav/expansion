extends MenuScreen
## Настройки новой галактики: параметры «Случайной битвы» без звёзд, размера карты и превью.

const RandomBattle := preload("res://scripts/ui/random_battle.gd")
const DEFAULT_MEMBERS := 4

var players_box: SpinBox = SpinBox.new()
var seed_box: SpinBox = SpinBox.new()
var difficulty_option: OptionButton = OptionButton.new()
var speed_option: OptionButton = speed_choice()
var special_option: OptionButton = OptionButton.new()
var fog_option: OptionButton = OptionButton.new()
var team_option: OptionButton = OptionButton.new()
var team_grid: GridContainer = GridContainer.new()
var team_choices: Dictionary = {}  # id участника -> команда; без записи — по умолчанию
var start_button: Button
var status_label: Label = Label.new()
## Переход по пути сцены; тесты подменяют.
var navigate: Callable = SceneRouter.goto_scene


func _init() -> void:
	super()
	title = "Новая галактика"


func build() -> void:
	var column := panel_column(520.0)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 8)
	column.add_child(grid)
	# [поле, подпись, минимум, максимум, значение]
	for spec: Array in [[players_box, "Игроков", 2, Balance.MAX_PLAYERS, DEFAULT_MEMBERS],
			[seed_box, "Зерно карты", 0, RandomBattle.MAX_SEED, randi() % (RandomBattle.MAX_SEED + 1)]]:
		var box: SpinBox = spec[0]
		box.min_value = spec[2]
		box.max_value = spec[3]
		box.value = spec[4]
		field(grid, spec[1], box)
	players_box.value_changed.connect(refresh.unbind(1))
	# [список, подпись, пункты, выбранный]
	for spec: Array in [[difficulty_option, "Сложность ИИ", RandomBattle.DIFFICULTY_TITLES, PlayerState.Difficulty.NORMAL],
			[special_option, "Особые звёзды", MapGen.SPECIAL_TITLES, MapGen.Specials.NONE],
			[fog_option, "Туман войны", Visibility.TITLES, Visibility.Mode.AUTO],
			[team_option, "Команды", PlayerState.TEAM_MODE_TITLES, 0]]:
		var option: OptionButton = spec[0]
		for item: String in spec[2]:
			option.add_item(item)
		option.select(spec[3])
		field(grid, spec[1], option)
		if option == difficulty_option:
			field(grid, "Скорость", speed_option)
	fog_option.tooltip_text = "Авто — туман на картах больше %d звёзд" % Balance.FOG_MIN_STARS
	team_option.item_selected.connect(refresh.unbind(1))
	# кнопка на участника: нажатие переводит его в другую команду
	team_grid.columns = 3
	column.add_child(team_grid)
	for id: int in range(1, Balance.MAX_PLAYERS + 1):
		var switch := button(team_grid, "", func() -> void:
			team_choices[id] = 3 - teams()[id - 1]
			refresh())
		switch.custom_minimum_size = Vector2(0.0, 40.0)
		switch.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		switch.add_theme_color_override("font_color", Color(PlayerState.DEFAULT_COLORS[id - 1]))
		switch.tooltip_text = "Сменить команду игрока %d" % id

	button(column, "Случайное зерно", func() -> void:
		seed_box.value = (int(seed_box.value) + randi_range(1, RandomBattle.MAX_SEED)) % (RandomBattle.MAX_SEED + 1))
	status_label.theme_type_variation = &"MutedLabel"
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status_label)

	start_button = button(footer, "Создать галактику", func() -> void:
		ConquestService.new_galaxy(int(seed_box.value), int(players_box.value), teams(),
				difficulty_option.selected as PlayerState.Difficulty, special_option.selected, fog_option.selected,
				speed_option.selected)
		navigate.call(ConquestService.GALAXY_SCENE), true)
	start_button.grab_focus()
	refresh()


## Команды участников по порядку id; пусто — партия без команд.
func teams() -> PackedInt32Array:
	var result := PackedInt32Array()
	var count := int(players_box.value)
	if team_option.selected == 1:
		for i: int in count:
			result.append(int(team_choices.get(i + 1, PlayerState.default_team(i, count))))
	return result


## Подписи переключателей команд, подсказка под ними и доступность «Создать галактику».
func refresh() -> void:
	var chosen := teams()
	# переключатели команд проявляются, а не выскакивают
	if not team_grid.visible or chosen.is_empty():
		team_grid.modulate.a = 0.0
		if not chosen.is_empty():
			create_tween().tween_property(team_grid, "modulate:a", 1.0, FADE_TIME)
	team_grid.visible = not chosen.is_empty()
	for i: int in team_grid.get_child_count():
		var switch := team_grid.get_child(i) as Button
		switch.visible = i < chosen.size()
		if switch.visible:
			switch.text = "%s: К%d" % ["Вы" if i == 0 else "ИИ %d" % (i + 1), chosen[i]]
	start_button.disabled = not PlayerState.teams_valid(Array(chosen))
	start_button.tooltip_text = "В каждой команде нужен хотя бы один игрок." if start_button.disabled else ""
	status_label.text = start_button.tooltip_text if start_button.disabled else "Вы играете голубыми, остальные — ИИ."


## «Назад» — в меню завоевания, а не в главное.
func back() -> void:
	navigate.call(ConquestService.MENU_SCENE)
