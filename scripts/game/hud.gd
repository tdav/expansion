class_name Hud extends CanvasLayer
## HUD по wireframe §C.3: таймер, уровень, цели ★, проценты, ходы, бар сил, скорость, подсказка.

var game: Game
var root: Control = Control.new()
var timer_label: Label
var moves_label: Label
var speed_label: Label
var speed_slider: HSlider = HSlider.new()
var paused_label: Label
var forces: Control = Control.new()
var pct_buttons: Array[Button] = []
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

	var top := HBoxContainer.new()
	top.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE, 12)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top.add_theme_constant_override("separation", 28)
	root.add_child(top)
	top.add_child(make_button(" II ", func() -> void: game.set_paused(true, true)))
	timer_label = _label(top, "00:00")
	_label(top, game.level.name)
	var goals: PackedStringArray = []
	if game.level.challenges.has("time_s"):
		goals.append("≤" + format_time(game.level.challenges["time_s"]))
	if game.level.challenges.has("max_moves"):
		goals.append("≤%d ходов" % int(game.level.challenges["max_moves"]))
	var goals_label := _label(top, "Цели: " + " | ".join(goals) if not goals.is_empty() else "")
	goals_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(make_button("Меню", func() -> void: game.set_paused(true, true)))

	var bottom := VBoxContainer.new()
	bottom.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 12)
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(bottom)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	bottom.add_child(row)
	var group := ButtonGroup.new()
	var chosen := StyleBoxFlat.new()
	chosen.bg_color = Color(game.palette.color_of(game.local_player_id), 0.85)
	chosen.set_corner_radius_all(4)
	for pct: float in Balance.SEND_PCTS:
		var button := make_button("%d%%" % roundi(pct * 100.0), func() -> void: game.send_pct = pct)
		button.toggle_mode = true
		button.button_group = group
		button.custom_minimum_size = Vector2(76.0, 40.0)
		for style: String in ["pressed", "hover_pressed"]:
			button.add_theme_stylebox_override(style, chosen)
		for color: String in ["font_pressed_color", "font_hover_pressed_color"]:
			button.add_theme_color_override(color, Color(0.035, 0.047, 0.09))
		row.add_child(button)
		pct_buttons.append(button)
	row.add_child(VSeparator.new())
	moves_label = _label(row, "Ходы: 0")
	row.add_child(VSeparator.new())
	_label(row, "Силы:")
	forces.custom_minimum_size = Vector2(200.0, 22.0)
	forces.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	forces.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	forces.mouse_filter = Control.MOUSE_FILTER_IGNORE
	forces.draw.connect(_draw_forces)
	row.add_child(forces)

	var speed_row := HBoxContainer.new()
	speed_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	speed_row.add_theme_constant_override("separation", 12)
	bottom.add_child(speed_row)
	speed_label = _label(speed_row, "Скорость 1.00×")
	speed_label.custom_minimum_size.x = 170.0
	speed_slider.min_value = Balance.GAME_SPEED_MIN
	speed_slider.max_value = Balance.GAME_SPEED_MAX
	speed_slider.step = Balance.GAME_SPEED_STEP
	speed_slider.value = 1.0
	speed_slider.focus_mode = Control.FOCUS_NONE
	speed_slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	speed_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speed_slider.value_changed.connect(func(value: float) -> void: game.set_speed(value))
	speed_row.add_child(speed_slider)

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


func refresh() -> void:
	var sim := game.sim
	timer_label.text = format_time(sim.elapsed)
	moves_label.text = "Ходы: %d" % sim.moves_of(game.local_player_id)
	for i: int in pct_buttons.size():
		pct_buttons[i].set_pressed_no_signal(Balance.SEND_PCTS[i] == game.send_pct)
	speed_label.text = "Скорость %.2f×" % sim.game_speed
	speed_slider.set_value_no_signal(sim.game_speed)
	paused_label.visible = game.state == Game.State.PAUSED and not game.pause_menu.visible
	forces.queue_redraw()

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
	if spot.x + tooltip.size.x > view.x:
		spot.x = anchor.x - shift - tooltip.size.x
	if spot.y + tooltip.size.y > view.y:
		spot.y = anchor.y - shift - tooltip.size.y
	tooltip.position = spot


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
			lines.append("Мгновенный проход к паре, если обе ваши")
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


## Доля кораблей каждого игрока (на звёздах и в полёте).
func _draw_forces() -> void:
	if game.fog != null:
		# доля чужих выдала бы то, что скрыто туманом: только свой счёт
		var mine := 0
		for star: StarState in game.sim.stars:
			if star.owner == game.local_player_id:
				mine += floori(star.ships)
		for fleet: FleetState in game.sim.fleets:
			if fleet.owner == game.local_player_id:
				mine += fleet.count
		forces.draw_rect(Rect2(Vector2.ZERO, forces.size), Color(0.2, 0.22, 0.3))
		var text := "ваши корабли: %d · остальные: ?" % mine
		var font := game.palette.font
		forces.draw_string(font, Vector2(10.0, forces.size.y - 5.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 17,
				game.palette.color_of(game.local_player_id).lightened(0.4))
		return
	var totals: Dictionary = {}
	var sum := 0.0
	for player: PlayerState in game.sim.players:
		var total := 0.0
		for star: StarState in game.sim.stars:
			if star.owner == player.id:
				total += floorf(star.ships)
		for fleet: FleetState in game.sim.fleets:
			if fleet.owner == player.id:
				total += fleet.count
		totals[player.id] = total
		sum += total
	var x := 0.0
	for id: int in totals:
		var width: float = forces.size.x * float(totals[id]) / maxf(sum, 1.0)
		forces.draw_rect(Rect2(x, 0.0, width, forces.size.y), game.palette.color_of(id))
		if game.palette.colorblind and width > forces.size.y:
			forces.draw_circle(Vector2(x + width / 2.0, forces.size.y / 2.0), forces.size.y * 0.45, Color(0, 0, 0, 0.6))
			game.palette.draw_mark(forces, id, Vector2(x + width / 2.0, forces.size.y / 2.0), forces.size.y * 0.28)
		x += width


func _label(parent: Node, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)
	return label
