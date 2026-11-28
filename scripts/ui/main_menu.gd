extends MenuScreen
## Главное меню: логотип сверху, вертикальный список кнопок, на фоне карта.

const SCENES := "res://scenes/menus/"
const NET_LOBBY := "res://scenes/menus/net/NetLobby.tscn"


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(MenuMap.new())
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	center.add_child(column)
	var logo := Label.new()
	logo.text = "EXPANSION"
	logo.theme_type_variation = &"LogoLabel"
	logo.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(logo)
	var panel := PanelContainer.new()
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(panel)
	var buttons := VBoxContainer.new()
	buttons.custom_minimum_size.x = 340.0
	buttons.add_theme_constant_override("separation", 10)
	panel.add_child(buttons)
	button(buttons, "Кампания", SceneRouter.goto_scene.bind(SCENES + "LevelSelect.tscn"))
	button(buttons, "Завоевание", SceneRouter.goto_scene.bind(ConquestService.MENU_SCENE))
	button(buttons, "Случайная битва", SceneRouter.goto_scene.bind(SCENES + "RandomBattle.tscn"), true).grab_focus()
	button(buttons, "Сеть", func() -> void:
		# До волны 4 сетевого лобби нет — показываем заглушку.
		SceneRouter.goto_scene(NET_LOBBY if ResourceLoader.exists(NET_LOBBY) else SCENES + "NetComingSoon.tscn"))
	button(buttons, "Как играть", SceneRouter.goto_scene.bind("res://scenes/tutorial/Tutorial.tscn"))
	button(buttons, "Скины", SceneRouter.goto_scene.bind(SCENES + "Skins.tscn"))
	button(buttons, "Настройки", SceneRouter.goto_scene.bind(SCENES + "Settings.tscn"))
	# В браузере выходить некуда.
	if not OS.has_feature("web"):
		button(buttons, "Выход", get_tree().quit)
	AudioService.play_music(&"menu")
	column.modulate.a = 0.0
	create_tween().tween_property(column, "modulate:a", 1.0, FADE_TIME * 2.0)


## Из главного меню возвращаться некуда: Esc ничего не делает.
func back() -> void:
	pass
