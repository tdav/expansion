class_name Hud extends CanvasLayer
## Боевая панель в правом верхнем углу: партия, флот, игроки, силы (макет W30). Слева и внизу — только карта.
## Плюс надпись паузы и тултип звезды. Мышь над панелью до карты не доходит, кроме движения: рамка
## и перетаскивание карты, заехавшие на панель, не замирают.

const WIDTH := 264.0
const MARGIN := 12.0  # px до края экрана; столько же от панели до вписанной карты
const PAD := 8
const FONT_SIZE := 17
const CAPTION_SIZE := 14
## Панель выше этой доли экрана становится компактной: меньше отступы, строки таблицы и полоса сил.
const MAX_SHARE := 0.75
const INK := Color(0.035, 0.047, 0.09)
const INK_LUMINANCE := 0.19  # фон светлее — тёмный текст контрастнее белого (WCAG)

var game: Game
var root: Control = Control.new()
var panel: PanelContainer = PanelContainer.new()
var panel_style: StyleBoxFlat = StyleBoxFlat.new()
var box: VBoxContainer = VBoxContainer.new()
var title_label: Label
var menu_button: Button
var timer_label: Label
var time_goal_label: Label  # цели нет — null
var moves_label: Label
var moves_goal_label: Label
var speed_label: Label  # скорость выбрана перед боем: только подпись, без ползунка
var send_button: Button
var paused_label: Label
var forces: Control = Control.new()
var scoreboard: Scoreboard = Scoreboard.new()
var compact: bool = false
var tooltip: PanelContainer = PanelContainer.new()
var tooltip_label: Label
var tooltip_star_id: int = -1  # id звезды, чей тултип сейчас на экране; -1 — тултипа нет


static func make_theme(font: Font) -> Theme:
	var theme := Theme.new()
	theme.default_font = font
	theme.default_font_size = 20
	return theme


## focus_mode NONE: иначе Space «нажимал» бы последнюю кнопку вместо паузы.
static func make_button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(func() -> void:
		Events.ui_click.emit()
		action.call())
	return button


static func format_time(seconds: float) -> String:
	return "%02d:%02d" % [int(seconds) / 60, int(seconds) % 60]


