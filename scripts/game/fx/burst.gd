class_name Burst extends Node2D
## Одноразовая вспышка: расходящееся кольцо и искры. Сама удаляется.
## Рисуется поверх звезды, но только снаружи её радиуса — число кораблей остаётся читаемым.

const LIFE := 0.6

var color: Color = Color.WHITE
var other: Color = Color.WHITE  # второй цвет: половина кольца и каждая вторая искра
var radius: float = 34.0
var sparks: int = 24
var life: float = LIFE
var reach: float = 1.0  # множитель разлёта искр
var age: float = 0.0


func _init(at: Vector2, tint: Color, star_radius: float, spark_count: int) -> void:
	position = at
	color = tint
	other = tint
	radius = star_radius
	sparks = spark_count
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = additive


func _process(delta: float) -> void:
	age += delta
	if age >= life:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var t := age / life
	var out := 1.0 - (1.0 - t) * (1.0 - t)  # быстро в начале, мягко в конце
	var fade := 1.0 - t
	var ring := radius * (1.1 + out * 1.5)
	for half: int in 2:
		draw_arc(Vector2.ZERO, ring, PI * half, PI * (half + 1), 24,
				Color(color if half == 0 else other, fade * 0.8), 1.0 + fade * 4.0, true)
	for i: int in sparks:
		# детерминированный разброс по номеру искры: золотое сечение даёт ровный веер
		var jitter := fposmod(i * 0.61803, 1.0)
		var dir := Vector2.from_angle(TAU * i / sparks + jitter * 0.4)
		var head := radius * 1.15 + out * (40.0 + jitter * 70.0) * reach
		var tint := color if i % 2 == 0 else other
		draw_line(dir * maxf(head - 14.0 * fade, radius * 1.1), dir * head, Color(tint.lightened(0.3), fade), 2.5, true)
