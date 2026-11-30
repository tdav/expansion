extends Node
## Основа сцены обучающего видео. Запуск (с рендером, из build_video.ps1):
##   godot --path . --fixed-fps 15 --write-movie <out.avi> \
##       -s tools/run_node.gd -- res://tools/video/scenes/cNN.gd
## Наследник задаёт id и название главы и переопределяет play(). Длина записи берётся из
## тайминга озвучки build/video/audio/<id>.json, действия привязываются к абзацам через at().
## Мышь и клавиши идут в настоящий InputController игры, поэтому на экране то же, что видит игрок.

const FPS := 15.0
const LEAD := 1.5  # с до начала речи: за это время виден заголовок главы (то же число в build_video.ps1)
const TAIL := 0.5  # с после речи
const GAME := preload("res://scenes/game/Game.tscn")
const FONT := preload("res://assets/fonts/Exo2-Variable.ttf")
const LEVELS := "res://tools/video/levels/"
const AUDIO := "res://build/video/audio/"
const SCREEN := Vector2(1600.0, 900.0)
const ACCENT := Color("#ffd54f")
const PANEL := Color(0.035, 0.047, 0.09, 0.88)

var id: String = ""
var heading: String = ""  # пусто — без заголовка (титры)
var duration: float = 8.0
var paragraphs: Array[Vector2] = []  # начало и конец абзаца в секундах видео
var game: Game
var screen: Control  # экран меню вместо партии
var painter: Control = Control.new()
var cursor: Vector2 = Vector2(800.0, 700.0)
var cursor_visible: bool = true
var mouse_mask: int = 0
var mouse_tag: String = ""
var marks: Array[Dictionary] = []  # {"target", "label", "until"}
var ripples: Array[Dictionary] = []  # {"pos", "at"}
var caption_text: String = ""
var caption_until: float = 0.0
var key_text: String = ""
var key_until: float = 0.0


func _ready() -> void:
	SettingsService.master_volume = 0.0  # звук в видео накладывает ffmpeg
	SettingsService.colorblind = false
	SettingsService.skin = &"default"
	SettingsService.fullscreen = false
	SettingsService.ui_scale = 1.0
	SettingsService.player_name = "Игрок"
	SettingsService.last_server = ""
	AudioService.set_bus_volume_db(&"Master", -80.0)
	# кадр 1920×1080 (override.cfg от build_video.ps1) при прежней раскладке интерфейса 1600×900
	get_tree().root.content_scale_factor = get_tree().root.content_scale_size.x / SCREEN.x

	var path := AUDIO + id + ".json"
	if FileAccess.file_exists(path):
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		duration = LEAD + float(data["duration"]) + TAIL
		for sentence: Dictionary in data["sentences"]:
			var number := int(sentence["p"])
			if number == paragraphs.size():
				paragraphs.append(Vector2(LEAD + float(sentence["start"]), 0.0))
			paragraphs[number].y = LEAD + float(sentence["end"])

	var layer := CanvasLayer.new()
	layer.layer = 20
	add_child(layer)
	painter.set_anchors_preset(Control.PRESET_FULL_RECT)
	painter.mouse_filter = Control.MOUSE_FILTER_IGNORE
	painter.draw.connect(_paint)
	layer.add_child(painter)
	play()


## Переопределяется сценой главы.
func play() -> void:
	pass


func _process(_delta: float) -> void:
	painter.queue_redraw()
	if now() >= duration:
		print("VIDEO %s: %.1f с" % [id, duration])
		get_tree().quit()


## Время в видео: Movie Maker пишет каждый кадр с самого запуска.
func now() -> float:
	return Engine.get_process_frames() / FPS


func wait_until(time: float) -> void:
	while now() < time:
		await get_tree().process_frame


func wait(seconds: float) -> void:
	await wait_until(now() + seconds)


## Ждать момента речи: абзац и доля его длины.
func at(paragraph: int, part: float = 0.0) -> void:
	var span := paragraphs[paragraph]
	var time := lerpf(span.x, span.y, part)
	if now() > time + 1.0:
		print("VIDEO %s: действие абзаца %d опаздывает на %.1f с" % [id, paragraph, now() - time])
	await wait_until(time)


## Новая партия на демо-уровне; прежняя удаляется вместе с подсветками.
func open_level(level_name: String) -> void:
	var loaded := LevelIO.load_file(LEVELS + level_name + ".json")
	if not loaded["ok"]:
		push_error("VIDEO: уровень %s: %s" % [level_name, loaded["errors"]])
		get_tree().quit(1)
		return
	open_game(loaded["level"])


