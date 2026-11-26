class_name ModalDialog extends Control
## Модальное окно подтверждения: кнопки прижаты вправо, «Отмена» слева от primary.

signal confirmed

var cancel_button: Button = Button.new()


func _init(message: String, confirm_text: String) -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var dim := ColorRect.new()
	dim.color = Color(0.0, 0.0, 0.0, 0.7)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	panel.add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 24)
	margin.add_child(column)
	var label := Label.new()
	label.text = message
	label.custom_minimum_size.x = 520.0
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 16)
	column.add_child(row)
	cancel_button.text = "Отмена"
	var confirm_button := Button.new()
	confirm_button.text = confirm_text
	confirm_button.theme_type_variation = &"PrimaryButton"
	for item: Button in [cancel_button, confirm_button]:
		item.custom_minimum_size = Vector2(180.0, 52.0)
		item.pressed.connect(func() -> void:
			Events.ui_click.emit()
			if item == confirm_button:
				confirmed.emit()
			queue_free())
		row.add_child(item)


## Фокус на «Отмене»: случайный Enter не подтверждает действие.
func _ready() -> void:
	cancel_button.grab_focus()
	modulate.a = 0.0
	create_tween().tween_property(self, "modulate:a", 1.0, MenuScreen.FADE_TIME)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		queue_free()
