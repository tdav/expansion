extends GutTest
## Групповой автопуть правой кнопкой: правила 1–7 через события мыши.
## Своя звезда 0 в центре, вокруг свои 1–3, союзная 4, вражеские 5 и 8, нейтральная 6;
## 7 — своя, но отрезана от остальных вражеской 8. Рёбра: 0 с 1–6 и 8, 8-7.

const SCENE := preload("res://scenes/game/Game.tscn")
const LEVEL := {"id": "group", "name": "Группа", "size": [1920, 1080], "seed": 1,
	"players": [{"id": 1, "team": 1}, {"id": 2, "team": 1}, {"id": 3, "team": 2}],
	"stars": [
		{"id": 0, "pos": [800, 540], "size": "M", "owner": 1, "ships": 10},
		{"id": 1, "pos": [800, 250], "size": "M", "owner": 1, "ships": 10},
		{"id": 2, "pos": [800, 830], "size": "M", "owner": 1, "ships": 10},
		{"id": 3, "pos": [500, 540], "size": "M", "owner": 1, "ships": 10},
		{"id": 4, "pos": [500, 250], "size": "M", "owner": 2, "ships": 10},
		{"id": 5, "pos": [1100, 250], "size": "M", "owner": 3, "ships": 10},
		{"id": 6, "pos": [500, 830], "size": "M", "owner": 0, "ships": 10},
		{"id": 7, "pos": [1500, 540], "size": "M", "owner": 1, "ships": 10},
		{"id": 8, "pos": [1150, 540], "size": "M", "owner": 3, "ships": 10}],
	"lanes": [[0, 1], [0, 2], [0, 3], [0, 4], [0, 5], [0, 6], [0, 8], [8, 7]]}

var game: Game
var commands: Array[Dictionary] = []


func before_each() -> void:
	commands.clear()
	game = SCENE.instantiate()
	add_child_autofree(game)
	game.setup(LevelIO.parse(JSON.stringify(LEVEL))["level"], SceneRouter.Mode.RANDOM, {})
	game.command_issued.connect(func(cmd: Dictionary) -> void: commands.append(cmd))
	game.set_process(false)
	watch_signals(Events)


func _screen(id: int) -> Vector2:
	return game.camera.world_to_screen(game.sim.star_by_id(id).pos)


