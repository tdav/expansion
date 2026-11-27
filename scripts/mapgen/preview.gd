class_name MapPreview extends Control
## Предпросмотр уровня и ручная правка: перетаскивание звезды, Shift+клик по двум звёздам —
## ребро, ПКМ по звезде — запрос меню. Особые звёзды отмечены простыми значками.

signal level_changed
signal star_menu_requested(star_id: int)

const BACKGROUND := Color("#0b0e1a")
const NEUTRAL := Color("#9e9e9e")
const LANE_COLOR := Color(1.0, 1.0, 1.0, 0.25)
const RADII: Array[float] = [22.0, 28.0, 34.0, 42.0]  # S..XL, px карты
const FONT_SIZE := 28  # px карты
# Цвет значка по StarState.Kind (у обычной значка нет)
const KIND_COLORS: Array[Color] = [Color.WHITE, Color("#ffd54f"), Color("#e040fb"), Color("#69f0ae"), Color("#ff5252")]

var marks := Palette.new()  # метки команд на стартах
var level: LevelData = null:
	set(value):
		level = value
		drag_id = -1
		link_id = -1
		pair_source_id = -1
		queue_redraw()

var drag_id: int = -1  # перетаскиваемая звезда
var link_id: int = -1  # первая звезда пары Shift+клик
var pair_source_id: int = -1  # звезда, для которой следующим кликом выбирают пару телепорта


func _init() -> void:
	clip_contents = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		queue_redraw()


## Звёзды MapGen и окна нумеруются подряд, но открытый файл может иметь любые id.
func star_by_id(id: int) -> StarState:
	for star: StarState in level.stars:
		if star.id == id:
			return star
	return null


## Пикселей экрана в пикселе карты: карта вписана в элемент целиком.
func zoom() -> float:
	return minf(size.x / level.size.x, size.y / level.size.y)


func to_screen(point: Vector2) -> Vector2:
	return (size - Vector2(level.size) * zoom()) / 2.0 + point * zoom()


func to_map(point: Vector2) -> Vector2:
	return (point - to_screen(Vector2.ZERO)) / zoom()


## id звезды под точкой экрана или -1.
func star_at(point: Vector2) -> int:
	var at := to_map(point)
	for i: int in range(level.stars.size() - 1, -1, -1):
		var star := level.stars[i]
		if star.pos.distance_to(at) <= RADII[star.size]:
			return star.id
	return -1


func toggle_lane(a: int, b: int) -> void:
	if a == b:
		return
	var lane := Vector2i(mini(a, b), maxi(a, b))
	if level.lanes.has(lane):
		level.lanes.erase(lane)
	elif star_by_id(a).pair == b:
		return  # между телепортами пары обычного ребра быть не должно
	else:
		level.lanes.append(lane)
		level.lanes.sort()
	# входы кластера — всегда все его рёбра наружу; лишний вход покажет проверка уровня
	for cluster: Cluster in level.clusters:
		cluster.entries = Cluster.boundary(cluster.stars, level.lanes)
	changed()


## Меняет тип звезды; телепортом звезда становится только через set_teleport_pair.
func set_kind(id: int, kind: StarState.Kind) -> void:
	var star := star_by_id(id)
	_unpair(star)
	star.kind = kind
	star.phase = 0.0
	changed()


## Следующий левый клик по другой звезде сделает из них пару, клик мимо — отмена.
func pick_pair(id: int) -> void:
	pair_source_id = id
	link_id = -1
	queue_redraw()


func set_teleport_pair(a: int, b: int) -> void:
	if a == b:
		return
	var ends: Array[StarState] = [star_by_id(a), star_by_id(b)]
	for i: int in 2:
		_unpair(ends[i])
		ends[i].kind = StarState.Kind.TELEPORT
		ends[i].pair = ends[1 - i].id
		ends[i].phase = 0.0
	level.lanes.erase(Vector2i(mini(a, b), maxi(a, b)))
	changed()


## Удаляет звезду с её рёбрами и снова нумерует звёзды подряд с нуля.
func remove_star(id: int) -> void:
	var removed := star_by_id(id)
	_unpair(removed)
	level.stars.erase(removed)
	var new_ids: Dictionary = {}
	for i: int in level.stars.size():
		new_ids[level.stars[i].id] = i
	for star: StarState in level.stars:
		star.id = new_ids[star.id]
		star.waypoint_target = new_ids.get(star.waypoint_target, -1)
		star.pair = new_ids.get(star.pair, -1)
	var lanes: Array[Vector2i] = []
	for lane: Vector2i in level.lanes:
		if new_ids.has(lane.x) and new_ids.has(lane.y):
			var a: int = new_ids[lane.x]
			var b: int = new_ids[lane.y]
			lanes.append(Vector2i(mini(a, b), maxi(a, b)))
	level.lanes = lanes
	for cluster: Cluster in level.clusters.duplicate():
		var kept := PackedInt32Array()
		for old: int in cluster.stars:
			if new_ids.has(old):
				kept.append(new_ids[old])
		cluster.stars = kept
		cluster.entries = Cluster.boundary(kept, lanes)
		if kept.is_empty():
			level.clusters.erase(cluster)
	drag_id = -1
	link_id = -1
	pair_source_id = -1
	changed()


