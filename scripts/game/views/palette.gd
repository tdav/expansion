class_name Palette extends RefCounted
## Цвета владельцев, шрифт и метки-формы для дальтоников (дизайн §5.5).

const NEUTRAL := Color("#9e9e9e")
## Шаг неинтерактивных анимаций вида, с: не чаще 20 перерисовок в секунду. Наведение и клик — без шага.
const ANIM_STEP := 0.05
const FONT_FILE := preload("res://assets/fonts/Exo2-Variable.ttf")
## Цвета типов особых звёзд по StarState.Kind. Тип различим и без цвета — по форме.
const KIND_COLORS: Array[Color] = [NEUTRAL, Color("#fff4c2"), Color("#1de9c6"), Color("#b2ff59"), Color("#ff9140")]

var colors: Dictionary = {}  # owner -> Color
var colorblind: bool = false  # добавляет метки-формы владельца
var font: FontVariation = FontVariation.new()  # Exo 2, жирный


## players — участники партии: их color (из уровня) главнее цветов по умолчанию.
func _init(use_colorblind: bool = false, players: Array[PlayerState] = []) -> void:
	colorblind = use_colorblind
	colors[0] = NEUTRAL
	for i: int in PlayerState.DEFAULT_COLORS.size():
		colors[i + 1] = Color(PlayerState.DEFAULT_COLORS[i])
	for player: PlayerState in players:
		colors[player.id] = player.color
	font.base_font = FONT_FILE
	font.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): 700}


func color_of(owner: int) -> Color:
	return colors.get(owner, NEUTRAL)


## Метка команды: 1 — круг с «1», 2 — квадрат с «2»; различима и без цвета. Без команды ничего.
func draw_team_mark(canvas: CanvasItem, team: int, center: Vector2, radius: float) -> void:
	if team == 0:
		return
	var back := Color(0.035, 0.047, 0.09)
	if team == 1:
		canvas.draw_circle(center, radius, back, true, -1.0, true)
		canvas.draw_circle(center, radius, Color.WHITE, false, radius * 0.18, true)
	else:
		var box := Rect2(center - Vector2.ONE * radius * 0.9, Vector2.ONE * radius * 1.8)
		canvas.draw_rect(box, back)
		canvas.draw_rect(box, Color.WHITE, false, radius * 0.18)
	var size := maxi(int(radius * 1.5), 8)
	var width := font.get_string_size(str(team), HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	canvas.draw_string(font, center + Vector2(-width / 2.0, size * 0.36), str(team),
			HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, Color.WHITE)


## Метка владельца: 1 — круг, 2 — треугольник, 3 — квадрат, 4 — крест, 5 — черта, 6 — две стойки.
## У нейтрала метки нет.
func draw_mark(canvas: CanvasItem, owner: int, center: Vector2, radius: float) -> void:
	var color := color_of(owner).lightened(0.35)
	match owner:
		1:
			canvas.draw_circle(center, radius * 0.85, color, true, -1.0, true)
		2, 3:
			var sides := 3 if owner == 2 else 4
			var turn := -PI / 2.0 if owner == 2 else PI / 4.0
			var points := PackedVector2Array()
			for i: int in sides:
				points.append(center + Vector2.from_angle(turn + TAU * i / sides) * radius * 1.15)
			canvas.draw_colored_polygon(points, color)
		4:
			for angle: float in [PI / 4.0, -PI / 4.0]:
				var arm := Vector2.from_angle(angle) * radius
				canvas.draw_line(center - arm, center + arm, color, radius * 0.55, true)
		5:
			var half := Vector2(radius * 1.15, 0.0)
			canvas.draw_line(center - half, center + half, color, radius * 0.6, true)
		6:
			var half := Vector2(0.0, radius)
			for shift: float in [-0.55, 0.55]:
				var middle := center + Vector2(radius * shift, 0.0)
				canvas.draw_line(middle - half, middle + half, color, radius * 0.5, true)
