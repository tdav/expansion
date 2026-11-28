extends MenuScreen
## Итог партии «Завоевания»: победа или поражение и краткая статистика.
## Файл сохранения к этому моменту уже удалён; по выходе с экрана партия забывается.

## Переход по пути сцены; тесты подменяют.
var navigate: Callable = SceneRouter.goto_scene


func _init() -> void:
	super()
	var galaxy := ConquestService.galaxy
	if galaxy == null:
		title = "Итог партии"
	elif galaxy.outcome() == Galaxy.Outcome.WON:
		title = "Галактика завоёвана"
	else:
		title = "Галактика потеряна"


func build() -> void:
	(footer.get_child(0) as Button).text = "В меню"
	button(footer, "Новая галактика",
			func() -> void: navigate.call(ConquestService.SETUP_SCENE), true).grab_focus()
	var galaxy := ConquestService.galaxy
	if galaxy == null:
		return
	var column := panel_column(460.0)
	var summary := Label.new()
	summary.text = "У противников не осталось ни одного созвездия." if galaxy.outcome() == Galaxy.Outcome.WON \
			else "У вашей стороны не осталось ни одного созвездия."
	summary.theme_type_variation = &"MutedLabel"
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(summary)
	column.add_theme_constant_override("separation", 24)  # воздух между пояснением и цифрами
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("v_separation", 12)
	column.add_child(grid)
	for row: Array in [["Раундов", galaxy.round], ["Боёв", galaxy.battles],
			["Ваших созвездий", galaxy.owned_by(1).size()]]:
		var value := Label.new()
		value.text = str(row[1])
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.add_theme_color_override("font_color", Color(PlayerState.DEFAULT_COLORS[0]))
		field(grid, row[0], value)


func back() -> void:
	navigate.call(SceneRouter.MENU_SCENE)


func _exit_tree() -> void:
	ConquestService.galaxy = null
