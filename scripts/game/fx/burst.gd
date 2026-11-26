class_name Burst extends Node2D
## Одноразовая вспышка: расходящееся кольцо и искры. Сама удаляется.
## Рисуется поверх звезды, но только снаружи её радиуса — число кораблей остаётся читаемым.

const LIFE := 0.6

var color: Color = Color.WHITE
var radius: float = 34.0
var sparks: int = 24
var age: float = 0.0


func _init(at: Vector2, tint: Color, star_radius: float, spark_count: int) -> void:
	position = at
	color = tint
	radius = star_radius
	sparks = spark_count
	var additive := CanvasItemMaterial.new()
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD
	material = additive


func _process(delta: float) -> void:
	age += delta
	if age >= LIFE:
		queue_free()
		return
	queue_redraw()


func _draw() -> void:
	var t := age / LIFE
	var out := 1.0 - (1.0 - t) * (1.0 - t)  # быстро в начале, мягко в конце
	var fade := 1.0 - t
	draw_arc(Vector2.ZERO, radius * (1.1 + out * 1.5), 0.0, TAU, 48, Color(color, fade * 0.8), 1.0 + fade * 4.0, true)
	for i: int in sparks:
		# детерминированный разброс по номеру искры: золотое сечение даёт ровный веер
		var jitter := fposmod(i * 0.61803, 1.0)
		var dir := Vector2.from_angle(TAU * i / sparks + jitter * 0.4)
		var head := radius * 1.15 + out * (40.0 + jitter * 70.0)
		draw_line(dir * maxf(head - 14.0 * fade, radius * 1.1), dir * head, Color(color.lightened(0.3), fade), 2.5, true)