func _init(owner_game: Game) -> void:
	game = owner_game
	root.theme = make_theme(game.palette.font)
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	panel_style.bg_color = Scoreboard.BACK
	panel_style.set_corner_radius_all(6)
	panel_style.set_content_margin_all(PAD)
	panel.add_theme_stylebox_override("panel", panel_style)
	panel.theme = make_theme(game.palette.font)
	panel.theme.default_font_size = FONT_SIZE
	panel.custom_minimum_size.x = WIDTH
	panel.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	panel.offset_left = -MARGIN - WIDTH
	panel.offset_right = -MARGIN
	panel.offset_top = MARGIN
	panel.offset_bottom = MARGIN
	panel.gui_input.connect(_on_panel_input)
	root.add_child(panel)
	game.camera.right_reserve = WIDTH + MARGIN * 2.0
	panel.add_child(box)

	var head := HBoxContainer.new()
	box.add_child(head)
	title_label = _label(head, game.level.name)
	title_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	# Длинное название сначала мельчает до кегля подписей, только потом обрезается. Высота — по кнопке
	# «Меню» (FILL): по своей минимальной высоте Label всегда взял бы наименьший кегль.
	title_label.size_flags_vertical = Control.SIZE_FILL
	title_label.resize_font_to_fit = true
	title_label.minimum_font_size = CAPTION_SIZE
	title_label.maximum_font_size = FONT_SIZE
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	title_label.mouse_filter = Control.MOUSE_FILTER_PASS  # иначе подсказка с полным названием не появится
	title_label.tooltip_text = game.level.name
	menu_button = make_button("Меню", func() -> void: game.set_paused(true, true))
	menu_button.mouse_filter = Control.MOUSE_FILTER_PASS
	for state: Array in [["normal", 0.1], ["hover", 0.2], ["pressed", 0.28]]:
		menu_button.add_theme_stylebox_override(state[0], _button_style(Color(Scoreboard.TEXT, state[1])))
	head.add_child(menu_button)

	var challenges := game.level.challenges
	_caption("Партия")
	timer_label = _value("Время")
	if challenges.has("time_s"):
		time_goal_label = _goal(timer_label, format_time(challenges["time_s"]))
	moves_label = _value("Ходы")
	if challenges.has("max_moves"):
		moves_goal_label = _goal(moves_label, str(int(challenges["max_moves"])))
	speed_label = _value("Скорость")

	_caption("Флот")
	var row := HBoxContainer.new()
	box.add_child(row)
	var send_title := _label(row, "Отправка (1–4)")
	send_title.add_theme_color_override("font_color", Scoreboard.DIM)
	send_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	send_button = make_button("", func() -> void:
		game.send_pct = Balance.SEND_PCTS[(Balance.SEND_PCTS.find(game.send_pct) + 1) % Balance.SEND_PCTS.size()])
	send_button.mouse_filter = Control.MOUSE_FILTER_PASS
	send_button.custom_minimum_size.x = 76.0
	send_button.tooltip_text = "Доля кораблей при отправке: клавиши 1–4 или щелчок"
	var own := game.palette.color_of(game.local_player_id)
	for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
		var fill := Color(INK.lerp(own, 0.85 if state == "normal" else 1.0), 1.0)
		send_button.add_theme_stylebox_override(state, _button_style(fill))
		var ink := INK if fill.srgb_to_linear().get_luminance() > INK_LUMINANCE else Color.WHITE
		send_button.add_theme_color_override("font_%scolor" % ("" if state == "normal" else state + "_"), ink)
	row.add_child(send_button)

	scoreboard.setup(game)
	box.add_child(scoreboard)

	_caption("Силы")
	forces.mouse_filter = Control.MOUSE_FILTER_IGNORE
	forces.draw.connect(_draw_forces)
	scoreboard.changed.connect(forces.queue_redraw)
	box.add_child(forces)
	_set_compact(false)

	paused_label = _label(root, "ПАУЗА — Space, чтобы продолжить")
	paused_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 70)
	paused_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	paused_label.add_theme_font_size_override("font_size", 30)
	paused_label.visible = false

	tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tooltip.visible = false
	root.add_child(tooltip)
	tooltip_label = _label(tooltip, "")
	tooltip_label.add_theme_font_size_override("font_size", 17)
	root.resized.connect(_layout)


func _ready() -> void:
	_layout()


## Панель вписана в экран, надпись паузы — в поле слева от неё.
func _layout() -> void:
	_set_compact(false)
	_set_compact(panel.get_combined_minimum_size().y > root.size.y * MAX_SHARE)
	var half := paused_label.get_combined_minimum_size().x / 2.0
	var shift := center_shift(half * 2.0)
	paused_label.offset_left = -half - shift
	paused_label.offset_right = half - shift


func _set_compact(on: bool) -> void:
	compact = on
	box.add_theme_constant_override("separation", 0 if on else 4)
	panel_style.content_margin_top = 4.0 if on else PAD
	panel_style.content_margin_bottom = panel_style.content_margin_top
	scoreboard.set_row(Scoreboard.ROW_COMPACT if on else Scoreboard.ROW)
	forces.custom_minimum_size.y = 16.0 if on else 22.0


## На сколько сдвинуть влево блок ширины width, стоящий по центру экрана, чтобы он не зашёл на панель.
func center_shift(width: float) -> float:
	return maxf(width / 2.0 + game.camera.right_reserve - game.camera.view_size().x / 2.0, 0.0)


## Точка экрана под панелью: звёзд там для мыши нет.
func covers(screen: Vector2) -> bool:
	return panel.is_inside_tree() and panel.get_global_rect().has_point(screen)


## Место для прямоугольника: задевает панель — вплотную левее неё.
func keep_clear(rect: Rect2) -> Vector2:
	var taken := panel.get_global_rect().grow(6.0)
	if panel.is_inside_tree() and rect.intersects(taken):
		return Vector2(taken.position.x - rect.size.x, rect.position.y)
	return rect.position


## Движение мыши идёт дальше, в управление картой; щелчки панель оставляет себе.
func _on_panel_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		game.input_controller.handle(event.xformed_by(panel.get_global_transform()))