func _press(pos: Vector2, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_RIGHT
	event.position = pos
	event.pressed = pressed
	game.input_controller.handle(event)


func _move(pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = pos
	game.input_controller.handle(event)


func _click(id: int) -> void:
	_press(_screen(id), true)
	_press(_screen(id), false)


func _drag(from: Vector2, to: Vector2) -> void:
	_press(from, true)
	_move(to)
	_press(to, false)


func _select(ids: Array[int]) -> void:
	game.input_controller.select(ids)


## Цели автопутей звёзд 0..8.
func _targets() -> Array:
	return game.sim.stars.map(func(s: StarState) -> int: return s.waypoint_target)


func _types() -> Array:
	return commands.map(func(c: Dictionary) -> String: return c["t"])


# --- 1: щелчок при выделении ---

func test_click_sets_group_to_any_kind_of_target() -> void:
	for target: int in [3, 4, 5, 6]:  # своя, союзная, вражеская, нейтральная
		commands.clear()
		_select([0, 1, 2])
		_click(target)
		assert_eq(_targets().slice(0, 3), [target, target, target], "цель %d" % target)
		assert_eq(_types(), ["wp", "wp", "wp"])
		assert_eq(game.input_controller.selection, [0, 1, 2] as Array[int], "выделение сохранилось")
	assert_signal_not_emitted(Events, "deny")
	assert_eq(game.sim.fleets.size(), 0, "правая кнопка не отправляет")


func test_click_on_target_inside_selection_skips_it() -> void:
	_select([0, 1, 2])
	_click(0)
	assert_eq(_targets().slice(0, 3), [-1, 0, 0])
	assert_eq(game.input_controller.selection, [0, 1, 2] as Array[int])


func test_lost_star_in_selection_gets_no_command() -> void:
	_select([1, 2])
	game.sim.star_by_id(1).owner = 3  # кадр ещё не прошёл: в выделении она осталась
	_click(0)
	assert_eq(commands, [{"t": "wp", "p": 1, "src": 2, "dst": 0}] as Array[Dictionary])
	assert_signal_not_emitted(Events, "deny")


# --- 2: повторный щелчок ---

func test_second_click_clears_whole_group() -> void:
	_select([0, 1, 2])
	_click(0)
	_click(0)
	assert_eq(_targets().slice(0, 3), [-1, -1, -1])
	assert_eq(_types(), ["wp", "wp", "wpc", "wpc"])
	assert_eq(game.input_controller.selection, [0, 1, 2] as Array[int])


func test_click_with_partial_group_sets_the_rest() -> void:
	_select([1])
	_click(0)
	_select([1, 2])
	_click(0)
	assert_eq(_targets().slice(1, 3), [0, 0], "снятие — только когда на цель смотрят все")


# --- 3: своя звезда без других выделенных ---

func test_click_own_star_clears_only_it() -> void:
	_drag(_screen(1), _screen(0))
	_drag(_screen(2), _screen(0))
	_click(1)
	assert_eq(_targets().slice(1, 3), [-1, 0])
	_select([2])
	_click(2)
	assert_eq(_targets()[2], -1)
	commands.clear()
	_click(2)
	_select([])
	_click(5)
	assert_eq(commands.size(), 0, "снимать нечего, чужую не трогаем")
	assert_signal_not_emitted(Events, "deny")


# --- 4: drag ---

func test_drag_from_selected_star_sets_group() -> void:
	_select([0, 1, 2])
	_drag(_screen(1), _screen(0))
	assert_eq(_targets().slice(0, 3), [-1, 0, 0], "кроме самой цели")
	_drag(_screen(1), _screen(0))
	assert_eq(_targets().slice(0, 3), [-1, 0, 0], "drag не снимает")
	_drag(_screen(1), _screen(4))
	assert_eq(_targets().slice(0, 3), [4, 4, 4])


func test_drag_from_unselected_star_sets_only_it() -> void:
	_select([1, 2])
	_drag(_screen(3), _screen(0))
	assert_eq(_targets().slice(0, 4), [-1, -1, -1, 0])
	assert_eq(game.input_controller.selection, [1, 2] as Array[int])


func test_drag_from_foreign_or_empty_does_nothing() -> void:
	_select([1, 2])
	for from: Vector2 in [_screen(5), _screen(4), Vector2(5, 5)]:
		_drag(from, _screen(0))
	assert_eq(commands.size(), 0)


func test_wobble_on_same_star_is_click() -> void:
	_select([1, 2])
	var pos := _screen(0)
	_press(pos, true)
	_move(pos + Vector2(12, 0))
	assert_true(game.input_controller.dragging)
	_press(pos, false)
	assert_eq(_targets().slice(0, 3), [-1, 0, 0])


# --- 5: пустое место ---

func test_empty_space_changes_nothing() -> void:
	_select([1, 2])
	_press(Vector2(5, 5), true)
	_press(Vector2(5, 5), false)
	_drag(_screen(0), Vector2(5, 5))
	_drag(_screen(1), Vector2(5, 5))
	assert_eq(commands.size(), 0)
	assert_eq(game.input_controller.selection, [1, 2] as Array[int])
	assert_eq(game.input_controller.press_action, &"")


# --- 6: последняя команда побеждает петлю ---

func test_last_command_breaks_loop_of_two() -> void:
	_drag(_screen(0), _screen(1))
	_drag(_screen(1), _screen(0))
	assert_eq(_targets().slice(0, 2), [-1, 0])
	assert_eq(commands.back(), {"t": "wpc", "p": 1, "src": 0})


func test_last_command_breaks_loop_of_three() -> void:
	_drag(_screen(0), _screen(1))
	_drag(_screen(1), _screen(2))
	_select([2, 3])
	_click(0)
	assert_eq(_targets().slice(0, 4), [-1, 2, 0, 0], "снят только автопуть цели")
	for i: int in 70:
		game.sim.step(Balance.FIXED_DT)
	var from: Array = game.sim.fleets.map(func(f: FleetState) -> int: return f.path[0])
	assert_has(from, 1, "бывшая петля шлёт")
	assert_has(from, 2)


func test_chain_not_leading_to_group_is_kept() -> void:
	_drag(_screen(0), _screen(1))
	_select([2, 3])
	_click(0)
	assert_eq(_targets().slice(0, 4), [1, -1, 0, 0])


func test_allied_waypoints_are_not_touched() -> void:
	game.sim.star_by_id(4).waypoint_target = 0
	_select([0, 1])
	_click(4)
	assert_eq(_targets()[4], 0, "автопуть союзника остаётся")
	assert_eq(_types(), ["wp", "wp"])
	# цепочка через союзную звезду — не «через свои»: автопуть цели не снимается
	commands.clear()
	_select([1])
	game.sim.star_by_id(4).waypoint_target = 1
	_click(0)
	assert_eq(_targets()[0], 4)
	assert_eq(_types(), ["wp"])


# --- 7: часть без пути ---

func test_partial_path_is_not_denied() -> void:
	_select([1, 2, 7])
	_click(0)
	assert_eq(_targets().slice(1, 3), [0, 0])
	assert_eq(_targets()[7], -1)
	assert_signal_not_emitted(Events, "deny")
	assert_eq(game.overlay.cross_left, 0.0)
	assert_eq(game.input_controller.selection, [1, 2, 7] as Array[int])


func test_source_without_path_does_not_break_chain() -> void:
	_drag(_screen(0), _screen(1))
	game.sim.star_by_id(1).waypoint_target = 7  # цепочка цели ведёт к звезде, которой отказано
	_select([7, 2])
	_click(0)
	assert_eq(_targets()[0], 1)


func test_single_deny_when_nobody_can() -> void:
	_select([1, 2, 3])
	_click(7)
	assert_signal_emit_count(Events, "deny", 1)
	assert_gt(game.overlay.cross_left, 0.0)
	assert_eq(game.input_controller.selection, [1, 2, 3] as Array[int])
	assert_eq(_targets().slice(0, 4), [-1, -1, -1, -1])


func test_accepted_group_command_makes_no_sound() -> void:
	_select([1, 2, 3])
	_click(0)
	_click(0)
	for event: String in ["fleet_sent", "deny", "ui_click"]:
		assert_signal_not_emitted(Events, event)


# --- пауза ---

func test_no_commands_in_pause() -> void:
	_select([1, 2])
	game.set_paused(true)
	_click(0)
	_drag(_screen(1), _screen(0))
	assert_eq(commands.size(), 0)
	game.set_paused(false)
	# зажали в бою, отпустили после паузы
	_press(_screen(0), true)
	game.set_paused(true)
	_press(_screen(0), false)
	game.set_paused(false)
	_press(_screen(0), false)
	assert_eq(commands.size(), 0)


# --- предпросмотр ---

func test_preview_follows_right_button_rules() -> void:
	var input := game.input_controller
	_select([0, 1, 2])
	_press(_screen(0), true)
	game.refresh_views()
	assert_eq(input.preview_sources(), [1, 2] as Array[int], "путь от группы, кроме самой цели")
	assert_eq(game.lane_view.path, PackedInt32Array([1, 0]))
	_press(_screen(0), false)
	_press(_screen(0), true)
	assert_eq(input.preview_sources(), [] as Array[int], "щелчок снимет автопути — путь не обещаем")
	_press(_screen(0), false)
	# ЛКМ отправила бы, а ПКМ-drag от чужой звезды или из пустоты не делает ничего
	for from: Vector2 in [_screen(5), Vector2(5, 5)]:
		_press(from, true)
		_move(_screen(6))
		game.refresh_views()
		assert_eq(input.preview_sources(), [] as Array[int])
		assert_eq(game.lane_view.path.size(), 0)
		_press(_screen(6), false)
	# drag от своей не из выделения — только от неё, от выделенной — от группы
	_press(_screen(3), true)
	_move(_screen(6))
	assert_eq(input.preview_sources(), [3] as Array[int])
	_press(Vector2(5, 5), false)
	_press(_screen(1), true)
	_move(_screen(6))
	assert_eq(input.preview_sources(), [0, 1, 2] as Array[int])
	_press(Vector2(5, 5), false)
