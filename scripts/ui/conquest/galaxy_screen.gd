class_name GalaxyScreen extends Node
## Экран галактики «Завоевания»: карта (GalaxyView), раунд и счётчики сверху, панель созвездия снизу.
## Ход игрока — выбрать подсвеченную цель и «Атаковать»; ход ИИ — камера летит к цели, стрелка атаки,
## «В бой». После боя — волна захвата или «отбито» по ConquestService.last_battle; сбой посреди боя —
## «Бой не завершён» и тот же бой заново. Партия всегда сохранена: «Меню» просто уходит.

enum Phase { IDLE, PLAYER, AI, PENDING, REPLAY }

const FADE_TIME := 0.2  # с, появление панелей и плашек
const PLATE_HOLD := 1.4  # с, плашка смены хода на экране
const PASS_DELAY := 1.2  # с, пропуск хода без целей
const TARGET_ZOOM := 0.9  # масштаб, с которым камера подлетает к цели
const OWN_ZOOM := 0.8  # не ближе этого камера показывает свои владения в начале хода
const VEIL_TIME := 0.3  # с, проявление экрана из фона
const ICON_SIZE := 18.0
const STAR_WORDS: Array[String] = ["звёзд", "звезда", "звезды", "звезды", "звезды", "звёзд", "звёзд", "звёзд", "звёзд", "звёзд"]

var galaxy: Galaxy
var phase: Phase = Phase.IDLE
var background: Background = Background.new()
var backdrop: GalaxyBackdrop  # спираль под картой; рисунок — из зерна галактики
var view: GalaxyView = GalaxyView.new()
var camera: CameraRig = CameraRig.new()
var ui: CanvasLayer = CanvasLayer.new()
var root: Control = Control.new()
var top_bar: PanelContainer = PanelContainer.new()
var bottom_bar: PanelContainer = PanelContainer.new()
var round_label: Label = Label.new()
var counters: Array[Label] = []  # свои, союзные, вражеские, нейтральные
var ally_counter: Control
var info_box: VBoxContainer = VBoxContainer.new()
var info_title: Label = Label.new()
var info_text: Label = Label.new()
var menu_button: Button = Button.new()
var action_button: Button = Button.new()
var action: Callable = Callable()
var plate_row: HBoxContainer = HBoxContainer.new()
var plate_label: Label = Label.new()
var plate_tween: Tween
var info_tween: Tween
## Заслонка цвета фона: экран проявляется из неё и уходит в неё, а не меняется рывком.
var veil: ColorRect = ColorRect.new()
var veil_tween: Tween
var leaving: bool = false


func _ready() -> void:
	galaxy = ConquestService.galaxy
	if galaxy == null:
		SceneRouter.goto_scene.call_deferred(ConquestService.MENU_SCENE)
		return
	add_child(background)
	backdrop = GalaxyBackdrop.new(galaxy)
	add_child(backdrop)  # раньше карты: спираль под линиями, точками и подписями
	add_child(view)
	camera.map_size = galaxy.map_size
	camera.background = background
	add_child(camera)
	camera.make_current()
	camera.fit()
	view.camera = camera
	view.bind(galaxy)
	view.picked.connect(_on_picked)
	_build_ui()
	if galaxy.outcome() != Galaxy.Outcome.RUNNING:
		SceneRouter.goto_scene.call_deferred(ConquestService.RESULT_SCENE)
	elif not galaxy.pending.is_empty():
		_show_pending()
	elif not ConquestService.last_battle.is_empty():
		_replay_battle()
	else:
		begin_turn()


