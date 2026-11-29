class_name AnomalyView extends Node2D
## Аномалии на маршрутах: пульсирующая искра, кольцо-таймер, остаток времени и что она даёт.
## После захвата — всплывающая надпись цветом игрока. Читает sim.anomalies каждый кадр,
## поэтому работает и со снимками сетевого клиента.

const COLOR := Color("#69f0ae")  # не совпадает ни с одним цветом владельца
const RADIUS := 20.0
const RING := 30.0
const FONT_SIZE := 22
const HINT_SIZE := 16
const POPUP_TIME := 1.6
const OUTLINE := Color(0.035, 0.047, 0.09)

var sim: Sim
var fog: FogOfWar
var palette: Palette
var pulse: float = 0.0
var redraw_left: float = 0.0  # пульс и таймеры — шагами Palette.ANIM_STEP
var popups: Array[Dictionary] = []  # {"pos","text","color","left"}
var taken: Dictionary = {}  # номер аномалии -> бонус уже показан


func bind(game_sim: Sim, view_palette: Palette) -> void:
	sim = game_sim
	palette = view_palette


## Остаток времени «м:сс», с округлением вверх: 0:00 на экране не бывает.
static func format_left(seconds: float) -> String:
	var whole := ceili(seconds)
	return "%d:%02d" % [whole / 60, whole % 60]


func _process(delta: float) -> void:
	if sim == null:
		return
	pulse += delta
	for i: int in sim.anomalies.size():
		var anomaly := sim.anomalies[i]
		if anomaly.taken_by != 0 and not taken.has(i):
			taken[i] = true
			if fog != null and not (fog.is_visible(anomaly.lane.x) or fog.is_visible(anomaly.lane.y)):
				continue
			popups.append({"pos": anomaly.pos, "text": "+%d кораблей!" % anomaly.amount,
					"color": palette.color_of(anomaly.taken_by), "left": POPUP_TIME})
	for popup: Dictionary in popups:
		popup["left"] -= delta
	popups.assign(popups.filter(func(p: Dictionary) -> bool: return p["left"] > 0.0))
	redraw_left -= delta
	if redraw_left <= 0.0:
		redraw_left = Palette.ANIM_STEP
		queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	for anomaly: Anomaly in sim.anomalies:
		if not anomaly.is_active(sim.elapsed) \
				or (fog != null and not (fog.is_visible(anomaly.lane.x) or fog.is_visible(anomaly.lane.y))):
			continue
		var at := anomaly.pos
		var size := RADIUS * (1.0 + sin(pulse * 4.0) * 0.12)
		draw_circle(at, RING + 8.0, Color(COLOR, 0.14))
		draw_circle(at, RING, OUTLINE)
		# Восьмиконечная искра: длинные и короткие лучи.
		var points := PackedVector2Array()
		for i: int in 8:
			var reach := size if i % 2 == 0 else size * 0.35
			points.append(at + Vector2.from_angle(pulse * 0.8 + TAU * i / 8.0) * reach)
		draw_colored_polygon(points, COLOR)
		# Кольцо убывает вместе со временем жизни.
		var share := anomaly.time_left(sim.elapsed) / anomaly.duration
		draw_arc(at, RING, -PI / 2.0, -PI / 2.0 + TAU * share, 48, COLOR, 4.0, true)
		_text(at + Vector2(0.0, RING + 24.0), "+%d  %s" % [anomaly.amount,
				format_left(anomaly.time_left(sim.elapsed))], FONT_SIZE, Color.WHITE)
		_text(at + Vector2(0.0, RING + 44.0), "первому флоту", HINT_SIZE, COLOR)
	for popup: Dictionary in popups:
		var age: float = 1.0 - popup["left"] / POPUP_TIME
		_text(popup["pos"] + Vector2(0.0, -RING - age * 40.0), popup["text"], FONT_SIZE + 4,
				Color((popup["color"] as Color).lightened(0.3), 1.0 - age * age))


## Строка по центру с тёмной обводкой.
func _text(center: Vector2, text: String, font_size: int, color: Color) -> void:
	var width := palette.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	var baseline := center - Vector2(width / 2.0, 0.0)
	draw_string_outline(palette.font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 6,
			Color(OUTLINE, color.a))
	draw_string(palette.font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
