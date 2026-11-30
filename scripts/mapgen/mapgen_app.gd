class_name MapGenApp extends Control
## Окно MapGen: слева предпросмотр, справа параметры генерации, файл и сведения об уровне.

const PANEL_WIDTH := 380
const SIZE_MENU_NAMES: Array[String] = ["S", "M", "L", "XL"]
const DIFFICULTY_TITLES: Array[String] = ["Лёгкая", "Средняя", "Сложная"]
const MAX_GARRISON := 9999
const MENU_GARRISON := 0
const MENU_DELETE := 1
# По порядку StarState.Kind: id пункта меню = тип
const KIND_TITLES: Array[String] = ["Обычная", "Пульсар", "Телепорт — выбрать пару…", "Ловушка", "Блокиратор"]

var preview: MapPreview = MapPreview.new()
var seed_box: SpinBox
var random_seed_check: CheckBox = CheckBox.new()
var stars_box: SpinBox
var players_box: SpinBox
var clusters_box: SpinBox
var humans_box: SpinBox
var width_box: SpinBox
var height_box: SpinBox
var density_slider: HSlider = HSlider.new()
var difficulty_option: OptionButton = OptionButton.new()
var special_option: OptionButton = OptionButton.new()
var fairness_label: Label = Label.new()
var status_label: Label = Label.new()
var open_dialog: FileDialog
var save_dialog: FileDialog
var star_menu: PopupMenu = PopupMenu.new()
var size_menu: PopupMenu = PopupMenu.new()
var owner_menu: PopupMenu = PopupMenu.new()
var kind_menu: PopupMenu = PopupMenu.new()
var garrison_popup: PopupPanel = PopupPanel.new()
var garrison_box: SpinBox = SpinBox.new()
var menu_star_id: int = -1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var row := HBoxContainer.new()
	row.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(row)
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	preview.level_changed.connect(refresh_info)
	preview.star_menu_requested.connect(show_star_menu)
	row.add_child(preview)

	var margin := MarginContainer.new()
	margin.custom_minimum_size.x = PANEL_WIDTH
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	row.add_child(margin)
	var panel := VBoxContainer.new()
	panel.add_theme_constant_override("separation", 8)
	margin.add_child(panel)

	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("v_separation", 8)
	panel.add_child(grid)
	seed_box = _spin(grid, "Номер карты", 0, 999999999, 1)
	# подсказку показывает тот элемент, над которым курсор, — это вложенное поле ввода
	seed_box.tooltip_text = "Одинаковый номер и настройки дают одинаковую карту"
	seed_box.get_line_edit().tooltip_text = seed_box.tooltip_text
	stars_box = _spin(grid, "Звёзд", 4, Balance.MAX_STARS, 20)
	clusters_box = _spin(grid, "Кластеров", 0, Balance.CLUSTER_MAX, 0)
	players_box = _spin(grid, "Игроков", 2, Balance.MAX_PLAYERS, 2)
	humans_box = _spin(grid, "Из них людей", 0, Balance.MAX_PLAYERS, 1)
	width_box = _spin(grid, "Ширина карты", 800, 7680, 1920)
	height_box = _spin(grid, "Высота карты", 600, 4320, 1080)
	players_box.value_changed.connect(func(value: float) -> void:
		var map_size := MapGen.SIZES[Balance.DEFAULT_MAP_SIZE[int(value)]]
		stars_box.value = Balance.DEFAULT_STARS[int(value)]
		width_box.value = map_size.x
		height_box.value = map_size.y)
	stars_box.value_changed.connect(func(value: float) -> void:
		# по правилу для этого числа звёзд; после можно поправить руками
		clusters_box.value = Balance.cluster_count(int(value))
		var map_size := MapGen.SIZES[maxi(Balance.DEFAULT_MAP_SIZE[int(players_box.value)], MapGen.size_for(int(value)))]
		width_box.value = map_size.x
		height_box.value = map_size.y)
	density_slider.max_value = 1.0
	density_slider.step = 0.05
	density_slider.value = 0.5
	_row(grid, "Плотность рёбер", density_slider)
	for title: String in DIFFICULTY_TITLES:
		difficulty_option.add_item(title)
	difficulty_option.select(PlayerState.Difficulty.NORMAL)
	_row(grid, "Сложность ИИ", difficulty_option)
	for title: String in MapGen.SPECIAL_TITLES:
		special_option.add_item(title)
	special_option.select(MapGen.Specials.NONE)
	_row(grid, "Особые звёзды", special_option)

	random_seed_check.text = "Новой карте — новый номер"
	random_seed_check.button_pressed = true
	panel.add_child(random_seed_check)
	_button(panel, "Новая карта", on_new_pressed)
	_button(panel, "Открыть", func() -> void: open_dialog.popup_centered_ratio(0.6))
	_button(panel, "Сохранить как…", func() -> void: save_dialog.popup_centered_ratio(0.6))
	panel.add_child(HSeparator.new())
	panel.add_child(fairness_label)
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	panel.add_child(status_label)
	var hint := Label.new()
	hint.text = "Тащить — переместить звезду\nПКМ — тип, размер, владелец, гарнизон, удалить\nShift+клик по двум звёздам — ребро"
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.modulate.a = 0.6
	hint.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_END
	panel.add_child(hint)

	open_dialog = _file_dialog(FileDialog.FILE_MODE_OPEN_FILE, open_level)
	save_dialog = _file_dialog(FileDialog.FILE_MODE_SAVE_FILE, save_level)
	_build_star_menu()
	generate()