func _build_ui() -> void:
	ui.layer = 1
	add_child(ui)
	root.theme = UiTheme.build()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(root)

	top_bar.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE, Control.PRESET_MODE_MINSIZE, 12)
	root.add_child(top_bar)
	var top := HBoxContainer.new()
	top.add_theme_constant_override("separation", 22)
	top_bar.add_child(top)
	round_label.add_theme_font_override("font", UiTheme.font(700))
	round_label.add_theme_color_override("font_color", UiTheme.ACCENT)
	round_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top.add_child(round_label)
	var legend: Array[Array] = [["Ваши", GalaxyView.Shape.CIRCLE, view.palette.color_of(1)],
			["Союзники", GalaxyView.Shape.DIAMOND, UiTheme.TEXT], ["Враги", GalaxyView.Shape.SQUARE, UiTheme.TEXT],
			["Нейтральные", GalaxyView.Shape.DOT, Palette.NEUTRAL]]
	for item: Array in legend:
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 8)
		var icon := TextureRect.new()
		icon.texture = GalaxyView.textures[item[1]]
		icon.custom_minimum_size = Vector2.ONE * ICON_SIZE
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		icon.modulate = item[2]
		cell.add_child(icon)
		var label := Label.new()
		cell.add_child(label)
		counters.append(label)
		top.add_child(cell)
		if item[0] == "Союзники":
			ally_counter = cell
	# союзников без команд не бывает: пустой счётчик не занимает место
	ally_counter.visible = galaxy.members.any(func(m: Galaxy.Member) -> bool: return m.team != 0)

	bottom_bar.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE, Control.PRESET_MODE_MINSIZE, 12)
	bottom_bar.grow_vertical = Control.GROW_DIRECTION_BEGIN
	root.add_child(bottom_bar)
	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 16)
	bottom_bar.add_child(bottom)
	info_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info_box.add_theme_constant_override("separation", 2)
	bottom.add_child(info_box)
	info_title.add_theme_font_override("font", UiTheme.font(700))
	info_title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_box.add_child(info_title)
	info_text.theme_type_variation = &"MutedLabel"
	info_text.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	info_box.add_child(info_text)
	for item: Array in [[menu_button, "Меню"], [action_button, "Атаковать"]]:
		var button: Button = item[0]
		button.text = item[1]
		button.custom_minimum_size = Vector2(180.0, 52.0)
		button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		button.focus_mode = Control.FOCUS_NONE  # иначе пробел и Enter жмут кнопку вместо карты
		bottom.add_child(button)
	action_button.theme_type_variation = &"PrimaryButton"
	menu_button.pressed.connect(func() -> void:
		Events.ui_click.emit()
		leave(SceneRouter.goto_scene.bind(ConquestService.MENU_SCENE)))
	action_button.pressed.connect(func() -> void:
		Events.ui_click.emit()
		if action.is_valid():
			leave(action))

	# плашка смены хода — по центру под верхней полосой
	plate_row.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	plate_row.offset_top = 96.0
	plate_row.alignment = BoxContainer.ALIGNMENT_CENTER
	plate_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate_row.modulate.a = 0.0
	root.add_child(plate_row)
	var plate := PanelContainer.new()
	plate.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.PANEL, UiTheme.ACCENT, 2, 14))
	plate.mouse_filter = Control.MOUSE_FILTER_IGNORE
	plate_row.add_child(plate)
	plate_label.add_theme_font_override("font", UiTheme.font(700))
	plate_label.add_theme_font_size_override("font_size", 30)
	plate_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	plate.add_child(plate_label)

	# панели въезжают с краёв, а не появляются рывком
	for bar: Control in [top_bar, bottom_bar]:
		bar.modulate.a = 0.0
		var shift := -16.0 if bar == top_bar else 16.0
		bar.position.y += shift
		var tween := bar.create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		tween.tween_property(bar, "modulate:a", 1.0, FADE_TIME + 0.05)
		tween.tween_property(bar, "position:y", bar.position.y - shift, FADE_TIME + 0.05)
	update_counters()

	veil.color = UiTheme.BACKGROUND
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(veil)
	veil_tween = veil.create_tween()
	veil_tween.tween_property(veil, "modulate:a", 0.0, VEIL_TIME)


## Уход с экрана: заслонка за FADE_TIME закрывает карту, затем then (смена сцены). Повторный вызов не действует.
func leave(then: Callable) -> void:
	if leaving:
		return
	leaving = true
	veil.mouse_filter = Control.MOUSE_FILTER_STOP
	veil_tween.kill()  # экран ещё проявлялся: уход перехватывает заслонку
	veil_tween = veil.create_tween().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	veil_tween.tween_property(veil, "modulate:a", 1.0, FADE_TIME)
	veil_tween.tween_callback(then)