## То же для готового уровня (например, из генератора); options — как у Game.setup.
func open_game(level: LevelData, options: Dictionary = {}) -> void:
	_close()
	game = GAME.instantiate()
	# в логе сборки видно каждый приказ игрока: промах сцены заметен без просмотра кадров
	var current := game
	current.command_sink = func(cmd: Dictionary) -> bool:
		var accepted: bool = current.sim.apply_command(cmd)
		print("VIDEO %s %.1f приказ %s %s" % [id, now(), cmd, "принят" if accepted else "отклонён"])
		return accepted
	game.setup(level, SceneRouter.Mode.RANDOM, options.merged({"local_player_id": 1}))
	add_child(game)
	# настоящие мышь и клавиатура не должны вмешиваться в запись
	game.input_controller.set_process_unhandled_input(false)
	game.camera.set_process(false)
	_motion(Vector2.ZERO)


func open_screen(path: String) -> void:
	_close()
	screen = (load(path) as PackedScene).instantiate()
	add_child(screen)


func star(star_id: int) -> StarState:
	return game.sim.star_by_id(star_id)


## Приказ противника — без курсора.
func enemy_send(src: int, dst: int, pct: float = 1.0) -> void:
	var cmd := {"t": "send", "p": star(src).owner, "src": [src], "dst": dst, "pct": pct}
	if not game.sim.apply_command(cmd):
		print("VIDEO %s: приказ противника отклонён: %s" % [id, cmd])


## Экранные координаты цели: id звезды, точка мира (Vector2) или кнопка/узел интерфейса.
func spot(target: Variant) -> Vector2:
	if target is int:
		return game.camera.world_to_screen(star(target as int).pos)
	if target is Vector2:
		return game.camera.world_to_screen(target as Vector2) if game != null else target as Vector2
	return (target as Control).get_global_rect().get_center()


func move(target: Variant, seconds: float = 0.7) -> void:
	var from := cursor
	var start := now()
	while now() < start + seconds:
		var part := smoothstep(0.0, 1.0, (now() - start + 1.0 / FPS) / seconds)
		_motion(from.lerp(spot(target), part) - cursor)
		await get_tree().process_frame
	_motion(spot(target) - cursor)


func press(button: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false, double: bool = false) -> void:
	mouse_mask |= 1 << (button - 1)
	mouse_tag = "ПКМ" if button == MOUSE_BUTTON_RIGHT else ("СКМ" if button == MOUSE_BUTTON_MIDDLE else "ЛКМ")
	if shift:
		mouse_tag = "Shift + " + mouse_tag
	if double:
		mouse_tag = "Двойной щелчок"
	ripples.append({"pos": cursor, "at": now()})
	_button(button, true, shift, double)


