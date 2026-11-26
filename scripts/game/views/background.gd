class_name Background extends CanvasLayer
## Фон: градиент и звёздная пыль под всей игрой. Параллакс — через scroll.

const SHADER := preload("res://assets/shaders/background.gdshader")

## Позиция камеры в пикселях; слои пыли смещаются с разной скоростью.
var scroll: Vector2 = Vector2.ZERO:
	set(value):
		scroll = value
		dust.set_shader_parameter("scroll", value)

var dust: ShaderMaterial = ShaderMaterial.new()


func _init() -> void:
	layer = -10
	dust.shader = SHADER
	var rect := ColorRect.new()
	rect.material = dust
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(rect)