## Начало хода участника galaxy.turn.
func begin_turn() -> void:
	if galaxy.outcome() != Galaxy.Outcome.RUNNING:
		phase = Phase.IDLE
		leave(SceneRouter.goto_scene.bind(ConquestService.RESULT_SCENE))
		return
	view.clear_attack()
	view.selected = -1
	update_counters()
	var turn := galaxy.turn
	if turn == 1:
		show_plate("Раунд %d · Ваш ход" % galaxy.round)
		# в начале своего хода камера долетает до своих владений: их видно сразу, а не среди 1000 точек
		view.fly_to_area(galaxy.owned_by(1), OWN_ZOOM)
		var targets := galaxy.targets(1)
		if targets.is_empty():
			_pass_turn("Нет созвездий для атаки — ход пропущен")
			return
		phase = Phase.PLAYER
		view.highlighted = targets
		set_info("Ваш ход", "Выберите подсвеченное созвездие рядом со своими", "Атаковать", Callable())
		return
	show_plate("Раунд %d · Ход ИИ %d" % [galaxy.round, turn])
	view.highlighted = PackedInt32Array()
	var target := galaxy.ai_target(turn)
	if target == -1:
		_pass_turn("ИИ %d некого атаковать — ход пропущен" % turn)
		return
	phase = Phase.AI
	view.fly_to(target, maxf(camera.target_zoom, TARGET_ZOOM))
	_after(GalaxyView.FLY_TIME * 0.6, func() -> void: _show_arrow(turn, target))
	var side := "Вы нападаете вместе" if galaxy.friendly(1, turn) else "Вы защищаете"
	set_info("ИИ %d нападает на «%s»" % [turn, galaxy.constellations[target - 1].name],
			"%s · %s" % [side, describe(target)], "В бой", func() -> void: ConquestService.start_battle(target))


func update_counters() -> void:
	var counts: Array[int] = [0, 0, 0, 0]
	for c: Galaxy.Constellation in galaxy.constellations:
		if c.owner == 0:
			counts[3] += 1
		elif c.owner == 1:
			counts[0] += 1
		elif galaxy.friendly(c.owner, 1):
			counts[1] += 1
		else:
			counts[2] += 1
	var titles: Array[String] = ["Ваши", "Союзники", "Враги", "Нейтральные"]
	for i: int in counters.size():
		counters[i].text = "%s %d" % [titles[i], counts[i]]
	round_label.text = "Раунд %d · Ход: %s" % [galaxy.round, "Вы" if galaxy.turn == 1 else "ИИ %d" % galaxy.turn]


## Плашка по центру: проявляется и съезжает на место за FADE_TIME, держится PLATE_HOLD, гаснет.
func show_plate(text: String) -> void:
	plate_label.text = text
	if plate_tween != null:
		plate_tween.kill()
	plate_row.offset_top = 84.0
	plate_tween = plate_row.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	plate_tween.set_parallel()
	plate_tween.tween_property(plate_row, "modulate:a", 1.0, FADE_TIME)
	plate_tween.tween_property(plate_row, "offset_top", 96.0, FADE_TIME)
	plate_tween.chain().tween_property(plate_row, "modulate:a", 0.0, FADE_TIME).set_delay(PLATE_HOLD)


## Нижняя панель: заголовок, пояснение и основная кнопка; пустой on_action — кнопка недоступна.
func set_info(title: String, text: String, action_text: String, on_action: Callable) -> void:
	info_title.text = title
	info_text.text = text
	action_button.text = action_text
	action_button.disabled = not on_action.is_valid()
	action_button.visible = action_text != ""
	action = on_action
	if info_tween != null:
		info_tween.kill()
	info_box.modulate.a = 0.35
	info_tween = info_box.create_tween()
	info_tween.tween_property(info_box, "modulate:a", 1.0, FADE_TIME * 0.75)


