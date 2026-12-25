class_name Background extends CanvasLayer
## Фон: градиент и звёздная пыль под всей игрой. Параллакс — через scroll.
## Пыль — три слоя сеток ячеек. Случайное в ячейке (есть ли точка, где её центр, радиус, фаза мерцания)
## один раз на всю игру записывается в текстуру CELLS×CELLS, по пикселю на ячейку; шейдер только читает её.
## Раньше это считали шесть hash на слой на каждом пикселе экрана — самая дорогая часть кадра.

const SHADER := preload("res://assets/shaders/background.gdshader")
const CELLS := 32  # ячеек по стороне: рисунок слоя повторяется через 32 ячейки (2200–4160 px)
const SEED := 20261225
const MAX_RADIUS := 2.0  # px; как в шейдере

## Позиция камеры в пикселях; слои пыли смещаются с разной скоростью.
var scroll: Vector2 = Vector2.ZERO:
	set(value):
		scroll = value
		dust.set_shader_parameter("scroll", value)

var dust: ShaderMaterial = ShaderMaterial.new()

static var layers: Array[ImageTexture] = []


func _init() -> void:
	layer = -10
	dust.shader = SHADER
	var textures := dust_layers()
	dust.set_shader_parameter("far_cells", textures[0])
	dust.set_shader_parameter("mid_cells", textures[1])
	dust.set_shader_parameter("near_cells", textures[2])
	var rect := ColorRect.new()
	rect.material = dust
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(rect)


## Текстуры ячеек от дальнего слоя к ближнему, при первом вызове. Как прежняя процедурная пыль:
## точка в 55 % ячеек, центр в средних 80 % ячейки, радиус 0,7–1,8 px от дальнего к ближнему.
static func dust_layers() -> Array[ImageTexture]:
	if not layers.is_empty():
		return layers
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	for i: int in 3:
		var depth := float(i + 1) / 3.0
		var image := Image.create_empty(CELLS, CELLS, false, Image.FORMAT_RGBA8)
		for y: int in CELLS:
			for x: int in CELLS:
				var center := Vector2(rng.randf(), rng.randf()) * 0.8 + Vector2.ONE * 0.1
				var radius := lerpf(0.7, 1.8, depth) * (0.6 + 0.4 * rng.randf())
				var phase := rng.randf()
				var shown := rng.randf() >= 0.45
				image.set_pixel(x, y, Color(center.x, center.y, radius / MAX_RADIUS if shown else 0.0, phase))
		layers.append(ImageTexture.create_from_image(image))
	return layers
