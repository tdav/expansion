extends MenuScreen
## «Случайная битва»: параметры генератора, предпросмотр карты, запуск боя.

const DIFFICULTY_TITLES: Array[String] = ["Лёгкая", "Средняя", "Сложная"]
const MAX_SEED := 999999

var preview: MapPreview = MapPreview.new()
var stars_box: SpinBox = SpinBox.new()
var players_box: SpinBox = SpinBox.new()
var seed_box: SpinBox = SpinBox.new()
var difficulty_option: OptionButton = OptionButton.new()
var size_option: OptionButton = OptionButton.new()
var special_option: OptionButton = OptionButton.new()
var fog_option: OptionButton = OptionButton.new()
var status_label: Label = Label.new()


func _init() -> void:
	super()
	title = "Случайная битва"


func build() -> void:
	var row := HBoxContainer.new()
	row.size_flags_vertical = Control.SIZE_EXPAND_FILL
	row.add_theme_constant_override("separation", 24)
	body.add_child(row)
	# Окно MapGen позволяет править карту мышью, здесь — только просмотр.
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(preview)

	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = 400.0
	panel.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	column.add_child(grid)

	players_box.value_changed.connect(func(value: float) -> void:
		stars_box.set_value_no_signal(Balance.DEFAULT_STARS[int(value)])
		size_option.select(Balance.DEFAULT_MAP_SIZE[int(value)]))
	# звёздам, которым тесно на выбранной карте, подбирается карта побольше
	stars_box.value_changed.connect(func(value: float) -> void:
		size_option.select(maxi(Balance.DEFAULT_MAP_SIZE[int(players_box.value)], MapGen.size_for(int(value)))))
	# [поле, подпись, минимум, максимум, значение]
	for spec: Array in [[stars_box, "Звёзд", 8, Balance.MAX_STARS, 20], [players_box, "Игроков", 2, Balance.MAX_PLAYERS, 2],
			[seed_box, "Seed", 0, MAX_SEED, randi() % (MAX_SEED + 1)]]:
		var box: SpinBox = spec[0]
		box.min_value = spec[2]
		box.max_value = spec[3]
		box.value = spec[4]
		box.value_changed.connect(generate.unbind(1))
		field(grid, spec[1], box)
	# [список, подпись, пункты, выбранный]
	for spec: Array in [[difficulty_option, "Сложность ИИ", DIFFICULTY_TITLES, PlayerState.Difficulty.NORMAL],
			[size_option, "Размер карты", MapGen.SIZE_TITLES, 1],
			[special_option, "Особые звёзды", MapGen.SPECIAL_TITLES, MapGen.Specials.NONE]]:
		var option: OptionButton = spec[0]
		for item: String in spec[2]:
			option.add_item(item)
		option.select(spec[3])
		option.item_selected.connect(generate.unbind(1))
		field(grid, spec[1], option)
	for item: String in Visibility.TITLES:
		fog_option.add_item(item)
	fog_option.tooltip_text = "Авто — туман на картах больше %d звёзд" % Balance.FOG_MIN_STARS
	field(grid, "Туман войны", fog_option)

	button(column, "NEW — новая карта", func() -> void:
		# value_changed сам перегенерирует карту
		seed_box.value = (int(seed_box.value) + randi_range(1, MAX_SEED)) % (MAX_SEED + 1))
	var hint := Label.new()
	hint.text = "Вы играете голубыми, остальные — ИИ."
	hint.theme_type_variation = &"MutedLabel"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)
	status_label.theme_type_variation = &"MutedLabel"
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status_label)

	button(footer, "Начать бой", start, true).grab_focus()
	generate()


func generate() -> void:
	var params := MapGen.Params.new()
	params.seed = int(seed_box.value)
	params.star_count = int(stars_box.value)
	params.player_count = int(players_box.value)
	params.difficulty = difficulty_option.selected as PlayerState.Difficulty
	params.map_size = MapGen.SIZES[size_option.selected]
	params.special_stars = special_option.selected
	preview.level = MapGen.generate(params)
	var placed := preview.level.stars.size()
	status_label.text = "" if placed == params.star_count \
			else "На карту поместилось %d звёзд из %d." % [placed, params.star_count]


func start() -> void:
	SceneRouter.goto_game(preview.level, SceneRouter.Mode.RANDOM, {"fog": fog_option.selected})