## «нейтральное · 143 звезды», «ИИ 3, союзник · 120 звёзд».
func describe(constellation_id: int) -> String:
	var c := galaxy.constellations[constellation_id - 1]
	var who := "нейтральное"
	if c.owner == 1:
		who = "ваше"
	elif c.owner != 0:
		who = "ИИ %d, %s" % [c.owner, "союзник" if galaxy.friendly(c.owner, 1) else "враг"]
	var word := "звёзд"
	if c.stars % 100 < 11 or c.stars % 100 > 14:
		word = STAR_WORDS[c.stars % 10]
	return "%s · %d %s" % [who, c.stars, word]


## Созвездие, откуда member бьёт по target: своё соседнее, иначе союзное; -1 — не нашлось.
func source_of(member: int, target: int) -> int:
	var result := -1
	for next: int in galaxy.neighbors(target):
		var holder := galaxy.constellations[next - 1].owner
		if holder == member:
			return next
		if result == -1 and galaxy.friendly(holder, member):
			result = next
	return result


func _show_arrow(member: int, target: int) -> void:
	var from := source_of(member, target)
	if from != -1:
		view.play_attack(from, target)


func _pass_turn(text: String) -> void:
	phase = Phase.IDLE
	view.highlighted = PackedInt32Array()
	set_info(text, "", "", Callable())
	_after(PASS_DELAY, func() -> void:
		galaxy.pass_turn()
		ConquestService.save()
		begin_turn())


## Сбой посреди боя: тот же бой заново, ход не потерян.
func _show_pending() -> void:
	phase = Phase.PENDING
	var attacker := int(galaxy.pending.attacker)
	var target := int(galaxy.pending.target)
	view.fly_to(target, TARGET_ZOOM)
	_after(GalaxyView.FLY_TIME * 0.6, func() -> void: _show_arrow(attacker, target))
	var who := "Вы нападаете" if attacker == 1 else "ИИ %d нападает" % attacker
	set_info("Бой не завершён", "%s на «%s» — бой начнётся заново" % [who, galaxy.constellations[target - 1].name],
			"В бой", ConquestService.enter_battle)


## Итог только что сыгранного боя: камера к цели, волна захвата или «отбито», затем следующий ход.
func _replay_battle() -> void:
	phase = Phase.REPLAY
	var battle := ConquestService.last_battle
	ConquestService.last_battle = {}
	var target := int(battle.target)
	var attacker := int(battle.attacker)
	var title := galaxy.constellations[target - 1].name
	var who := "Вы" if attacker == 1 else "ИИ %d" % attacker
	if battle.captured:
		set_info("«%s» захвачено" % title, "%s · %s" % [who, describe(target)], "", Callable())
	else:
		set_info("Атака на «%s» отбита" % title, "Нападал: %s · %s" % [who, describe(target)], "", Callable())
	view.fly_to(target, TARGET_ZOOM)
	_show_arrow(attacker, target)
	_after(GalaxyView.FLY_TIME, func() -> void:
		if battle.captured:
			view.play_capture(target, attacker)
		else:
			view.play_repelled(target)
		update_counters())
	view.played.connect(func() -> void: _after(0.35, begin_turn), CONNECT_ONE_SHOT)


func _on_picked(constellation_id: int) -> void:
	if phase != Phase.PLAYER:
		return
	view.selected = constellation_id
	if constellation_id == -1:
		set_info("Ваш ход", "Выберите подсвеченное созвездие рядом со своими", "Атаковать", Callable())
		return
	var c := galaxy.constellations[constellation_id - 1]
	var can := view.highlighted.has(constellation_id)
	var note := "" if can or galaxy.friendly(c.owner, 1) else " · нет линии к вашим созвездиям"
	set_info("«%s»" % c.name, describe(constellation_id) + note, "Атаковать",
			(func() -> void: ConquestService.start_battle(constellation_id)) if can else Callable())


## Отложенный вызов, который гибнет вместе с экраном (в отличие от таймера дерева).
func _after(seconds: float, callback: Callable) -> void:
	create_tween().tween_callback(callback).set_delay(seconds)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		leave(SceneRouter.goto_scene.bind(ConquestService.MENU_SCENE))