func refresh() -> void:
	var sim := game.sim
	timer_label.text = format_time(sim.elapsed)
	moves_label.text = str(sim.moves_of(game.local_player_id))
	send_button.text = "%d%%" % roundi(game.send_pct * 100.0)
	speed_label.text = Balance.GAME_SPEED_TITLES[Balance.speed_index(sim.game_speed)]
	paused_label.visible = game.state == Game.State.PAUSED and not game.pause_menu.visible

	var star := sim.star_by_id(game.input_controller.hovered)
	tooltip.visible = star != null and game.state != Game.State.VICTORY and game.state != Game.State.DEFEAT \
			and game.upgrade_menu.star_id == -1 and not game.pause_menu.visible
	tooltip_star_id = star.id if tooltip.visible else -1
	if not tooltip.visible:
		return
	tooltip_label.text = tooltip_text_for(star)
	tooltip.reset_size()
	var anchor := game.camera.world_to_screen(star.pos)
	var shift := (StarView.RADII[star.size] + 16.0) * game.camera.zoom.x
	var spot := anchor + Vector2(shift, shift * 0.4)
	var view := game.camera.view_size()
	if spot.y + tooltip.size.y > view.y:
		spot.y = anchor.y - shift - tooltip.size.y
	if spot.x + tooltip.size.x > view.x or keep_clear(Rect2(spot, tooltip.size)) != spot:
		spot.x = anchor.x - shift - tooltip.size.x
	tooltip.position = keep_clear(Rect2(spot, tooltip.size))


## Текст тултипа звезды на текущий момент партии. У особой звезды вторая и третья строки —
## тип с таймером и правило типа.
func tooltip_text_for(star: StarState) -> String:
	var sim := game.sim
	var bonus := 1.0
	for player: PlayerState in sim.players:
		if player.id == star.owner:
			bonus = player.prod_bonus
	var lines: PackedStringArray = [star.name if not star.name.is_empty() \
			else "Звезда %s" % StarState.SIZE_NAMES[star.size]]
	if sim.are_allies(star.owner, game.local_player_id):
		lines.append("Союзник: %s" % game.player_name(star.owner))
	if game.fog != null and not game.fog.is_visible(star.id):
		# сейчас звезду не видно: только рельеф карты
		if star.kind != StarState.Kind.NORMAL:
			lines.append(["", "Пульсар", "Телепорт", "Ловушка", "Блокиратор"][star.kind])
		lines.append("Корабли: ?")
		return "\n".join(lines)
	match star.kind:
		StarState.Kind.PULSAR:
			lines.append("Пульсар: импульс через %d с" % ceili(Balance.pulsar_time_to_pulse(star, sim.view_time())))
			lines.append("Бьёт всех рядом: −%d%% кораблей" % roundi(Balance.PULSAR_LOSS * 100.0))
		StarState.Kind.TELEPORT:
			lines.append("Телепорт")
			lines.append("Мгновенный проход к паре, если обе ваши%s" % (" или союзные" if sim.has_teams() else ""))
		StarState.Kind.TRAP:
			lines.append("Ловушка")
			var slow := str(snappedf(1.0 / Balance.TRAP_SPEED_MULT, 0.1)).trim_suffix(".0")
			lines.append("Корабли на её маршрутах летят медленнее в %s раза" % slow)
		StarState.Kind.BLOCKER:
			var open := Balance.blocker_open(star, sim.view_time())
			lines.append("Блокиратор: %s через %d с" % ["открыт, закроется" if open else "закрыт, откроется",
					ceili(Balance.blocker_time_to_change(star, sim.view_time()))])
			lines.append("Пока закрыт, по его маршрутам не отправить")
	var kinds: Array[String] = ["нет", "щит", "производство"]
	var upgrade := kinds[star.upgrade] + (" %d" % star.upgrade_level if star.upgrade_level > 0 else "")
	lines.append("Корабли: %d / %d" % [floori(star.ships), int(Balance.cap(star))])
	lines.append("Прирост: %.1f/с" % Balance.production(star, bonus * sim.cluster_mult(star)))
	lines.append("Апгрейд: %s" % upgrade)
	var cluster: Cluster = sim.cluster_by_star.get(star.id)
	if cluster != null:
		lines.append("Кластер: %d звёзд, входов: %d; бонус +%d %% владельцу всех звёзд" % [
				cluster.stars.size(), cluster.entries.size(), roundi(Balance.CLUSTER_PROD_BONUS * 100.0)])
	return "\n".join(lines)


