class_name WaypointView extends Node2D
## Автопути локального игрока: прямой пунктир по рёбрам маршрута и неподвижный наконечник у цели.
## Маршрут ищется заново только при изменении карты (владельцы, цели автопутей, блокираторы, варпы),
## пунктир ползёт к цели шагом STEP_TIME. Между шагами узел не перерисовывается.
## Весь пунктир — один draw_multiline_colors, все наконечники — один массив треугольников.

const DASH := 12.0  # px штриха
const GAP := 9.0  # px между штрихами
const CRAWL := 10.0  # px/с: пунктир ползёт медленно
const STEP_TIME := 0.1  # с: шаг анимации не чаще 10 раз в секунду
const WIDTH := 2.5
const HEAD_LENGTH := 16.0
const HEAD_WIDTH := 9.0  # px от оси до края наконечника

var sim: Sim
var palette: Palette
var player_id: int = -1
## {"legs": PackedVector2Array (пары начало/конец), "alive": bool} на каждый автопуть
var routes: Array[Dictionary] = []
var builds: int = 0  # сколько раз маршруты искались заново (для тестов)
var shown_key: PackedInt32Array = PackedInt32Array()
var offset: float = 0.0  # сдвиг пунктира, px
var step_left: float = STEP_TIME


func _process(delta: float) -> void:
	refresh(delta)


## Пересчитывает маршруты при изменении карты и двигает пунктир по шагам.
func refresh(delta: float) -> void:
	if sim == null:
		return
	var key := PackedInt32Array([player_id, sim.graph.warps.size()])
	for star: StarState in sim.stars:
		key.append(star.owner)
		key.append(star.waypoint_target if star.owner == player_id else -1)
		key.append(1 if Balance.blocker_open(star, sim.elapsed) else 0)
	if key != shown_key:
		shown_key = key
		_build()
		queue_redraw()
	if routes.is_empty():
		return
	step_left -= delta
	if step_left > 0.0:
		return
	# долгий кадр не копит шаги: один шаг за кадр
	step_left = maxf(step_left + STEP_TIME, 0.0) if step_left > -STEP_TIME else STEP_TIME
	offset = fposmod(offset + CRAWL * STEP_TIME, DASH + GAP)
	queue_redraw()


func _build() -> void:
	builds += 1
	routes.clear()
	for star: StarState in sim.stars:
		if star.owner != player_id or star.waypoint_target == -1:
			continue
		var path := sim.path_for(star.owner, star.id, star.waypoint_target)
		# пути сейчас нет: закрыт блокиратор — бледно по маршруту, транзит потерян — бледно напрямую
		var alive := not path.is_empty()
		if path.is_empty():
			path = sim.path_for(star.owner, star.id, star.waypoint_target, true)
		if path.is_empty():
			path = PackedInt32Array([star.id, star.waypoint_target])
		var legs := PackedVector2Array()
		for leg: int in path.size() - 1:
			if sim.graph.warps.get(path[leg], -1) == path[leg + 1]:
				continue  # варп показывает дуга телепорт-пары
			var from := sim.star_by_id(path[leg])
			var to := sim.star_by_id(path[leg + 1])
			var start := from.pos.move_toward(to.pos, StarView.RADII[from.size] + 8.0)
			var end := to.pos.move_toward(from.pos, StarView.RADII[to.size] + 6.0)
			if start.distance_to(from.pos) < end.distance_to(from.pos):
				legs.append(start)
				legs.append(end)
		if not legs.is_empty():
			routes.append({"legs": legs, "alive": alive})


func _draw() -> void:
	if routes.is_empty():
		return
	var own := palette.color_of(player_id).lightened(0.4)
	var dashes := PackedVector2Array()
	var dash_colors := PackedColorArray()
	var heads := PackedVector2Array()
	var head_colors := PackedColorArray()
	for route: Dictionary in routes:
		var legs: PackedVector2Array = route["legs"]
		var color := Color(own, 0.85 if route["alive"] else 0.3)
		for i: int in range(0, legs.size(), 2):
			var from := legs[i]
			var to := legs[i + 1]
			var dir := from.direction_to(to)
			var length := from.distance_to(to)
			if i == legs.size() - 2:
				# наконечник у цели; пунктир до его основания
				length = maxf(length - HEAD_LENGTH, 0.0)
				var base := from + dir * length
				var side := dir.orthogonal() * HEAD_WIDTH
				heads.append_array([to, base + side, base - side])
				head_colors.append_array([color, color, color])
			var along := offset - (DASH + GAP)
			while along < length:
				var a := maxf(along, 0.0)
				var b := minf(along + DASH, length)
				if b > a:
					dashes.append(from + dir * a)
					dashes.append(from + dir * b)
					dash_colors.append(color)
				along += DASH + GAP
	if not dashes.is_empty():
		draw_multiline_colors(dashes, dash_colors, WIDTH, true)
	if not heads.is_empty():
		var indices := PackedInt32Array()
		for i: int in heads.size():
			indices.append(i)
		RenderingServer.canvas_item_add_triangle_array(get_canvas_item(), indices, heads, head_colors)
