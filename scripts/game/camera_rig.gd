class_name CameraRig extends Camera2D
## Камера: вписывание карты, зум к курсору, панорама, тряска при потере звезды.
## Пересчёт экран↔мир — своими формулами: они верны сразу после изменения, не дожидаясь кадра.

const ZOOM_MIN := 0.5
const ZOOM_MAX := 2.0
const ZOOM_STEP := 1.1
const PAN_SPEED := 900.0  # px экрана в секунду
const HUD_TOP := 60.0
const HUD_BOTTOM := 130.0
const SHAKE_TIME := 0.25
const SHAKE_PX := 2.0

var map_size: Vector2 = Vector2(1920.0, 1080.0)
var background: Background
var user_moved: bool = false  # после ручного зума/панорамы ресайз окна не перевписывает
var shake_left: float = 0.0


func view_size() -> Vector2:
	return get_viewport_rect().size if is_inside_tree() else Vector2(1600.0, 900.0)


func screen_to_world(screen: Vector2) -> Vector2:
	return position + offset + (screen - view_size() / 2.0) / zoom.x


func world_to_screen(world: Vector2) -> Vector2:
	return (world - position - offset) * zoom.x + view_size() / 2.0


## Вся карта между верхней и нижней панелями HUD.
func fit() -> void:
	var free := view_size() - Vector2(0.0, HUD_TOP + HUD_BOTTOM)
	var scale_to_fit := minf(minf(free.x / map_size.x, free.y / map_size.y), ZOOM_MAX)
	zoom = Vector2.ONE * scale_to_fit
	position = map_size / 2.0 + Vector2(0.0, (HUD_BOTTOM - HUD_TOP) / 2.0 / scale_to_fit)
	user_moved = false
	_sync_background()


## Точка мира под курсором остаётся на месте.
func zoom_at(screen: Vector2, factor: float) -> void:
	var anchor := screen_to_world(screen)
	var free := view_size() - Vector2(0.0, HUD_TOP + HUD_BOTTOM)
	# большую карту разрешаем отдалить до вписанного размера, даже если он меньше 0.5
	var low := minf(ZOOM_MIN, minf(free.x / map_size.x, free.y / map_size.y))
	zoom = Vector2.ONE * clampf(zoom.x * factor, low, ZOOM_MAX)
	position = anchor - offset - (screen - view_size() / 2.0) / zoom.x
	user_moved = true
	_sync_background()


func pan(world_delta: Vector2) -> void:
	position = (position + world_delta).clamp(Vector2.ZERO, map_size)
	user_moved = true
	_sync_background()


func shake() -> void:
	shake_left = SHAKE_TIME


func _process(delta: float) -> void:
	# с Ctrl клавиша A — это «выделить всё», а не панорама
	if not Input.is_key_pressed(KEY_CTRL):
		var direction := Input.get_vector(&"pan_left", &"pan_right", &"pan_up", &"pan_down")
		if direction != Vector2.ZERO:
			pan(direction * PAN_SPEED * delta / zoom.x)
	if shake_left > 0.0:
		shake_left = maxf(shake_left - delta, 0.0)
		var power := SHAKE_PX if shake_left > 0.0 else 0.0
		offset = Vector2(randf_range(-power, power), randf_range(-power, power)) / zoom.x


func _sync_background() -> void:
	if background != null:
		background.scroll = position
