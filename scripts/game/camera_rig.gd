class_name CameraRig extends Camera2D
## Камера: вписывание карты, плавные зум к курсору и панорама, тряска при потере звезды.
## В тумане войны пределы камеры — прямоугольник увиденного (area), он растёт плавно.
## Команды задают цель, _process ведёт к ней; settle() переносит сразу.
## Пересчёт экран↔мир — своими формулами: они верны сразу после изменения, не дожидаясь кадра.

const ZOOM_MIN := 0.5
const ZOOM_MAX := 2.0
const ZOOM_STEP := 1.1
const PAN_SPEED := 900.0  # px экрана в секунду
const SMOOTH := 0.05  # с: постоянная времени зума и панорамы (95 % пути за 0,15 с)
const AREA_SMOOTH := 0.2  # с: то же для расширения пределов
const HUD_TOP := 60.0
const HUD_BOTTOM := 130.0
const SHAKE_TIME := 0.25
const SHAKE_PX := 2.0

var map_size: Vector2 = Vector2(1920.0, 1080.0)
var background: Background
var user_moved: bool = false  # после ручного зума/панорамы ресайз окна не перевписывает
var shake_left: float = 0.0
## px экрана справа, занятые панелью HUD (табличка игроков в бою): вписанная карта под них не заходит.
## 0 — панели нет (экран галактики).
var right_reserve: float = 0.0
var area: Rect2 = Rect2()  # увиденное в тумане; пустой — тумана нет, пределы по карте
var bounds: Rect2 = Rect2()  # то же с плавным ростом
var target_zoom: float = 1.0
var target_position: Vector2 = Vector2.ZERO
var anchor_screen: Vector2 = Vector2.ZERO
var anchor_world: Vector2 = Vector2.ZERO
var anchored: bool = false  # идёт зум к курсору: точка anchor_world держится под ним


func view_size() -> Vector2:
	return get_viewport_rect().size if is_inside_tree() else Vector2(1600.0, 900.0)


func screen_to_world(screen: Vector2) -> Vector2:
	return position + offset + (screen - view_size() / 2.0) / zoom.x


func world_to_screen(world: Vector2) -> Vector2:
	return (world - position - offset) * zoom.x + view_size() / 2.0


## Масштаб, при котором прямоугольник целиком помещается между панелями HUD.
func fit_zoom(rect: Rect2) -> float:
	var free := view_size() - Vector2(right_reserve, HUD_TOP + HUD_BOTTOM)
	return minf(minf(free.x / rect.size.x, free.y / rect.size.y), ZOOM_MAX)


## Всё открытое (без тумана — вся карта) между панелями HUD, сразу.
func fit() -> void:
	bounds = area if area.has_area() else Rect2(Vector2.ZERO, map_size)
	fly_to_fit()
	settle()


## То же плавным перелётом.
func fly_to_fit() -> void:
	var rect := area if area.has_area() else Rect2(Vector2.ZERO, map_size)
	target_zoom = fit_zoom(rect)
	# по горизонтали карта остаётся по центру и сдвигается влево, только если задевает правую панель
	var overlap := maxf(rect.size.x * target_zoom / 2.0 + right_reserve - view_size().x / 2.0, 0.0)
	target_position = rect.get_center() + Vector2(overlap, (HUD_BOTTOM - HUD_TOP) / 2.0) / target_zoom
	anchored = false
	user_moved = false


## Новая открытая область. Пока игрок не трогал камеру, она сама отъезжает вслед за областью.
func set_area(rect: Rect2) -> void:
	if rect == area:
		return
	var first := not area.has_area()
	area = rect
	if first:
		fit()
	elif not user_moved:
		fly_to_fit()


## Точка мира под курсором остаётся на месте.
func zoom_at(screen: Vector2, factor: float) -> void:
	var rect := bounds if area.has_area() else Rect2(Vector2.ZERO, map_size)
	# большую карту разрешаем отдалить до вписанного размера, даже если он меньше 0.5;
	# в тумане дальше открытой области не отъезжают
	var low := fit_zoom(rect) if area.has_area() else minf(ZOOM_MIN, fit_zoom(rect))
	anchor_screen = screen
	anchor_world = screen_to_world(screen)
	target_zoom = clampf(target_zoom * factor, low, ZOOM_MAX)
	anchored = true
	user_moved = true


func pan(world_delta: Vector2) -> void:
	var rect := bounds if area.has_area() else Rect2(Vector2.ZERO, map_size)
	var from := position if anchored else target_position
	target_position = (from + world_delta).clamp(rect.position, rect.end)
	anchored = false
	user_moved = true


## Камера сразу в цели.
func settle() -> void:
	if area.has_area():
		bounds = area
	zoom = Vector2.ONE * target_zoom
	_place(1.0)


func shake() -> void:
	shake_left = SHAKE_TIME


func _process(delta: float) -> void:
	# с Ctrl клавиша A — это «выделить всё», а не панорама
	if not Input.is_key_pressed(KEY_CTRL):
		var direction := Input.get_vector(&"pan_left", &"pan_right", &"pan_up", &"pan_down")
		if direction != Vector2.ZERO:
			pan(direction * PAN_SPEED * delta / zoom.x)
	if area.has_area() and bounds != area:
		var grow := 1.0 - exp(-delta / AREA_SMOOTH)
		bounds = Rect2(bounds.position.lerp(area.position, grow), bounds.size.lerp(area.size, grow))
		if bounds.position.distance_to(area.position) + bounds.size.distance_to(area.size) < 0.5:
			bounds = area
	var share := 1.0 - exp(-delta / SMOOTH)
	if not is_equal_approx(zoom.x, target_zoom) or anchored or position != target_position:
		var next := lerpf(zoom.x, target_zoom, share)
		zoom = Vector2.ONE * (target_zoom if absf(next - target_zoom) < 0.001 else next)
		_place(share)
	if shake_left > 0.0:
		shake_left = maxf(shake_left - delta, 0.0)
		var power := SHAKE_PX if shake_left > 0.0 else 0.0
		offset = Vector2(randf_range(-power, power), randf_range(-power, power)) / zoom.x


## Положение после смены масштаба: у зума — от точки под курсором, иначе доля share пути к цели.
func _place(share: float) -> void:
	if anchored:
		position = anchor_world - offset - (anchor_screen - view_size() / 2.0) / zoom.x
		if area.has_area():
			position = position.clamp(bounds.position, bounds.end)
		target_position = position
		anchored = not is_equal_approx(zoom.x, target_zoom)
	else:
		var next := position.lerp(target_position, share)
		position = target_position if next.distance_to(target_position) < 0.5 else next
	if background != null:
		background.scroll = position
