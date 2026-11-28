extends MenuScreen
## Меню «Завоевания»: продолжить сохранённую партию или начать новую галактику.

var continue_button: Button
var new_button: Button
## Переход по пути сцены; тесты подменяют.
var navigate: Callable = SceneRouter.goto_scene


func _init() -> void:
	super()
	title = "Завоевание"


func build() -> void:
	var column := panel_column(520.0)
	var hint := Label.new()
	hint.text = "%d созвездий.\nКаждый ход — битва за одно из них." % Balance.CONQUEST_CONSTELLATIONS
	hint.theme_type_variation = &"MutedLabel"
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(hint)
	var saved := ConquestService.has_save()
	continue_button = button(column, "Продолжить",
			func() -> void: navigate.call(ConquestService.GALAXY_SCENE), saved)
	continue_button.custom_minimum_size.y = 76.0
	continue_button.disabled = not saved
	if saved:
		var galaxy := ConquestService.galaxy
		continue_button.text += "\nРаунд %d · созвездий: %d" % [galaxy.round, galaxy.owned_by(1).size()]
	else:
		continue_button.text += "\nсохранённой галактики нет"
	new_button = button(column, "Новая галактика", func() -> void:
		if not ConquestService.has_save():
			navigate.call(ConquestService.SETUP_SCENE)
			return
		var dialog := ModalDialog.new("Текущая галактика будет удалена.", "Создать новую")
		# старый файл перезапишет new_galaxy: «Назад» на настройках партию не теряет
		dialog.confirmed.connect(func() -> void: navigate.call(ConquestService.SETUP_SCENE))
		add_child(dialog), not saved)
	(continue_button if saved else new_button).grab_focus()