## Разрывает пару телепортов: обе звезды становятся обычными.
func _unpair(star: StarState) -> void:
	if star.pair == -1:
		return
	for end: StarState in [star_by_id(star.pair), star]:
		if end != null:
			end.kind = StarState.Kind.NORMAL
			end.pair = -1


## Вызывать после любой правки уровня.
func changed() -> void:
	queue_redraw()
	level_changed.emit()


func _gui_input(event: InputEvent) -> void:
	if level == null:
		return
	var button := event as InputEventMouseButton
	if button != null:
		if button.button_index == MOUSE_BUTTON_RIGHT and button.pressed:
			var target := star_at(button.position)
			if target != -1:
				star_menu_requested.emit(target)
		elif button.button_index == MOUSE_BUTTON_LEFT and not button.pressed:
			if drag_id != -1:
				drag_id = -1
				level_changed.emit()
		elif button.button_index == MOUSE_BUTTON_LEFT:
			var hit := star_at(button.position)
			if pair_source_id != -1:
				var source := pair_source_id
				pair_source_id = -1
				if hit != -1:
					set_teleport_pair(source, hit)
			elif not button.shift_pressed:
				drag_id = hit
				link_id = -1
			elif hit != -1 and link_id == -1:
				link_id = hit
			elif hit != -1:
				var first := link_id
				link_id = -1
				toggle_lane(first, hit)
			queue_redraw()
		return
	var motion := event as InputEventMouseMotion
	if motion != null and drag_id != -1:
		star_by_id(drag_id).pos = to_map(motion.position).clamp(Vector2.ZERO, Vector2(level.size)).round()
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), BACKGROUND.darkened(0.5))
	if level == null:
		return
	var scale_factor := zoom()
	draw_rect(Rect2(to_screen(Vector2.ZERO), Vector2(level.size) * scale_factor), BACKGROUND)
	for cluster: Cluster in level.clusters:
		var inside := PackedVector2Array()
		for id: int in cluster.stars:
			inside.append(to_screen(star_by_id(id).pos))
		var outline := ClusterView.outline(inside, ClusterView.PADDING * scale_factor)
		draw_colored_polygon(outline, ClusterView.FILL)
		outline.append(outline[0])
		draw_polyline(outline, ClusterView.LINE, 1.5, true)
	for lane: Vector2i in level.lanes:
		draw_line(to_screen(star_by_id(lane.x).pos), to_screen(star_by_id(lane.y).pos), LANE_COLOR, maxf(1.0, 4.0 * scale_factor), true)
	var colors: Dictionary = {}
	var teams: Dictionary = {}
	for player: PlayerState in level.players:
		colors[player.id] = player.color
		teams[player.id] = player.team
	var font := get_theme_default_font()
	var font_size := maxi(8, roundi(FONT_SIZE * scale_factor))
	for star: StarState in level.stars:
		var center := to_screen(star.pos)
		var radius := RADII[star.size] * scale_factor
		var color: Color = colors.get(star.owner, NEUTRAL)
		draw_circle(center, radius, BACKGROUND.lerp(color, 0.35), true, -1.0, true)
		draw_circle(center, radius, color, false, maxf(1.0, 3.0 * scale_factor), true)
		var icon: Color = KIND_COLORS[star.kind]
		var thick := maxf(1.5, 4.0 * scale_factor)
		var gap := 8.0 * scale_factor
		match star.kind:
			StarState.Kind.PULSAR:  # лучи
				for i: int in 8:
					var ray := Vector2.from_angle(TAU * i / 8.0)
					draw_line(center + ray * (radius + gap * 0.5), center + ray * (radius + gap * 2.5), icon, thick, true)
			StarState.Kind.TELEPORT:  # две дуги и пунктир к паре
				for i: int in 2:
					draw_arc(center, radius + gap, PI * i, PI * i + PI * 0.7, 16, icon, thick, true)
				if star.id < star.pair:
					draw_dashed_line(center, to_screen(star_by_id(star.pair).pos), Color(icon, 0.6), thick * 0.5, gap * 2.0)
			StarState.Kind.TRAP:  # концентрические кольца
				for i: int in 2:
					draw_circle(center, radius + gap * (i + 1), icon, false, thick * 0.6, true)
			StarState.Kind.BLOCKER:  # кольцо и замок справа сверху
				var lock := center + Vector2(radius, -radius)
				var half := 12.0 * scale_factor
				draw_circle(center, radius + gap * 0.5, icon, false, thick * 0.6, true)
				draw_rect(Rect2(lock - Vector2(half, 0.0), Vector2(half * 2.0, half * 1.6)), icon)
				draw_arc(lock, half * 0.65, PI, TAU, 12, icon, thick, true)
		if star.id == link_id or star.id == pair_source_id:
			draw_circle(center, radius + 6.0, Color.WHITE, false, 2.0, true)
		var width := radius * 4.0
		draw_string(font, center + Vector2(-width / 2.0, font_size * 0.35), str(floori(star.ships)),
			HORIZONTAL_ALIGNMENT_CENTER, width, font_size, Color.WHITE)
		marks.draw_team_mark(self, teams.get(star.owner, 0), center + Vector2(radius, radius * 0.8),
				maxf(9.0, 18.0 * scale_factor))
