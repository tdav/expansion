extends MenuScreen
## Выбор уровня кампании: сетка 6×5, звёзды, замки, пропуски.

const COLUMNS := 6
const PAGE := 30

var content: VBoxContainer = VBoxContainer.new()
var speed_option: OptionButton = speed_choice()  # одна скорость на всю кампанию


func _init() -> void:
	super()
	title = "Кампания"


func build() -> void:
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 20)
	body.add_child(content)
	# вне content: refresh пересобирает сетку, а выбор скорости остаётся
	var speed_row := HBoxContainer.new()
	speed_row.alignment = BoxContainer.ALIGNMENT_CENTER
	speed_row.add_theme_constant_override("separation", 16)
	body.add_child(speed_row)
	var speed_label := Label.new()
	speed_label.text = "Скорость"
	speed_row.add_child(speed_label)
	speed_option.custom_minimum_size.x = 240.0
	speed_row.add_child(speed_option)
	refresh()


func refresh() -> void:
	for child: Node in content.get_children():
		child.queue_free()
	var levels := SaveService.campaign_levels()
	if levels.is_empty():
		var empty := Label.new()
		empty.text = "Уровней пока нет"
		empty.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		content.add_child(empty)
		return
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	grid.add_theme_constant_override("h_separation", 14)
	grid.add_theme_constant_override("v_separation", 14)
	content.add_child(grid)
	# ponytail: одна страница на 30 уровней; вкладки галактик — когда уровней станет больше
	for i: int in mini(levels.size(), PAGE):
		var level := levels[i]
		var unlocked := SaveService.is_unlocked(level.id)
		var stars: int = SaveService.level_result(level.id)["stars"]
		# Закрытую карточку можно нажать, только если на неё можно потратить пропуск.
		var skippable := not unlocked and SaveService.skips() > 0 and i > 0 \
				and SaveService.is_unlocked(levels[i - 1].id)
		var caption := "★".repeat(stars) + "☆".repeat(3 - stars) if unlocked \
				else ("за пропуск" if skippable else "закрыт")
		var card := button(grid, "%d\n%s" % [i + 1, caption], on_card.bind(level))
		card.custom_minimum_size = Vector2(150.0, 92.0)
		card.tooltip_text = level.name
		card.disabled = not unlocked and not skippable
	var skips := Label.new()
	skips.text = "★ %d     Пропусков: %d" % [SaveService.total_stars(), SaveService.skips()]
	skips.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	content.add_child(skips)


func on_card(level: LevelData) -> void:
	if SaveService.is_unlocked(level.id):
		SceneRouter.goto_game(level, SceneRouter.Mode.CAMPAIGN, {"speed": Balance.GAME_SPEEDS[speed_option.selected]})
		return
	var dialog := ModalDialog.new("Открыть уровень «%s» за один пропуск?" % level.name, "Открыть")
	dialog.confirmed.connect(func() -> void:
		SaveService.use_skip(level.id)
		refresh())
	add_child(dialog)