## Корабли игрока на звёздах и в полёте.
func ships_of(player_id: int) -> int:
	var total := 0
	for star: StarState in game.sim.stars:
		if star.owner == player_id:
			total += floori(star.ships)
	for fleet: FleetState in game.sim.fleets:
		if fleet.owner == player_id:
			total += fleet.count
	return total


## Под туманом вместо полосы: доля противников выдала бы скрытое, поэтому только счёт своих и союзников.
## Без тумана — пустая строка.
func forces_text() -> String:
	if game.fog == null:
		return ""
	var mine := 0
	for row: Dictionary in scoreboard.rows():
		mine += int(row["ships"])
	return "ваши: %d · остальные: ?" % mine if game.sim.team_of(game.local_player_id) == 0 \
			else "ваша команда: %d · противники: ?" % mine


## Наибольший кегль, при котором строка помещается в ширину.
func fit_size(text: String, width: float) -> int:
	var size := FONT_SIZE
	while size > 8 and game.palette.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x > width:
		size -= 1
	return size


## Доля кораблей каждого игрока; в командной партии полоса делится на команды, внутри — игроки.
## Числа — из строк таблички, поэтому и перерисовка вместе с ней.
func _draw_forces() -> void:
	var height := forces.size.y
	var team := game.sim.team_of(game.local_player_id)
	var rows := scoreboard.rows()
	var text := forces_text()
	if not text.is_empty():
		game.palette.draw_team_mark(forces, team, Vector2(8.0, height / 2.0), 7.0)
		var left := 0.0 if team == 0 else 20.0
		var size := fit_size(text, forces.size.x - left)
		forces.draw_string(game.palette.font, Vector2(left, height / 2.0 + size * 0.36), text,
				HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, game.palette.color_of(game.local_player_id).lightened(0.4))
		return
	rows = rows.duplicate()
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return [a["team"], a["id"]] < [b["team"], b["id"]])
	var sum := 0
	for row: Dictionary in rows:
		sum += int(row["ships"])
	var x := 0.0
	var blocks: Dictionary = {}  # команда -> x начала её части полосы
	for row: Dictionary in rows:
		var id: int = row["id"]
		var width: float = forces.size.x * float(row["ships"]) / maxf(sum, 1.0)
		if not blocks.has(row["team"]):
			blocks[row["team"]] = x
		forces.draw_rect(Rect2(x, 0.0, width, height), game.palette.color_of(id))
		if game.palette.colorblind and width > height:
			forces.draw_circle(Vector2(x + width / 2.0, height / 2.0), height * 0.45, Color(0, 0, 0, 0.6))
			game.palette.draw_mark(forces, id, Vector2(x + width / 2.0, height / 2.0), height * 0.28)
		x += width
	for block: int in blocks:
		if block == 0 or not rows.any(
				func(r: Dictionary) -> bool: return r["team"] == block and int(r["ships"]) > 0):
			continue
		var from: float = blocks[block]
		if from > 0.0:
			forces.draw_rect(Rect2(from - 3.0, -3.0, 6.0, height + 6.0), Color.WHITE)
		game.palette.draw_team_mark(forces, block, Vector2(from + height * 0.5, height / 2.0), height * 0.5)


## Подпись группы с чертой до правого края.
func _caption(text: String) -> void:
	var row := HBoxContainer.new()
	box.add_child(row)
	var label := _label(row, text)
	label.add_theme_font_size_override("font_size", CAPTION_SIZE)
	label.add_theme_color_override("font_color", Scoreboard.DIM)
	var line := ColorRect.new()
	line.color = Scoreboard.LINE
	line.custom_minimum_size.y = Scoreboard.LINE_HEIGHT
	line.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(line)


## Строка «название — значение»; возвращает подпись значения.
func _value(title: String) -> Label:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	box.add_child(row)
	var label := _label(row, title)
	label.add_theme_color_override("font_color", Scoreboard.DIM)
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return _label(row, "")


func _button_style(fill: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.set_corner_radius_all(4)
	style.set_content_margin_all(4.0)
	return style


## Цель после косой черты приглушённым цветом.
func _goal(value: Label, text: String) -> Label:
	var label := _label(value.get_parent(), " / " + text)
	label.add_theme_color_override("font_color", Scoreboard.DIM)
	return label


func _label(parent: Node, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label