func on_new_pressed() -> void:
	if random_seed_check.button_pressed:
		seed_box.value = randi() % 1000000
	generate()


func generate() -> void:
	var p := MapGen.Params.new()
	p.seed = int(seed_box.value)
	p.star_count = int(stars_box.value)
	p.player_count = int(players_box.value)
	p.cluster_count = int(clusters_box.value)
	p.human_players = int(humans_box.value)
	p.map_size = Vector2i(int(width_box.value), int(height_box.value))
	p.lane_density = density_slider.value
	p.difficulty = difficulty_option.selected as PlayerState.Difficulty
	p.special_stars = special_option.selected
	preview.level = MapGen.generate(p)
	var placed := preview.level.stars.size()
	refresh_info()
	if placed < p.star_count:
		status_label.text = "На карту поместилось только %d звёзд из %d." % [placed, p.star_count]
	elif preview.level.clusters.size() < p.cluster_count:
		status_label.text = "Удалось поставить только %d кластеров из %d." % [preview.level.clusters.size(), p.cluster_count]


## Пересчитывает честность и показывает ошибки LevelIO для текущего уровня.
func refresh_info() -> void:
	var value := MapGen.fairness(preview.level)
	fairness_label.text = "Разница ценности стартов: %.1f %% (норма ≤ 10 %%)" % (value * 100.0)
	fairness_label.modulate = Color("#ef5350") if value > MapGen.FAIRNESS_TARGET else Color.WHITE
	var result := LevelIO.parse(LevelIO.to_json(preview.level))
	_show_result("Уровень корректен: звёзд %d, рёбер %d." % [preview.level.stars.size(), preview.level.lanes.size()],
		result["errors"])


## Битый файл не заменяет текущий уровень: показываются ошибки LevelIO.
func open_level(path: String) -> void:
	var result := LevelIO.load_file(path)
	if not result["ok"]:
		_show_result("", result["errors"])
		return
	preview.level = result["level"]
	seed_box.value = preview.level.seed
	stars_box.value = preview.level.stars.size()
	players_box.set_value_no_signal(preview.level.players.size())
	clusters_box.value = preview.level.clusters.size()
	width_box.value = preview.level.size.x
	height_box.value = preview.level.size.y
	refresh_info()
	status_label.text = "Открыт %s" % path.get_file()


func save_level(path: String) -> void:
	var errors: PackedStringArray = LevelIO.parse(LevelIO.to_json(preview.level))["errors"]
	if errors.is_empty():
		var error := LevelIO.save_file(preview.level, path)
		if error != OK:
			errors.append("не удалось сохранить %s: %s" % [path, error_string(error)])
	_show_result("Сохранено в %s" % path.get_file(), errors)


