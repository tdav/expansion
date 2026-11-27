class_name GameOverlay extends Node2D
## То, чего нет во views: вейпоинты, пути остальных источников, рамка выделения,
## число отправляемых, красный крест и всплывающие надписи. Рисуется поверх звёзд.

const CHEVRON_STEP := 34.0
const CHEVRON_SPEED := 40.0  # px/с
const CROSS_TIME := 0.6
const POPUP_TIME := 1.1
const OUTLINE := Color(0.035, 0.047, 0.09)

var game: Game
var cross_pos: Vector2 = Vector2.ZERO
var cross_left: float = 0.0
var popups: Array[Dictionary] = []  # {"pos","text","color","left"}
var phase: float = 0.0


func show_cross(pos: Vector2) -> void:
	cross_pos = pos
	cross_left = CROSS_TIME


func popup(pos: Vector2, text: String, color: Color) -> void:
	popups.append({"pos": pos, "text": text, "color": color, "left": POPUP_TIME})


func _process(delta: float) -> void:
	phase += delta
	cross_left = maxf(cross_left - delta, 0.0)
	for item: Dictionary in popups:
		item["left"] = float(item["left"]) - delta
	popups = popups.filter(func(item: Dictionary) -> bool: return float(item["left"]) > 0.0)


func _draw() -> void:
	if game == null or game.sim == null:
		return
	var sim := game.sim
	var own := game.palette.color_of(game.local_player_id)

	# Вейпоинты: бегущие шевроны вдоль пути (только свои)
	for star: StarState in sim.stars:
		if star.owner != game.local_player_id or star.waypoint_target == -1:
			continue
		var path := sim.path_for(star.owner, star.id, star.waypoint_target)
		# пути сейчас нет: закрыт блокиратор — бледно по маршруту, транзит потерян — бледно напрямую
		var color := Color(own.lightened(0.4), 0.85 if not path.is_empty() else 0.3)
		if path.is_empty():
			path = sim.path_for(star.owner, star.id, star.waypoint_target, true)
		if path.is_empty():
			path = PackedInt32Array([star.id, star.waypoint_target])
		for leg: int in path.size() - 1:
			if sim.graph.warps.get(path[leg], -1) == path[leg + 1]:
				continue  # варп показывает дуга телепорт-пары
			var from := sim.star_by_id(path[leg])
			var to := sim.star_by_id(path[leg + 1])
			var dir := from.pos.direction_to(to.pos)
			var side := dir.orthogonal()
			var along := StarView.RADII[from.size] + 10.0 + fposmod(phase * CHEVRON_SPEED, CHEVRON_STEP)
			while along < from.pos.distance_to(to.pos) - StarView.RADII[to.size] - 6.0:
				var tip := from.pos + dir * along
				draw_polyline(PackedVector2Array([tip - dir * 8.0 + side * 7.0, tip, tip - dir * 8.0 - side * 7.0]),
						color, 2.5, true)
				along += CHEVRON_STEP

	var controller := game.input_controller
	var mouse := game.camera.screen_to_world(controller.mouse_pos)
	var sources := controller.preview_sources()
	var target := controller.hovered
	if game.state == Game.State.PLAYING and not sources.is_empty():
		if target != -1:
			var ships := 0
			var reachable := false
			var any_source := false
			for src: int in sources:
				if src == target:
					continue
				any_source = true
				var path := sim.path_for(game.local_player_id, src, target)
				if path.is_empty():
					continue
				reachable = true
				ships += floori(sim.star_by_id(src).ships * game.send_pct)
				# первый путь подсвечивает LaneView, остальные дорисовываем здесь
				if path != game.lane_view.path:
					for leg: int in path.size() - 1:
						if sim.graph.warps.get(path[leg], -1) == path[leg + 1]:
							continue
						var from := sim.star_by_id(path[leg])
						var to := sim.star_by_id(path[leg + 1])
						_link(from, to.pos, StarView.RADII[to.size], Color(own.lightened(0.3), 0.6), 3.0)
			var star := sim.star_by_id(target)
			if reachable and controller.press_action != &"waypoint":
				_text(star.pos + Vector2(0.0, -StarView.RADII[star.size] - 36.0), "→ %d" % ships, own.lightened(0.5), 26)
			elif any_source and not reachable:
				# над звездой, чтобы не закрывать число кораблей
				_cross(star.pos + Vector2(0.0, -StarView.RADII[star.size] - 34.0), 1.0)
		elif controller.dragging:
			for src: int in sources:
				_link(sim.star_by_id(src), mouse, 0.0, Color(own.lightened(0.4), 0.6), 2.0)

	if controller.dragging and controller.press_star == -1 and controller.press_action == &"select":
		var rect := Rect2(game.camera.screen_to_world(controller.press_pos), Vector2.ZERO).expand(mouse)
		draw_rect(rect, Color(own, 0.12))
		draw_rect(rect, Color(own.lightened(0.4), 0.9), false, 1.5)

	if cross_left > 0.0:
		_cross(cross_pos, cross_left / CROSS_TIME)
	for item: Dictionary in popups:
		var left := float(item["left"]) / POPUP_TIME
		var pos: Vector2 = item["pos"]
		_text(pos + Vector2(0.0, -70.0 - (1.0 - left) * 40.0), item["text"], Color(item["color"] as Color, left), 24)


## Линия превью от края звезды, чтобы не перечёркивать числа кораблей.
func _link(from: StarState, to: Vector2, to_radius: float, color: Color, width: float) -> void:
	var start := StarView.RADII[from.size] + 4.0
	var end := to_radius + 4.0 if to_radius > 0.0 else 0.0
	if from.pos.distance_to(to) <= start + end:
		return
	draw_line(from.pos.move_toward(to, start), to.move_toward(from.pos, end), color, width, true)


func _cross(pos: Vector2, alpha: float) -> void:
	for arm: Vector2 in [Vector2(18.0, 18.0), Vector2(18.0, -18.0)]:
		draw_line(pos - arm, pos + arm, Color(Game.LOSS_COLOR, alpha), 6.0, true)


func _text(center: Vector2, text: String, color: Color, font_size: int) -> void:
	var width := game.palette.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	var baseline := center + Vector2(-width / 2.0, 0.0)
	draw_string_outline(game.palette.font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 6,
			Color(OUTLINE, color.a))
	draw_string(game.palette.font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
