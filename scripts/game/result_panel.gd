class_name ResultPanel extends CanvasLayer
## Окно победы или поражения: ★ загораются по очереди, Enter — главная кнопка, R — ещё раз.
## В «Завоевании» одна кнопка — game.next_sink («К галактике» или «Итог партии»).

const STAR_DELAY := 0.45

var game: Game
var shade: ColorRect = ColorRect.new()
var title: Label = Label.new()
var summary: Label = Label.new()
var log_label: Label = Label.new()  # где лежит запись партии
var star_row: Control = Control.new()
var center: CenterContainer = CenterContainer.new()
var panel: PanelContainer = PanelContainer.new()
var next_button: Button
var lit: Array[float] = [0.0, 0.0, 0.0]  # 0..1 на каждую звезду
var tween: Tween


## 0 — поражение; победа даёт ★, ещё по одной за время и ходы.
## Правило то же, что в SaveService.record_result: цели нет — звезды нет.
static func stars_for(won: bool, time_s: float, moves: int, challenges: Dictionary) -> int:
	if not won:
		return 0
	return 1 + int(time_s <= float(challenges.get("time_s", -INF))) \
			+ int(moves <= float(challenges.get("max_moves", -INF)))


func _init(owner_game: Game) -> void:
	game = owner_game
	layer = 4
	visible = false
	shade.color = Color(0.0, 0.0, 0.0, 0.6)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.theme = Hud.make_theme(game.palette.font)
	add_child(shade)
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	shade.resized.connect(_place)
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 16)
	margin.add_child(box)
	for label: Label in [title, summary]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 44)
	box.add_child(title)
	star_row.custom_minimum_size = Vector2(360.0, 100.0)
	star_row.draw.connect(_draw_stars)
	box.add_child(star_row)
	box.add_child(summary)
	log_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	log_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY  # в пути нет пробелов для переноса
	log_label.custom_minimum_size.x = 560.0
	log_label.add_theme_font_size_override("font_size", 16)
	log_label.visible = false
	box.add_child(log_label)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	# главная кнопка — крайняя справа
	for item: Array in [["Меню", game.to_menu], ["Ещё раз (R)", game.restart]]:
		var button := Hud.make_button(item[0], item[1])
		button.visible = game.mode != SceneRouter.Mode.CONQUEST
		row.add_child(button)
	next_button = Hud.make_button("Дальше (Enter)", func() -> void: game.next_sink.call())
	row.add_child(next_button)


func open(won: bool, stars: int, time_s: float, moves: int, delay: float, winner_id: int = -1) -> void:
	title.text = "Победа!" if won else "Поражение"
	summary.text = "Время %s    Ходов: %d" % [Hud.format_time(time_s), moves]
	var sim := game.sim
	var conquest := game.mode == SceneRouter.Mode.CONQUEST
	# в завоевании команды боя служебные (нападение/защита) — их не перечисляем
	if sim.has_teams() and winner_id != -1 and not conquest:
		title.text = "Победа команды %d" % sim.team_of(winner_id)
		var lines: PackedStringArray = ["Вы победили" if won else "Вы проиграли"]
		for team: int in range(1, Balance.MAX_TEAMS + 1):
			var names: PackedStringArray = []
			for player: PlayerState in sim.players:
				if player.team == team:
					names.append(game.player_name(player.id))
			lines.append("Команда %d: %s" % [team, ", ".join(names)])
		lines.append(summary.text)
		summary.text = "\n".join(lines)
	next_button.visible = won and game.next_sink.is_valid()
	log_label.visible = game.match_log != null
	if log_label.visible:
		log_label.text = "Запись: " + ProjectSettings.globalize_path(game.match_log.path)
	if conquest:
		# итог уже записан: last_battle — об этом бое; без подготовленной атаки остаётся «Победа!»/«Поражение»
		var battle := ConquestService.last_battle
		if battle.has("captured"):
			if battle.captured:
				title.text = "Созвездие захвачено" if won else "Созвездие потеряно"
			else:
				title.text = "Созвездие удержано" if won else "Атака отбита"
		var galaxy := ConquestService.galaxy
		var over := galaxy != null and galaxy.outcome() != Galaxy.Outcome.RUNNING
		next_button.text = "Итог партии" if over else "К галактике"
		next_button.visible = true
	# без целей (случайная битва, сеть) звёзды не из чего набирать — ряд не рисуем
	star_row.visible = not game.level.challenges.is_empty()
	lit = [0.0, 0.0, 0.0]
	_place()
	# без дерева (setup до add_child) анимировать нечем
	if not is_inside_tree():
		visible = true
		return
	tween = create_tween()
	tween.tween_interval(delay)
	tween.tween_callback(func() -> void: visible = true)
	for i: int in stars:
		tween.tween_interval(STAR_DELAY)
		tween.tween_method(func(value: float) -> void:
			lit[i] = value
			star_row.queue_redraw(), 0.0, 1.0, 0.25)


## По центру экрана; на узком экране — в поле слева от боевой панели: итоговая таблица видна.
func _place() -> void:
	center.offset_right = -2.0 * game.hud.center_shift(panel.get_combined_minimum_size().x)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	var key := event as InputEventKey
	# не ui_accept: в нём есть Space, а им ставят паузу — партия перезапускалась бы случайно
	if key != null and key.pressed and not key.echo and key.keycode in [KEY_ENTER, KEY_KP_ENTER]:
		if next_button.visible:
			game.next_sink.call()
		else:
			game.restart()
	elif event.is_action_pressed(&"restart"):
		game.restart()
	else:
		return
	get_viewport().set_input_as_handled()


func _draw_stars() -> void:
	for i: int in 3:
		var center := Vector2(star_row.size.x / 2.0 + (i - 1) * 110.0, star_row.size.y / 2.0)
		var radius := 40.0 * (1.0 + sin(lit[i] * PI) * 0.35)
		var points := PackedVector2Array()
		for p: int in 10:
			points.append(center + Vector2.from_angle(-PI / 2.0 + TAU * p / 10.0) * radius * (1.0 if p % 2 == 0 else 0.45))
		star_row.draw_colored_polygon(points, Color(0.25, 0.28, 0.36).lerp(Color("#ffca28"), lit[i]))
		points.append(points[0])
		star_row.draw_polyline(points, Color(1.0, 1.0, 1.0, 0.35 + lit[i] * 0.5), 2.0, true)
