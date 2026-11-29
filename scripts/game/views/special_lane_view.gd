class_name SpecialLaneView extends Node2D
## Рёбра особых звёзд поверх обычных маршрутов: «вязкая» волна у ловушек, красные полосы на
## закрытых блокиратором рёбрах и дуги телепорт-пар. Читает Sim каждый кадр.

const WAVE_STEP := 8.0  # px между точками волны
const WAVE_HEIGHT := 6.0
const STRIPE_STEP := 20.0
const ARC_BEND := 0.16  # доля расстояния между телепортами
const ARC_POINTS := 40

var sim: Sim
var fog: FogOfWar
var palette: Palette
var lanes: Array[Vector2i] = []  # набор маршрутов партии не меняется
var spin: float = 0.0
## Рёбра перерисовываются в другие кадры, чем особые звёзды: со сдвигом в полшага.
var redraw_left: float = Palette.ANIM_STEP / 2.0


## Дуга между телепортами: всегда выгнута в одну сторону, откуда бы ни летели.
static func warp_points(a: Vector2, b: Vector2) -> PackedVector2Array:
	var normal := a.direction_to(b).orthogonal()
	if normal.y > 0.0 or (normal.y == 0.0 and normal.x < 0.0):
		normal = -normal
	var control := a.lerp(b, 0.5) + normal * a.distance_to(b) * ARC_BEND * 2.0
	var points := PackedVector2Array()
	for i: int in ARC_POINTS + 1:
		var t := float(i) / ARC_POINTS
		points.append(a.lerp(control, t).lerp(control.lerp(b, t), t))
	return points


func bind(game_sim: Sim, view_palette: Palette) -> void:
	sim = game_sim
	palette = view_palette
	lanes = sim.graph.lanes()


func _process(delta: float) -> void:
	spin += delta
	redraw_left -= delta
	if redraw_left <= 0.0:
		redraw_left = Palette.ANIM_STEP
		queue_redraw()


func _draw() -> void:
	if sim == null:
		return
	var by_id: Dictionary = {}
	for star: StarState in sim.stars:
		by_id[star.id] = star
	for lane: Vector2i in lanes:
		var a: StarState = by_id[lane.x]
		var b: StarState = by_id[lane.y]
		if fog != null and not (fog.is_seen(a.id) and fog.is_seen(b.id)):
			continue
		var dir := a.pos.direction_to(b.pos)
		var side := dir.orthogonal()
		var start := StarView.RADII[a.size] + 4.0
		var length := a.pos.distance_to(b.pos) - StarView.RADII[b.size] - 4.0 - start
		if length <= 0.0:
			continue
		var from := a.pos + dir * start
		if Balance.lane_speed_mult(a, b) < 1.0:
			var color: Color = Palette.KIND_COLORS[StarState.Kind.TRAP]
			var points := PackedVector2Array()
			var count := ceili(length / WAVE_STEP)
			for i: int in count + 1:
				var along := length * i / count
				points.append(from + dir * along + side * sin(along * 0.14 - spin * 1.6) * WAVE_HEIGHT)
			draw_polyline(points, Color(color, 0.16), 10.0)
			draw_polyline(points, Color(color, 0.7), 2.5, true)
		if not (Balance.blocker_open(a, sim.elapsed) and Balance.blocker_open(b, sim.elapsed)):
			draw_line(from, from + dir * length, Color(Game.LOSS_COLOR, 0.3), 12.0)
			# draw_multiline: все полосы ребра — один вызов отрисовки
			var stripes := PackedVector2Array()
			var slant := (side + dir).normalized() * 11.0
			var along := STRIPE_STEP / 2.0
			while along < length:
				var middle := from + dir * along
				stripes.append(middle - slant)
				stripes.append(middle + slant)
				along += STRIPE_STEP
			if not stripes.is_empty():
				draw_multiline(stripes, Game.LOSS_COLOR, 4.0, true)
	for id: int in sim.graph.warps:
		var other: int = sim.graph.warps[id]
		if id > other:
			continue
		var a: StarState = by_id[id]
		var b: StarState = by_id[other]
		if fog != null and not (fog.is_seen(a.id) and fog.is_seen(b.id)):
			continue
		var points := warp_points(a.pos, b.pos)
		# обе звезды у игрока или его союзников — проход действует: дуга цвета владельца, с огоньками
		var active := a.owner != 0 and sim.friendly(a.owner, b.owner) \
				and (fog == null or (fog.is_visible(a.id) and fog.is_visible(b.id)))
		var color: Color = palette.color_of(a.owner) if active else Palette.KIND_COLORS[StarState.Kind.TELEPORT]
		draw_polyline(points, Color(color, 0.14), 9.0)
		draw_polyline(points, Color(color.lightened(0.2), 0.85 if active else 0.45), 2.5 if active else 1.5, true)
		if active:
			for i: int in 6:
				var at := int(fposmod(spin * 0.35 + i / 6.0, 1.0) * ARC_POINTS)
				draw_circle(points[at], 3.0, Color.WHITE, true, -1.0, true)
			if palette.colorblind:
				palette.draw_mark(self, a.owner, points[ARC_POINTS / 2], 9.0)
