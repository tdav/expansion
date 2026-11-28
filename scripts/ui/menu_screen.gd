class_name MenuScreen extends Control
## Каркас экрана меню: фон, заголовок, тело и нижний ряд кнопок, прижатый вправо.
## Наследник заполняет title в _init() и содержимое в build(). Primary-кнопку добавлять
## в footer последней — тогда она крайняя справа, «Назад» слева от неё.
## Экран работает и как сцена, и как окно поверх игры (add_child из паузы): тогда «Назад» закрывает его.

const FADE_TIME := 0.2  # с, проявление экранов и окон

## Игра открыта в браузере; тесты подменяют, чтобы проверить веб-ветку на настольном Godot.
static var web: bool = OS.has_feature("web")

var title: String = ""
## Создаются в _ready: главное меню каркас не использует.
var body: VBoxContainer
var footer: HBoxContainer


func _init() -> void:
	theme = UiTheme.build()
	process_mode = Node.PROCESS_MODE_ALWAYS


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	if is_overlay():
		var dim := ColorRect.new()
		dim.color = Color(UiTheme.BACKGROUND, 0.96)
		dim.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(dim)
	else:
		add_child(Background.new())
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	margin.add_child(column)
	var heading := Label.new()
	heading.text = title
	heading.theme_type_variation = &"TitleLabel"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	body = VBoxContainer.new()
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 12)
	column.add_child(body)
	footer = HBoxContainer.new()
	footer.alignment = BoxContainer.ALIGNMENT_END
	footer.add_theme_constant_override("separation", 16)
	column.add_child(footer)
	button(footer, "Назад", back).grab_focus()
	build()
	# Появление экрана: проявляется только содержимое, фон не мигает
	margin.modulate.a = 0.0
	create_tween().tween_property(margin, "modulate:a", 1.0, FADE_TIME)


## Содержимое экрана; переопределяется наследником.
func build() -> void:
	pass


func is_overlay() -> bool:
	return is_inside_tree() and get_tree().current_scene != null and get_tree().current_scene != self


func back() -> void:
	if is_overlay():
		queue_free()
	else:
		SceneRouter.goto_menu()


## Кнопка со звуком клика.
func button(parent: Node, text: String, action: Callable, primary: bool = false) -> Button:
	var result := Button.new()
	result.text = text
	result.custom_minimum_size = Vector2(180.0, 52.0)
	if primary:
		result.theme_type_variation = &"PrimaryButton"
	result.pressed.connect(func() -> void:
		Events.ui_click.emit()
		action.call())
	parent.add_child(result)
	return result


## Колонка по центру тела экрана внутри панели, с прокруткой на случай крупного масштаба.
func panel_column(width: float) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	body.add_child(scroll)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	panel.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	panel.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	scroll.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 12)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	margin.add_child(column)
	return column


## Строка «подпись — элемент» в сетке из двух колонок.
func field(grid: GridContainer, text: String, control: Control) -> void:
	var label := Label.new()
	label.text = text
	grid.add_child(label)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	grid.add_child(control)


## Список «Скорость» со ступенями Balance.GAME_SPEEDS: подставляет последний выбор и сразу его запоминает.
## Значение для options боя — Balance.GAME_SPEEDS[option.selected].
func speed_choice() -> OptionButton:
	var option := OptionButton.new()
	for item: String in Balance.GAME_SPEED_TITLES:
		option.add_item(item)
	option.select(SettingsService.game_speed)
	option.tooltip_text = "Темп боя; во время боя не меняется"
	option.item_selected.connect(func(index: int) -> void:
		SettingsService.game_speed = index
		SettingsService.save())
	return option


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		back()
