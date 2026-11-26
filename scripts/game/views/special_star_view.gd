class_name SpecialStarView extends Node2D
## Украшения особых звёзд поверх тел: лучи пульсара, спираль телепорта, кольца ловушки, замок
## блокиратора, кольца-таймеры и значок типа. Всё считается от Sim (kind, elapsed), а не от
## сигналов, поэтому работает и у сетевого клиента. Центр звезды с числом кораблей не закрывается.

const TIMER_GAP := 6.0  # px от края звезды до кольца-таймера
const OUTLINE := Color(0.035, 0.047, 0.09)

var sim: Sim
var palette: Palette
var spin: float = 0.0  # только декоративное движение; таймеры берутся из sim.elapsed


## Секунд до смены состояния блокиратора (открыт ↔ закрыт).
static func blocker_time_to_change(star: StarState, t: float) -> float:
	var cycle := Balance.BLOCKER_OPEN + Balance.BLOCKER_CLOSED
	var into := fposmod(t + star.phase, cycle)
	return (Balance.BLOCKER_OPEN if into < Balance.BLOCKER_OPEN else cycle) - into


func bind(game_sim: Sim, view_palette: Palette) -> void:
	sim = game_sim
	palette = view_palette


## Перерисовка через кадр (рёбра — в другие кадры): геометрия строится на CPU, а 30 Гц движению хватает.
func _process(delta: float) -> void:
	spin += delta
	if Engine.get_process_frames() % 2 == 0:
		queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	for star: StarState in sim.stars:
		if star.kind == StarState.Kind.NORMAL:
			continue
		var at := star.pos
		var radius := StarView.RADII[star.size]
		var color: Color = Palette.KIND_COLORS[star.kind]
		var open := Balance.blocker_open(star, sim.elapsed)
		match star.kind:
			StarState.Kind.PULSAR:
				var left := Balance.pulsar_time_to_pulse(star, sim.elapsed)
				var near := 1.0 - left / Balance.PULSAR_PERIOD
				# чем ближе импульс, тем чаще и длиннее биение лучей
				var beat := 0.5 + 0.5 * sin(spin * 4.0 + near * near * 60.0)
				var rays := PackedVector2Array()
				for i: int in 8:
					var dir := Vector2.from_angle(PI / 8.0 + TAU * i / 8.0)
					var length := (14.0 if i % 2 == 0 else 8.0) + beat * (4.0 + near * 12.0)
					var from := at + dir * (radius + 11.0)
					rays.append(from)
					rays.append(from + dir * length)
				draw_multiline(rays, Color(color, 0.25), 8.0)
				draw_multiline(rays, Color(color, 0.55 + near * 0.45), 2.5, true)
				draw_arc(at, radius + TIMER_GAP, -PI / 2.0, -PI / 2.0 + TAU * left / Balance.PULSAR_PERIOD,
						32, color, 3.5, true)
			StarState.Kind.TELEPORT:
				for arm: int in 3:
					var points := PackedVector2Array()
					for k: int in 15:
						var f := k / 14.0
						var angle := spin * 1.6 + TAU * arm / 3.0 + f * 2.6
						points.append(at + Vector2.from_angle(angle) * (radius + 4.0 + f * 20.0))
					draw_polyline(points, Color(color, 0.25), 7.0)
					draw_polyline(points, Color(color, 0.9), 2.0, true)
			StarState.Kind.TRAP:
				# кольца стягиваются к звезде: «затягивает»
				for i: int in 3:
					var f := fposmod(i / 3.0 - spin * 0.3, 1.0)
					draw_arc(at, radius + 5.0 + f * 24.0, 0.0, TAU, 32, Color(color, 0.9 - f * 0.7), 3.0 - f * 1.5, true)
			StarState.Kind.BLOCKER:
				var shade := color if open else Game.LOSS_COLOR
				var share := blocker_time_to_change(star, sim.elapsed) \
						/ (Balance.BLOCKER_OPEN if open else Balance.BLOCKER_CLOSED)
				draw_arc(at, radius + TIMER_GAP, 0.0, TAU, 32, Color(shade, 0.22), 4.0 if open else 9.0)
				draw_arc(at, radius + TIMER_GAP, -PI / 2.0, -PI / 2.0 + TAU * share, 32, shade, 4.0, true)
				if not open:
					color = Game.LOSS_COLOR

		# Значок-форма типа в правом нижнем углу; для дальтоников крупнее и с белой рамкой.
		var size := maxf(radius * 0.32, 12.0) * (1.25 if palette.colorblind else 1.0)
		var center := at + Vector2.from_angle(PI / 4.0) * (radius + 4.0)
		var ink := Color.WHITE if palette.colorblind else color.lightened(0.3)
		draw_circle(center, size, OUTLINE, true, -1.0, true)
		draw_arc(center, size, 0.0, TAU, 24, ink if palette.colorblind else color, 2.0, true)
		match star.kind:
			StarState.Kind.PULSAR:
				for i: int in 4:
					var arm := Vector2.from_angle(TAU * i / 8.0) * size * (0.75 if i % 2 == 0 else 0.55)
					draw_line(center - arm, center + arm, ink, 1.8, true)
				draw_circle(center, size * 0.24, ink, true, -1.0, true)
			StarState.Kind.TELEPORT:
				var swirl := PackedVector2Array()
				for k: int in 25:
					var f := k / 24.0
					swirl.append(center + Vector2.from_angle(f * TAU * 1.75) * size * (0.08 + f * 0.64))
				draw_polyline(swirl, ink, 1.8, true)
			StarState.Kind.TRAP:
				draw_arc(center, size * 0.65, 0.0, TAU, 20, ink, 1.8, true)
				draw_arc(center, size * 0.3, 0.0, TAU, 12, ink, 1.8, true)
			StarState.Kind.BLOCKER:
				# замок: закрытая дужка — на корпусе, открытая — поднята и сдвинута вбок
				var lift := Vector2(size * 0.32, -size * 0.2) if open else Vector2.ZERO
				draw_rect(Rect2(center + Vector2(-size * 0.45, -size * 0.05), Vector2(size * 0.9, size * 0.65)), ink)
				draw_arc(center + Vector2(0.0, -size * 0.2) + lift, size * 0.28, PI, TAU, 16, ink, 1.8, true)
				for side: float in [-1.0, 1.0]:
					if open and side > 0.0:
						continue
					var foot := center + Vector2(side * size * 0.28, -size * 0.2) + lift
					draw_line(foot, foot + Vector2(0.0, size * 0.2), ink, 1.8, true)
