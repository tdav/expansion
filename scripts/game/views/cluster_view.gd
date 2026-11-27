class_name ClusterView extends Node2D
## Кластеры под маршрутами: туман с тонким контуром; у владельца всех звёзд — его цвет и «+25 %».
## Режим для дальтоников — штриховка контура и метка владельца у значка.

const PADDING := 74.0  # px карты от крайних звёзд до контура
const FILL := Color(0.55, 0.7, 1.0, 0.06)
const LINE := Color(0.6, 0.75, 1.0, 0.45)
const HATCH_STEP := 26.0  # px между штрихами контура
const HATCH := 13.0
const BADGE_SIZE := 52  # читается и на отдалённой камере большой карты
const OUTLINE := Color(0.035, 0.047, 0.09)

var sim: Sim
var palette: Palette
var fog: FogOfWar  # в тумане контур охватывает только увиденные звёзды кластера
var outlines: Array[PackedVector2Array] = []  # по порядку sim.clusters; звёзды в партии не двигаются
var shown: Array = []  # владельцы, нарисованные в прошлый раз


## Выпуклый контур вокруг точек с отступом padding.
static func outline(points: PackedVector2Array, padding: float) -> PackedVector2Array:
	var ring := PackedVector2Array()
	for point: Vector2 in points:
		for i: int in 16:
			ring.append(point + Vector2.from_angle(TAU * i / 16.0) * padding)
	var hull := Geometry2D.convex_hull(ring)
	hull.resize(hull.size() - 1)  # convex_hull повторяет первую точку в конце
	return hull


func bind(game_sim: Sim, view_palette: Palette) -> void:
	sim = game_sim
	palette = view_palette
	_build()


func _process(_delta: float) -> void:
	if sim == null:
		return
	var state: Array = sim.clusters.map(func(c: Cluster) -> int: return _owner_shown(c))
	if fog != null:
		state.append(fog.version)
	if state != shown:
		shown = state
		_build()
		queue_redraw()


## Контуры по тому, что сейчас можно показать.
func _build() -> void:
	outlines.clear()
	for cluster: Cluster in sim.clusters:
		var points := PackedVector2Array()
		for id: int in cluster.stars:
			if fog == null or fog.is_seen(id):
				points.append(sim.star_by_id(id).pos)
		outlines.append(PackedVector2Array() if points.is_empty() else outline(points, PADDING))


## Владелец бонуса на экране: в тумане его видно, только когда виден весь кластер.
func _owner_shown(cluster: Cluster) -> int:
	if fog != null:
		for id: int in cluster.stars:
			if not fog.is_visible(id):
				return 0
	return sim.cluster_owner(cluster)


func _draw() -> void:
	if sim == null:
		return
	for i: int in outlines.size():
		if outlines[i].is_empty():
			continue
		var owner := _owner_shown(sim.clusters[i])
		var color := palette.color_of(owner)
		var line := Color(color.lightened(0.2), 0.9) if owner != 0 else LINE
		var contour := outlines[i].duplicate()
		draw_colored_polygon(contour, Color(color, 0.13) if owner != 0 else FILL)
		contour.append(contour[0])
		draw_polyline(contour, line, 4.0 if owner != 0 else 2.0, true)
		if palette.colorblind:
			var strokes := PackedVector2Array()
			for k: int in contour.size() - 1:
				var from := contour[k]
				var length := from.distance_to(contour[k + 1])
				var dir := from.direction_to(contour[k + 1])
				var slant := (dir + dir.orthogonal()).normalized() * HATCH
				for step: int in floori(length / HATCH_STEP) + 1:
					var at := from + dir * minf(step * HATCH_STEP, length)
					strokes.append(at - slant)
					strokes.append(at + slant)
			draw_multiline(strokes, line, 3.0, true)
		if owner == 0:
			continue
		var top := contour[0]
		for point: Vector2 in contour:
			if point.y < top.y:
				top = point
		var text := "+%d %%" % roundi(Balance.CLUSTER_PROD_BONUS * 100.0)
		var width := palette.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, BADGE_SIZE).x
		var mark := BADGE_SIZE * 0.9 if palette.colorblind else 0.0
		var box := Rect2(top.x - (width + mark) / 2.0 - 16.0, top.y - BADGE_SIZE * 0.75,
				width + mark + 32.0, BADGE_SIZE * 1.3)
		draw_rect(box, Color(OUTLINE, 0.92))
		draw_rect(box, line, false, 3.0)
		draw_string(palette.font, Vector2(box.position.x + 16.0 + mark, top.y + BADGE_SIZE * 0.28), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, BADGE_SIZE, color.lightened(0.45))
		if palette.colorblind:
			palette.draw_mark(self, owner, Vector2(box.position.x + 16.0 + mark * 0.35, box.get_center().y),
					BADGE_SIZE * 0.28)