func show_star_menu(star_id: int) -> void:
	menu_star_id = star_id
	var star := preview.star_by_id(star_id)
	for i: int in size_menu.item_count:
		size_menu.set_item_checked(i, i == star.size)
	owner_menu.clear()
	owner_menu.add_radio_check_item("Нейтрал", 0)
	for player: PlayerState in preview.level.players:
		owner_menu.add_radio_check_item("Игрок %d" % player.id, player.id)
	owner_menu.set_item_checked(owner_menu.get_item_index(star.owner), true)
	for i: int in kind_menu.item_count:
		kind_menu.set_item_checked(i, i == star.kind)
	# Подокна встроены в главное окно, поэтому позиция — в координатах вьюпорта
	star_menu.position = Vector2i(get_global_mouse_position())
	star_menu.reset_size()
	star_menu.popup()


func set_star_size(star_size: int) -> void:
	preview.star_by_id(menu_star_id).size = star_size as StarState.Size
	preview.changed()


func set_star_owner(player_id: int) -> void:
	preview.star_by_id(menu_star_id).owner = player_id
	preview.changed()


## Телепорту нужна пара, поэтому он применяется только после клика по второй звезде.
func set_star_kind(kind: int) -> void:
	if kind != StarState.Kind.TELEPORT:
		preview.set_kind(menu_star_id, kind as StarState.Kind)
		return
	preview.pick_pair(menu_star_id)
	_show_result("Щёлкните по второй звезде пары (мимо звёзд — отмена).", PackedStringArray())


func set_star_garrison(ships: float) -> void:
	preview.star_by_id(menu_star_id).ships = ships
	preview.changed()


func _build_star_menu() -> void:
	for i: int in SIZE_MENU_NAMES.size():
		size_menu.add_radio_check_item(SIZE_MENU_NAMES[i], i)
	size_menu.id_pressed.connect(set_star_size)
	owner_menu.id_pressed.connect(set_star_owner)
	for i: int in KIND_TITLES.size():
		kind_menu.add_radio_check_item(KIND_TITLES[i], i)
	kind_menu.id_pressed.connect(set_star_kind)
	# id подменю задаём явно, иначе они совпадут с id обычных пунктов
	star_menu.add_submenu_node_item("Тип", kind_menu, 12)
	star_menu.add_submenu_node_item("Размер", size_menu, 10)
	star_menu.add_submenu_node_item("Владелец", owner_menu, 11)
	star_menu.add_item("Гарнизон…", MENU_GARRISON)
	star_menu.add_item("Удалить", MENU_DELETE)
	star_menu.id_pressed.connect(_on_star_menu)
	add_child(star_menu)

	var box := HBoxContainer.new()
	var label := Label.new()
	label.text = "Гарнизон"
	box.add_child(label)
	garrison_box.max_value = MAX_GARRISON
	garrison_box.value_changed.connect(set_star_garrison)
	garrison_box.get_line_edit().text_submitted.connect(func(_text: String) -> void: garrison_popup.hide.call_deferred())
	box.add_child(garrison_box)
	garrison_popup.add_child(box)
	garrison_popup.popup_hide.connect(garrison_box.apply)
	add_child(garrison_popup)


func _on_star_menu(id: int) -> void:
	if id == MENU_DELETE:
		preview.remove_star(menu_star_id)
	elif id == MENU_GARRISON:
		garrison_box.set_value_no_signal(preview.star_by_id(menu_star_id).ships)
		garrison_popup.popup(Rect2i(star_menu.position, Vector2i.ZERO))
		garrison_box.get_line_edit().grab_focus()


func _show_result(success: String, errors: PackedStringArray) -> void:
	status_label.text = success if errors.is_empty() else "Ошибки:\n• " + "\n• ".join(errors)
	status_label.modulate = Color.WHITE if errors.is_empty() else Color("#ef5350")


func _row(grid: GridContainer, title: String, control: Control) -> void:
	var label := Label.new()
	label.text = title
	grid.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)


func _spin(grid: GridContainer, title: String, low: int, high: int, value: int) -> SpinBox:
	var box := SpinBox.new()
	box.min_value = low
	box.max_value = high
	box.value = value
	_row(grid, title, box)
	return box


func _button(parent: Control, title: String, action: Callable) -> void:
	var button := Button.new()
	button.text = title
	button.pressed.connect(action)
	parent.add_child(button)


func _file_dialog(mode: FileDialog.FileMode, action: Callable) -> FileDialog:
	var dialog := FileDialog.new()
	dialog.file_mode = mode
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.use_native_dialog = true
	dialog.filters = PackedStringArray(["*.json ; Уровень JSON"])
	dialog.file_selected.connect(action)
	add_child(dialog)
	return dialog
