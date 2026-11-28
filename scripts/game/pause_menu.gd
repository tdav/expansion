class_name PauseMenu extends CanvasLayer
## Пауза-меню по Esc. В «Завоевании» вместо «Заново» — «Сдаться», выход тоже сдача.


func _init(game: Game) -> void:
	layer = 3
	visible = false
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.theme = Hud.make_theme(game.palette.font)
	add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	margin.add_child(box)
	var title := Label.new()
	title.text = "Пауза"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 32)
	box.add_child(title)
	var items: Array = [["Продолжить", func() -> void: game.set_paused(false)],
			["Заново", game.restart], ["В меню", game.to_menu]]
	if game.mode == SceneRouter.Mode.CONQUEST:
		items[1] = ["Сдаться", game.confirm_surrender]
		items[2] = ["В меню", game.confirm_surrender.bind(game.to_menu)]
	for item: Array in items:
		var button := Hud.make_button(item[0], item[1])
		button.custom_minimum_size = Vector2(260.0, 48.0)
		box.add_child(button)
