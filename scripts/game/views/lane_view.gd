class_name LaneView extends Node2D
## Все маршруты одним _draw(): тонкие линии и подсветка пути поверх них.

const LANE_COLOR := Color(0.45, 0.6, 0.95, 0.3)
const FLOW_STEP := 46.0  # px между бегущими огоньками превью
const FLOW_SPEED := 140.0  # px/с

var sim: Sim
var path: PackedInt32Array = PackedInt32Array()
var path_color: Color = Color.WHITE
var phase: float = 0.0


func bind(game_sim: Sim) -> void:
	sim = game_sim
	clear_highlight()


func highlight_path(star_path: PackedInt32Array, color: Color) -> void:
	path = star_path
	path_color = color
	queue_redraw()


func clear_highlight() -> void:
	highlight_path(PackedInt32Array(), Color.WHITE)


## Каждый кадр перерисовываемся только пока есть превью.
func _process(delta: float) -> void:
	if path.size() > 1:
		phase += delta
		queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	var positions: Dictionary = {}
	for star: StarState in sim.stars:
		positions[star.id] = star.pos
	for lane: Vector2i in sim.graph.lanes():
		draw_line(positions[lane.x], positions[lane.y], LANE_COLOR, 1.5, true)
	if path.size() < 2:
		return
	var points := PackedVector2Array()
	for id: int in path:
		points.append(positions[id])
	draw_polyline(points, Color(path_color, 0.22), 12.0, true)
	draw_polyline(points, Color(path_color.lightened(0.3), 0.95), 3.0, true)
	# Стрелки направления в середине каждого перехода
	for i: int in points.size() - 1:
		var dir := points[i].direction_to(points[i + 1])
		var tip := points[i].lerp(points[i + 1], 0.5) + dir * 8.0
		draw_colored_polygon(PackedVector2Array([tip, tip - dir * 16.0 + dir.orthogonal() * 8.0,
				tip - dir * 16.0 - dir.orthogonal() * 8.0]), path_color.lightened(0.3))
	# Огоньки бегут от источника к цели
	for i: int in points.size() - 1:
		var length := points[i].distance_to(points[i + 1])
		var along := fposmod(phase * FLOW_SPEED, FLOW_STEP)
		while along < length:
			draw_circle(points[i].move_toward(points[i + 1], along), 3.5, Color.WHITE, true, -1.0, true)
			along += FLOW_STEP
