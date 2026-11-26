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
	for i: int in path.size() - 1:
		var from: Vector2 = positions[path[i]]
		var to: Vector2 = positions[path[i + 1]]
		# варп-переход идёт по дуге телепорт-пары, а не напрямик через карту
		var warp: bool = sim.graph.warps.get(path[i], -1) == path[i + 1]
		var line := SpecialLaneView.warp_points(from, to) if warp else PackedVector2Array([from, to])
		draw_polyline(line, Color(path_color, 0.22), 12.0, true)
		draw_polyline(line, Color(path_color.lightened(0.3), 0.95), 3.0, true)
		# Стрелка направления в середине перехода
		var half := (line.size() - 1) / 2
		var dir := line[half].direction_to(line[half + 1])
		var tip := line[half].lerp(line[half + 1], 0.5) + dir * 8.0
		draw_colored_polygon(PackedVector2Array([tip, tip - dir * 16.0 + dir.orthogonal() * 8.0,
				tip - dir * 16.0 - dir.orthogonal() * 8.0]), path_color.lightened(0.3))
		# Огоньки бегут от источника к цели; варп мгновенный — на дуге их нет
		var along := fposmod(phase * FLOW_SPEED, FLOW_STEP)
		while not warp and along < from.distance_to(to):
			draw_circle(from.move_toward(to, along), 3.5, Color.WHITE, true, -1.0, true)
			along += FLOW_STEP
