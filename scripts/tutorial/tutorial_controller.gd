class_name TutorialController extends CanvasLayer
## Пять шагов обучения поверх обычной партии. Шаг засчитывается по действию игрока:
## выделению, принятой команде (Game.command_issued) или состоянию партии.
## Сделанное заранее тоже засчитывается — застрять на шаге нельзя.

signal step_changed(step: int)

const RULES := "res://scenes/menus/HowToPlay.tscn"
const WIDTH := 780.0
const TOP := 112.0  # px: ниже верхней панели HUD и надписи «ПАУЗА»
const STEPS: Array[Array] = [
	["Выделите звезду", "Щёлкните левой кнопкой по своей голубой звезде."],
	["Отправьте корабли", "Теперь щёлкните по соседней серой звезде. Долю отправки меняют клавиши 1–4."],
	["Настройте снабжение", "Зажмите правую кнопку на своей звезде и протяните к другой: новые корабли будут улетать туда сами."],
	["Улучшите звезду", "Двойной щелчок по своей звезде, затем «Щит» или «Производство» (Q или E). Нужно 20 кораблей. Не копятся — снимите снабжение правым щелчком."],
	["Скорость и пауза", "Измените скорость клавишами «+» или «−», затем нажмите пробел, чтобы остановить бой, и ещё раз — чтобы продолжить."],
]
const DONE: Array = ["Обучение пройдено!", "Вы готовы к бою. На картах встречаются аномалии — зелёные искры: первый пролетевший флот получает корабли."]

var game: Game
var step: int = 0  # STEPS.size() — всё пройдено
var sent: bool = false
var start_speed: float = 1.0
var speed_changed: bool = false
var was_paused: bool = false

var counter: Label = Label.new()
var heading: Label = Label.new()
var body: Label = Label.new()
var rules_button: Button
var restart_button: Button
var menu_button: Button


func _init(owner_game: Game) -> void:
	game = owner_game
	layer = 2
	process_mode = Node.PROCESS_MODE_ALWAYS  # шаг с паузой должен идти и на паузе
	var panel := PanelContainer.new()
	panel.theme = UiTheme.build()
	panel.custom_minimum_size.x = WIDTH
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
	body.custom_minimum_size.x = WIDTH - 40.0
	box.add_child(body)
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_END
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	# Hud.make_button не берёт фокус: пробел остаётся паузой. Главная кнопка — крайняя справа.
	rules_button = Hud.make_button("Правила", func() -> void: SceneRouter.goto_scene(RULES))
	restart_button = Hud.make_button("Ещё раз", game.restart)
	menu_button = Hud.make_button("В меню", game.to_menu)
	for button: Button in [rules_button, restart_button, menu_button]:
		row.add_child(button)
	game.command_issued.connect(_on_command_issued)
	_show_step()


func _process(_delta: float) -> void:
	if step >= STEPS.size():
		return
	if step == STEPS.size() - 1:
		speed_changed = speed_changed or not is_equal_approx(game.sim.game_speed, start_speed)
		was_paused = was_paused or game.state == Game.State.PAUSED
	if is_step_done():
		step += 1
		start_speed = game.sim.game_speed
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
			return speed_changed and was_paused and game.state == Game.State.PLAYING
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
	rules_button.visible = not finished
	restart_button.visible = finished
	menu_button.theme_type_variation = &"PrimaryButton" if finished else &""