func release(button: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	mouse_mask &= ~(1 << (button - 1))
	_button(button, false, shift, false)


func click(target: Variant, button: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	await move(target)
	press(button, shift)
	await wait(0.25)
	release(button, shift)
	await wait(0.35)
	mouse_tag = ""


func double_click(target: Variant) -> void:
	await move(target)
	press(MOUSE_BUTTON_LEFT, false, true)
	await wait(0.25)
	release()
	await wait(0.6)
	mouse_tag = ""


func drag(from: Variant, to: Variant, button: MouseButton = MOUSE_BUTTON_LEFT, seconds: float = 1.2) -> void:
	await move(from)
	press(button)
	await wait(0.25)
	await move(to, seconds)
	await wait(0.4)
	release(button)
	await wait(0.2)
	mouse_tag = ""


## Нажатие игрового действия из InputMap с табличкой клавиши на экране.
func key(action: StringName, label: String, seconds: float = 1.6) -> void:
	show_key(label, seconds)
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	game.input_controller.handle(event)


func wheel(up: bool, shift: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_WHEEL_UP if up else MOUSE_BUTTON_WHEEL_DOWN
	event.pressed = true
	event.factor = 1.0
	event.shift_pressed = shift
	event.position = cursor
	show_key(("Shift + " if shift else "") + "Колесо мыши " + ("вверх" if up else "вниз"), 1.2)
	game.input_controller.handle(event)


## Жёлтая рамка вокруг звезды, прямоугольника мира (Rect2) или элемента интерфейса.
func mark(target: Variant, seconds: float, label: String = "") -> void:
	marks.append({"target": target, "label": label, "until": now() + seconds})


func caption(text: String, seconds: float) -> void:
	caption_text = text
	caption_until = now() + seconds


func show_key(text: String, seconds: float = 1.6) -> void:
	key_text = text
	key_until = now() + seconds


## Кнопка экрана меню по началу надписи.
func find_button(text: String) -> Button:
	for node: Node in screen.find_children("*", "Button", true, false):
		var button := node as Button
		if button.text.begins_with(text) and button.is_visible_in_tree():
			return button
	push_error("VIDEO: нет кнопки «%s»" % text)
	return null


func _close() -> void:
	marks.clear()
	caption_text = ""
	mouse_mask = 0
	mouse_tag = ""
	for node: Node in [game, screen]:
		if node != null:
			remove_child(node)
			node.queue_free()
	game = null
	screen = null


func _motion(relative: Vector2) -> void:
	cursor += relative
	if game == null:
		return
	var event := InputEventMouseMotion.new()
	event.position = cursor
	event.relative = relative
	event.button_mask = mouse_mask as MouseButtonMask
	game.input_controller.handle(event)


func _button(button: MouseButton, pressed: bool, shift: bool, double: bool) -> void:
	if game == null:
		return
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	event.shift_pressed = shift
	event.double_click = double
	event.position = cursor
	game.input_controller.handle(event)


func _paint() -> void:
	var time := now()
	var pulse := 0.5 + 0.5 * sin(time * 6.0)
	for item: Dictionary in marks:
		if time > float(item["until"]):
			continue
		var target: Variant = item["target"]
		var rect := Rect2()
		if target is int:
			if game == null:
				continue
			var radius: float = (StarView.RADII[star(target as int).size] + 22.0) * game.camera.zoom.x
			rect = Rect2(spot(target), Vector2.ZERO).grow(radius)
		elif target is Rect2:
			var world: Rect2 = target
			rect = Rect2(spot(world.position), world.size * game.camera.zoom.x)
		elif is_instance_valid(target):
			rect = (target as Control).get_global_rect()
		else:
			continue
		_box(rect.grow(4.0 + 5.0 * pulse), Color(0, 0, 0, 0), ACCENT, 3.0)
		var label: String = item["label"]
		if not label.is_empty():
			var wide := FONT.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, 22).x
			var place := Vector2(rect.get_center().x - wide / 2.0, rect.end.y + 40.0)
			place.x = clampf(place.x, 14.0, SCREEN.x - wide - 14.0)  # у боевой панели подпись не уходит за край
			# под курсором игра рисует тултип — тогда подпись уходит наверх
			if place.y > SCREEN.y - 140.0 or (game != null and rect.has_point(cursor)):
				place.y = rect.position.y - 22.0
			_box(Rect2(place - Vector2(10.0, 24.0), Vector2(wide + 20.0, 33.0)), PANEL, ACCENT, 1.0)
			painter.draw_string(FONT, place, label, HORIZONTAL_ALIGNMENT_LEFT, -1, 22, ACCENT)
	if time < caption_until:
		_banner(caption_text, 90.0, 28, Color.WHITE)
	if time < key_until:
		_banner(key_text, SCREEN.y - 175.0, 30, ACCENT)
	for ripple: Dictionary in ripples:
		var age := time - float(ripple["at"])
		if age < 0.6:
			painter.draw_arc(ripple["pos"], 12.0 + age * 70.0, 0.0, TAU, 40, Color(ACCENT, 1.0 - age / 0.6), 3.0, true)
	if cursor_visible:
		var shape := PackedVector2Array([Vector2(0, 0), Vector2(0, 28), Vector2(7, 22), Vector2(12, 33),
				Vector2(18, 30), Vector2(13, 20), Vector2(22, 20)])
		for i: int in shape.size():
			shape[i] = shape[i] * 1.15 + cursor
		painter.draw_colored_polygon(shape, Color.WHITE)
		shape.append(shape[0])
		painter.draw_polyline(shape, Color.BLACK, 2.0, true)
		if not mouse_tag.is_empty():
			var wide := FONT.get_string_size(mouse_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 20).x
			var place := cursor + Vector2(30.0, 46.0)
			_box(Rect2(place - Vector2(8.0, 21.0), Vector2(wide + 16.0, 29.0)), PANEL, ACCENT, 1.0)
			painter.draw_string(FONT, place, mouse_tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 20, Color.WHITE)
	if not heading.is_empty() and time < LEAD + 1.5:
		var alpha := clampf(LEAD + 1.5 - time, 0.0, 1.0)
		painter.draw_rect(Rect2(0.0, 350.0, SCREEN.x, 170.0), Color(PANEL, 0.93 * alpha))
		painter.draw_string(FONT, Vector2(0.0, 405.0), "Глава %d" % id.substr(1).to_int(),
				HORIZONTAL_ALIGNMENT_CENTER, SCREEN.x, 28, Color(ACCENT, alpha))
		painter.draw_string(FONT, Vector2(0.0, 480.0), heading, HORIZONTAL_ALIGNMENT_CENTER, SCREEN.x, 62,
				Color(1, 1, 1, alpha))


func _banner(text: String, top: float, size: int, color: Color) -> void:
	var wide := FONT.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var left := (SCREEN.x - wide) / 2.0
	_box(Rect2(left - 18.0, top, wide + 36.0, size + 22.0), PANEL, Color(color, 0.5), 1.0)
	painter.draw_string(FONT, Vector2(left, top + size + 6.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


func _box(rect: Rect2, fill: Color, border: Color, width: float) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(int(width))
	style.set_corner_radius_all(10)
	painter.draw_style_box(style, rect)
