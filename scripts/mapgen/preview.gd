class_name MapPreview extends Control
## Предпросмотр уровня и ручная правка: перетаскивание звезды, Shift+клик по двум звёздам —
## ребро, ПКМ по звезде — запрос меню.

signal level_changed
signal star_menu_requested(star_id: int)

const BACKGROUND := Color("#0b0e1a")
const NEUTRAL := Color("#9e9e9e")
const LANE_COLOR := Color(1.0, 1.0, 1.0, 0.25)
const RADII: Array[float] = [22.0, 28.0, 34.0, 42.0]  # S..XL, px карты
const FONT_SIZE := 28  # px карты

var level: LevelData = null:
	set(value):
		level = value
		drag_id = -1
		link_id = -1
		queue_redraw()

var drag_id: int = -1  # перетаскиваемая звезда
var link_id: int = -1  # первая звезда пары Shift+клик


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
	else:
		level.lanes.append(lane)
		level.lanes.sort()
	changed()


## Удаляет звезду с её рёбрами и снова нумерует звёзды подряд с нуля.
func remove_star(id: int) -> void:
	level.stars.erase(star_by_id(id))
	var new_ids: Dictionary = {}
	for i: int in level.stars.size():
		new_ids[level.stars[i].id] = i
	for star: StarState in level.stars:
		star.id = new_ids[star.id]
		star.waypoint_target = new_ids.get(star.waypoint_target, -1)
	var lanes: Array[Vector2i] = []
	for lane: Vector2i in level.lanes:
		if new_ids.has(lane.x) and new_ids.has(lane.y):
			var a: int = new_ids[lane.x]
			var b: int = new_ids[lane.y]
			lanes.append(Vector2i(mini(a, b), maxi(a, b)))
	level.lanes = lanes
	drag_id = -1
	link_id = -1
	changed()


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
			if not button.shift_pressed:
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
	for lane: Vector2i in level.lanes:
		draw_line(to_screen(star_by_id(lane.x).pos), to_screen(star_by_id(lane.y).pos), LANE_COLOR, maxf(1.0, 4.0 * scale_factor), true)
	var colors: Dictionary = {}
	for player: PlayerState in level.players:
		colors[player.id] = player.color
	var font := get_theme_default_font()
	var font_size := maxi(8, roundi(FONT_SIZE * scale_factor))
	for star: StarState in level.stars:
		var center := to_screen(star.pos)
		var radius := RADII[star.size] * scale_factor
		var color: Color = colors.get(star.owner, NEUTRAL)
		draw_circle(center, radius, BACKGROUND.lerp(color, 0.35), true, -1.0, true)
		draw_circle(center, radius, color, false, maxf(1.0, 3.0 * scale_factor), true)
		if star.id == link_id:
			draw_circle(center, radius + 6.0, Color.WHITE, false, 2.0, true)
		var width := radius * 4.0
		draw_string(font, center + Vector2(-width / 2.0, font_size * 0.35), str(floori(star.ships)),
			HORIZONTAL_ALIGNMENT_CENTER, width, font_size, Color.WHITE)
