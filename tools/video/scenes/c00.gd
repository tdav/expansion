extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c00"
	heading = ""


## Титульный кадр.
func play() -> void:
	cursor_visible = false
	add_child(MenuMap.new())
	var layer := CanvasLayer.new()
	add_child(layer)
	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	layer.add_child(column)
	for line: Array in [["EXPANSION", 130, Color.WHITE], ["Обучение", 64, ACCENT]]:
		var label := Label.new()
		label.text = line[0]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", FONT)
		label.add_theme_font_size_override("font_size", line[1])
		label.add_theme_color_override("font_color", line[2])
		label.add_theme_color_override("font_outline_color", PANEL)
		label.add_theme_constant_override("outline_size", 16)
		column.add_child(label)
	duration = maxf(duration, 5.0)
