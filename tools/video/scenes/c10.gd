extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c10"
	heading = ""


## Титры: озвучки нет, длина задана здесь (то же число в build_video.ps1).
const LINES: Array[Array] = [
	["Спасибо за внимание!", 56],
	["", 20],
	["Озвучка: Silero Models (xenia), CC BY-NC 4.0", 34],
	["github.com/snakers4/silero-models", 24],
	["", 20],
	["Музыка: «Exploration Theme» — Cleyton Kauffman, CC0 1.0", 30],
	["opengameart.org/content/exploration-theme", 24],
	["", 20],
	["Шрифт: Exo 2, The Exo 2 Project Authors, SIL OFL 1.1", 26],
]


func play() -> void:
	cursor_visible = false
	duration = 8.0
	add_child(MenuMap.new())
	var layer := CanvasLayer.new()
	add_child(layer)
	var shade := ColorRect.new()
	shade.color = Color(PANEL, 0.82)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(shade)
	var column := VBoxContainer.new()
	column.set_anchors_preset(Control.PRESET_FULL_RECT)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	layer.add_child(column)
	for line: Array in LINES:
		var label := Label.new()
		label.text = line[0]
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		label.add_theme_font_override("font", FONT)
		label.add_theme_font_size_override("font_size", line[1])
		column.add_child(label)
