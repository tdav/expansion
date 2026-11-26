extends MenuScreen
## Стили звёзд игрока: карточки с живым образцом; открываются по сумме ★ кампании.

const TITLES := preload("res://scripts/ui/settings_menu.gd").SKIN_TITLES
const PREVIEW := Vector2(190.0, 170.0)

var content: VBoxContainer = VBoxContainer.new()


func _init() -> void:
	super()
	title = "Скины"


func build() -> void:
	content.size_flags_vertical = Control.SIZE_EXPAND_FILL
	content.alignment = BoxContainer.ALIGNMENT_CENTER
	content.add_theme_constant_override("separation", 24)
	body.add_child(content)
	refresh()


func refresh() -> void:
	for child: Node in content.get_children():
		content.remove_child(child)
		child.queue_free()
	var total := SaveService.total_stars()
	var unlocked := SaveService.unlocked_skins()
	var palette := Palette.new(SettingsService.colorblind)
	var row := HFlowContainer.new()
	row.alignment = FlowContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("h_separation", 16)
	row.add_theme_constant_override("v_separation", 16)
	content.add_child(row)
	for id: StringName in Skins.ALL:
		var open := unlocked.has(id)
		var chosen := id == SettingsService.skin
		var panel := PanelContainer.new()
		row.add_child(panel)
		var card := VBoxContainer.new()
		card.add_theme_constant_override("separation", 10)
		panel.add_child(card)
		var preview := Control.new()
		preview.custom_minimum_size = PREVIEW
		preview.modulate = Color.WHITE if open else Color(1.0, 1.0, 1.0, 0.35)
		card.add_child(preview)
		var star := StarState.new()
		star.size = StarState.Size.L
		star.owner = SettingsService.local_player_id
		star.ships = 25.0
		star.pos = PREVIEW / 2.0
		var view := StarView.new()
		view.skin = id
		view.bind(star, palette)
		preview.add_child(view)
		var heading := Label.new()
		heading.text = TITLES[id]
		heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		card.add_child(heading)
		var caption := "Выбран" if chosen else ("Выбрать" if open else "Нужно ★ %d" % Skins.required_stars(id))
		var choose_button := button(card, caption, choose.bind(id), chosen)
		choose_button.disabled = not open
	var hint := Label.new()
	hint.text = "У вас ★ %d. Звёзды даёт кампания; стиль виден только на ваших звёздах." % total
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	content.add_child(hint)


## Закрытый стиль выбрать нельзя.
func choose(id: StringName) -> void:
	if not SaveService.unlocked_skins().has(id):
		return
	SettingsService.skin = id
	SettingsService.save()
	refresh()
