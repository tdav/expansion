class_name TutorialController extends CanvasLayer
## Шесть шагов обучения поверх обычной партии (шестой — на своём уровне, см. tutorial.gd). Шаг засчитывается по действию игрока:
## выделению, принятой команде (Game.command_issued) или состоянию партии.
## Сделанное заранее тоже засчитывается — застрять на шаге нельзя.

signal step_changed(step: int)

const RULES := "res://scenes/menus/HowToPlay.tscn"
const WIDTH := 780.0
const TOP := 112.0  # px: ниже надписи «ПАУЗА»
const MARGIN := 24.0  # px от края экрана на узком экране
const PAUSE_STEP := 4
const SPECIAL_STEP := 5
const STEPS: Array[Array] = [
	["Выделите звезду", "Щёлкните левой кнопкой по своей голубой звезде."],
	["Отправьте корабли", "Теперь щёлкните по соседней серой звезде. Долю отправки меняют клавиши 1–4 или кнопка «Отправка» справа вверху."],
	["Настройте снабжение", "Зажмите правую кнопку на своей звезде и протяните к другой: все её корабли будут улетать туда сами."],
	["Улучшите звезду", "Двойной щелчок по своей звезде, затем «Щит» или «Производство» (Q или E). Нужно 20 кораблей. Не копятся — снимите снабжение: левый, затем правый щелчок по звезде."],
	["Пауза", "Нажмите пробел, чтобы остановить бой и осмотреться, и ещё раз — чтобы продолжить."],
	["Особые звёзды", "Наведите курсор на каждую из четырёх особых звёзд, прочитайте подсказку и нажмите «Дальше»."],
]
const DONE: Array = ["Обучение пройдено!", "Вы готовы к бою. На картах встречаются аномалии — зелёные искры: первый пролетевший флот получает корабли."]

var game: Game
var step: int = 0  # STEPS.size() — всё пройдено
var sent: bool = false
var was_paused: bool = false
var seen: Dictionary = {}  # StarState.Kind -> true: на звезду этого типа уже наводили
var confirmed: bool = false  # «Дальше» нажата после осмотра всех типов
var hints: Dictionary = {
	StarState.Kind.PULSAR: "Пульсар: каждые %d с бьёт импульсом — он и флоты рядом теряют %d %% кораблей, даже ваши. Уводите корабли заранее." 			% [roundi(Balance.PULSAR_PERIOD), roundi(Balance.PULSAR_LOSS * 100.0)],
	StarState.Kind.TELEPORT: "Телепорт: две такие звезды связаны. Захватите обе — и ваши корабли будут перелетать между ними мгновенно.",
	StarState.Kind.TRAP: "Ловушка: по линиям, ведущим к ней, все флоты летят медленнее. Спешите — ищите обход; обороняетесь — враг подойдёт нескоро.",
	StarState.Kind.BLOCKER: "Блокиратор: %d с открыт, %d с закрыт. Пока закрыт, отправить корабли по его линиям нельзя; уже летящие долетят. Дождитесь открытия." 			% [roundi(Balance.BLOCKER_OPEN), roundi(Balance.BLOCKER_CLOSED)],
}

var counter: Label = Label.new()
var heading: Label = Label.new()
var body: Label = Label.new()
var hint: Label = Label.new()
var panel: PanelContainer = PanelContainer.new()
var next_button: Button
var rules_button: Button
var restart_button: Button
var menu_button: Button


func _init(owner_game: Game, first_step: int = 0) -> void:
	game = owner_game
	step = first_step
	layer = 2
	process_mode = Node.PROCESS_MODE_ALWAYS  # шаг с паузой должен идти и на паузе
	panel.theme = UiTheme.build()
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, int(TOP))
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	counter.theme_type_variation = &"MutedLabel"
	box.add_child(counter)
	heading.add_theme_color_override("font_color", UiTheme.ACCENT)
	heading.add_theme_font_size_override("font_size", 28)
	box.add_child(heading)
	body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	box.add_child(body)
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint.custom_minimum_size.y = 56.0  # две строки: панель не прыгает
	hint.add_theme_color_override("font_color", UiTheme.ACCENT)
	box.add_child(hint)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	# Hud.make_button не берёт фокус: пробел остаётся паузой. Главная кнопка — крайняя справа.
	rules_button = Hud.make_button("Правила", func() -> void: SceneRouter.goto_scene(RULES))
	restart_button = Hud.make_button("Ещё раз", game.restart)
	menu_button = Hud.make_button("В меню", game.to_menu)
	next_button = Hud.make_button("Дальше", func() -> void: confirmed = seen.size() == hints.size())
	next_button.theme_type_variation = &"PrimaryButton"
	for button: Button in [rules_button, restart_button, menu_button, next_button]:
		row.add_child(button)
	game.command_issued.connect(_on_command_issued)
	game.hud.root.resized.connect(_place)
	_place()
	_show_step()


## По центру наверху; на узком экране — уже и левее, чтобы не зайти на боевую панель.
func _place() -> void:
	var camera := game.camera
	var width := minf(WIDTH, camera.view_size().x - camera.right_reserve - MARGIN)
	panel.custom_minimum_size.x = width
	body.custom_minimum_size.x = width - 40.0
	hint.custom_minimum_size.x = width - 40.0
	var shift := game.hud.center_shift(width)
	panel.offset_left = -width / 2.0 - shift
	panel.offset_right = width / 2.0 - shift


func _process(_delta: float) -> void:
	if step >= STEPS.size():
		return
	if step == SPECIAL_STEP:
		var star := game.sim.star_by_id(game.input_controller.hovered)
		if star != null and hints.has(star.kind):
			seen[star.kind] = true
			hint.text = hints[star.kind]
			counter.text = "Шаг %d из %d · осмотрено типов: %d из %d" % [step + 1, STEPS.size(), seen.size(), hints.size()]
			next_button.disabled = seen.size() < hints.size()
	if step == PAUSE_STEP:
		was_paused = was_paused or game.state == Game.State.PAUSED
	if is_step_done():
		step += 1
		Events.ui_click.emit()
		_show_step()
		step_changed.emit(step)


func is_step_done() -> bool:
	match step:
		0:
			return not game.input_controller.selection.is_empty()
		1:
			return sent
		2:
			return game.sim.stars.any(func(s: StarState) -> bool:
				return s.owner == game.local_player_id and s.waypoint_target != -1)
		3:
			return game.sim.stars.any(func(s: StarState) -> bool:
				return s.owner == game.local_player_id and s.upgrade != StarState.Upgrade.NONE)
		4:
			return was_paused and game.state == Game.State.PLAYING
		5:
			return confirmed
	return false


## Сигнал приходит до применения команды: принята ли она, видно по счётчику ходов позже.
func _on_command_issued(cmd: Dictionary) -> void:
	if cmd.get("t") == "send":
		_confirm_send.call_deferred(game.sim.moves_of(game.local_player_id))


func _confirm_send(moves_before: int) -> void:
	sent = sent or game.sim.moves_of(game.local_player_id) > moves_before


func _show_step() -> void:
	var finished := step >= STEPS.size()
	var text: Array = DONE if finished else STEPS[step]
	counter.text = "Готово" if finished else "Шаг %d из %d" % [step + 1, STEPS.size()]
	heading.text = text[0]
	body.text = text[1]
	hint.visible = step == SPECIAL_STEP
	next_button.visible = step == SPECIAL_STEP
	next_button.disabled = true
	rules_button.visible = not finished
	restart_button.visible = finished
	menu_button.theme_type_variation = &"PrimaryButton" if finished else &""
