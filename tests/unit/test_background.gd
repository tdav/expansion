extends GutTest
## Фон: случайное в ячейках пыли пишется один раз в маленькие текстуры, быстро и одинаково при каждом запуске.

const FAR_CELL := 68.667  # px, самая мелкая ячейка (как в background.gdshader)


func test_layers_drawn_once_quickly_and_same_every_time() -> void:
	Background.layers.clear()
	var began := Time.get_ticks_usec()
	var first := Background.dust_layers()
	assert_lt((Time.get_ticks_usec() - began) / 1000.0, 100.0, "генерация не дольше 100 мс")
	assert_eq(first.size(), 3)
	for texture: ImageTexture in first:
		var image := texture.get_image()
		assert_eq(image.get_size(), Vector2i(Background.CELLS, Background.CELLS))
		assert_eq(image.get_format(), Image.FORMAT_RGBA8)
	var drawn := first.duplicate()
	assert_eq(Background.dust_layers(), drawn, "второй фон берёт готовые текстуры, а не рисует новые")
	var again := first[1].get_image().get_data()
	Background.layers.clear()
	assert_eq(Background.dust_layers()[1].get_image().get_data(), again, "то же зерно — та же пыль")


## Точка целиком внутри своей ячейки: граница ячейки и повтор текстуры её не режут — швов нет.
## Точки примерно в половине ячеек, ближние крупнее дальних.
func test_dots_inside_cells() -> void:
	var mean_radius: Array[float] = []
	for texture: ImageTexture in Background.dust_layers():
		var image := texture.get_image()
		var shown := 0
		var radius_sum := 0.0
		var inside := true
		for y: int in Background.CELLS:
			for x: int in Background.CELLS:
				var cell := image.get_pixel(x, y)
				if cell.b == 0.0:
					continue
				shown += 1
				var reach := cell.b * Background.MAX_RADIUS * 1.4 / FAR_CELL  # край точки в долях ячейки
				radius_sum += cell.b * Background.MAX_RADIUS
				inside = inside and minf(minf(cell.r, cell.g), minf(1.0 - cell.r, 1.0 - cell.g)) > reach
		assert_true(inside, "точка не выходит за ячейку")
		assert_between(float(shown) / (Background.CELLS * Background.CELLS), 0.45, 0.65, "точка в ~55 % ячеек")
		mean_radius.append(radius_sum / shown)
	assert_lt(mean_radius[0], mean_radius[2], "ближние точки крупнее")
