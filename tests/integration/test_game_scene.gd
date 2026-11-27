extends GutTest
## Игровая сцена на duel.json: сборка, команды, итоги партии и маппинг ввода.
## Звезды: 0 — игрок 1, 1 — игрок 2, 2..6 — нейтралы; рёбра 0-2, 0-3, 2-4, 3-4, 4-5, 4-6, 5-1, 6-1.

const SCENE := preload("res://scenes/game/Game.tscn")

var game: Game
var commands: Array[Dictionary] = []


func before_each() -> void:
	commands.clear()
	game = SCENE.instantiate()
	add_child_autofree(game)
	game.setup(LevelIO.load_file("res://data/levels/test/duel.json")["level"], SceneRouter.Mode.RANDOM, {})
	game.command_issued.connect(func(cmd: Dictionary) -> void: commands.append(cmd))
	# партию двигают только сами тесты
	game.set_process(false)
	watch_signals(Events)


func _screen(star_id: int) -> Vector2:
	return game.camera.world_to_screen(game.sim.star_by_id(star_id).pos)


func _button(button: MouseButton, pos: Vector2, pressed: bool, shift: bool = false, double: bool = false) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.position = pos
	event.pressed = pressed
	event.shift_pressed = shift
	event.double_click = double
	game.input_controller.handle(event)


func _move(pos: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = pos
	game.input_controller.handle(event)


func _click(star_id: int, button: MouseButton = MOUSE_BUTTON_LEFT, shift: bool = false) -> void:
	_button(button, _screen(star_id), true, shift)
	_button(button, _screen(star_id), false, shift)


func _drag(from: Vector2, to: Vector2, button: MouseButton = MOUSE_BUTTON_LEFT) -> void:
	_button(button, from, true)
	_move(to)
	_button(button, to, false)


func _key(key: Key, ctrl: bool = false) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = key
	event.keycode = key
	event.ctrl_pressed = ctrl
	event.pressed = true
	game.input_controller.handle(event)


func test_setup_builds_views_for_all_stars() -> void:
	assert_eq(game.star_views.size(), game.sim.stars.size())
	for star: StarState in game.sim.stars:
		var view: StarView = game.star_views[star.id]
		assert_eq(view.position, star.pos)
		assert_true(view.is_inside_tree())
	assert_eq(game.state, Game.State.PLAYING)


func test_add_controller_puts_node_under_controllers() -> void:
	var node := Node.new()
	game.add_controller(node)
	assert_eq(node.get_parent(), game.get_node("Controllers"))


func test_command_issued_reaches_sim() -> void:
	var ok := game.issue({"t": "send", "p": 1, "src": [0], "dst": 2, "pct": 0.5})
	assert_true(ok)
	assert_eq(commands.size(), 1)
	assert_eq(game.sim.fleets.size(), 1)
	assert_signal_emitted_with_parameters(Events, "fleet_sent", [1, 15])


func test_command_sink_replaces_local_apply() -> void:
	var sunk: Array[Dictionary] = []
	game.command_sink = func(cmd: Dictionary) -> bool:
		sunk.append(cmd)
		return true
	game.issue({"t": "send", "p": 1, "src": [0], "dst": 2, "pct": 1.0})
	assert_eq(sunk.size(), 1)
	assert_eq(game.sim.fleets.size(), 0)


func test_victory_state_on_sim_game_over() -> void:
	game.sim.star_by_id(1).owner = 0
	game.advance(Balance.FIXED_DT)
	assert_eq(game.state, Game.State.VICTORY)
	assert_signal_emitted_with_parameters(Events, "game_over", [1])
	assert_eq(game.controllers.process_mode, Node.PROCESS_MODE_DISABLED)


func test_defeat_state_on_sim_game_over() -> void:
	game.sim.star_by_id(0).owner = 0
	game.advance(Balance.FIXED_DT)
	assert_eq(game.state, Game.State.DEFEAT)


func test_defeat_when_local_player_dead_but_battle_goes_on() -> void:
	game.sim.star_by_id(0).owner = 3
	game.advance(Balance.FIXED_DT)
	assert_eq(game.state, Game.State.DEFEAT)
	assert_signal_emitted_with_parameters(Events, "game_over", [-1])


func test_waypoint_fleets_do_not_emit_fleet_sent() -> void:
	game.issue({"t": "wp", "p": 1, "src": 0, "dst": 2})
	for i: int in 120:
		game.advance(Balance.FIXED_DT)
	assert_gt(game.sim.fleets.size(), 0)
	assert_signal_not_emitted(Events, "fleet_sent")


func test_stars_for_result() -> void:
	assert_eq(ResultPanel.stars_for(false, 10.0, 1, {"time_s": 180, "max_moves": 20}), 0)
	assert_eq(ResultPanel.stars_for(true, 200.0, 30, {"time_s": 180, "max_moves": 20}), 1)
	assert_eq(ResultPanel.stars_for(true, 100.0, 30, {"time_s": 180, "max_moves": 20}), 2)
	assert_eq(ResultPanel.stars_for(true, 100.0, 5, {"time_s": 180, "max_moves": 20}), 3)
	assert_eq(ResultPanel.stars_for(true, 100.0, 5, {}), 1, "цели нет — звезды нет")
	assert_eq(ResultPanel.stars_for(true, 100.0, 5, {"time_s": 180}), 2)
	assert_eq(ResultPanel.stars_for(true, 100.0, 5, {"max_moves": 20}), 2)


func test_victory_without_challenges_hides_stars() -> void:
	var battle := _random_battle(SceneRouter.Mode.RANDOM)
	assert_true(battle.level.challenges.is_empty())
	battle.finish(battle.local_player_id)
	assert_false(battle.result_panel.star_row.visible)
	assert_eq(battle.result_panel.title.text, "Победа!")
	assert_string_contains(battle.result_panel.summary.text, "Ходов")


func test_palette_takes_player_color_from_level() -> void:
	var level: LevelData = LevelIO.load_file("res://data/levels/test/duel.json")["level"]
	level.players[0].color = Color("#00ff00")
	var battle: Game = SCENE.instantiate()
	add_child_autofree(battle)
	battle.setup(level, SceneRouter.Mode.RANDOM, {})
	battle.set_process(false)
	assert_eq(battle.palette.color_of(1), Color("#00ff00"))
	assert_eq(battle.palette.color_of(2), level.players[1].color)
	assert_eq(battle.palette.color_of(0), Palette.NEUTRAL)
	assert_true(Palette.new(true, battle.sim.players).colorblind, "метки для дальтоников включаются")


func test_click_own_star_selects_it() -> void:
	_click(0)
	assert_eq(game.input_controller.selection, [0] as Array[int])
	assert_true((game.star_views[0] as StarView).selected)
	assert_eq(commands.size(), 0)


func test_click_target_sends_with_chosen_pct() -> void:
	_click(0)
	_key(KEY_2)
	_click(2)
	assert_eq(commands, [{"t": "send", "p": 1, "src": [0], "dst": 2, "pct": 0.5}] as Array[Dictionary])
	assert_eq(game.sim.fleets.size(), 1)


func test_drag_from_own_star_to_target_sends() -> void:
	_drag(_screen(0), _screen(3))
	assert_eq(commands, [{"t": "send", "p": 1, "src": [0], "dst": 3, "pct": 1.0}] as Array[Dictionary])


func test_unreachable_target_denies() -> void:
	_click(0)
	_click(1)  # путь к вражеской звезде идёт через нейтралов
	assert_signal_emitted(Events, "deny")
	assert_eq(game.sim.fleets.size(), 0)
	assert_gt(game.overlay.cross_left, 0.0)


func test_hover_highlights_path() -> void:
	_click(0)
	_move(_screen(2))
	game.input_controller.refresh()
	assert_eq(game.lane_view.path, PackedInt32Array([0, 2]))
	_move(Vector2(-500, -500))
	game.input_controller.refresh()
	assert_eq(game.lane_view.path.size(), 0)


func test_shift_click_and_box_and_ctrl_a() -> void:
	game.sim.star_by_id(2).owner = 1
	_click(0)
	_click(2, MOUSE_BUTTON_LEFT, true)
	assert_eq(game.input_controller.selection, [0, 2] as Array[int])
	_button(MOUSE_BUTTON_LEFT, Vector2(1, 1), true)
	_button(MOUSE_BUTTON_LEFT, Vector2(1, 1), false)
	assert_eq(game.input_controller.selection.size(), 0, "клик по пустому месту снимает выделение")
	_drag(game.camera.world_to_screen(Vector2(0, 0)), game.camera.world_to_screen(Vector2(700, 1080)))
	assert_eq(game.input_controller.selection, [0, 2] as Array[int])
	game.input_controller.selection.clear()
	_key(KEY_A, true)
	assert_eq(game.input_controller.selection, [0, 2] as Array[int])


func test_lost_star_leaves_selection() -> void:
	_click(0)
	game.sim.star_by_id(0).owner = 2
	game.input_controller.refresh()
	assert_eq(game.input_controller.selection.size(), 0)


func test_right_drag_sets_waypoint_and_right_click_clears() -> void:
	_drag(_screen(0), _screen(2), MOUSE_BUTTON_RIGHT)
	assert_eq(game.sim.star_by_id(0).waypoint_target, 2)
	_click(0, MOUSE_BUTTON_RIGHT)
	assert_eq(game.sim.star_by_id(0).waypoint_target, -1)
	assert_eq(commands[1], {"t": "wpc", "p": 1, "src": 0})


func test_upgrade_hotkeys_and_deny() -> void:
	_click(0)
	_key(KEY_Q)
	assert_eq(game.sim.star_by_id(0).upgrade, StarState.Upgrade.SHIELD)
	# другой тип на одной звезде — перевод, повторный сразу — отказ из-за паузы
	_key(KEY_E)
	assert_eq(game.sim.star_by_id(0).upgrade, StarState.Upgrade.PROD)
	assert_signal_not_emitted(Events, "deny")
	_key(KEY_Q)
	assert_signal_emitted(Events, "deny")


func test_double_click_opens_upgrade_menu_and_esc_closes_it() -> void:
	_click(0)
	_button(MOUSE_BUTTON_LEFT, _screen(0), true, false, true)
	_button(MOUSE_BUTTON_LEFT, _screen(0), false)
	assert_eq(game.upgrade_menu.star_id, 0)
	_key(KEY_ESCAPE)
	assert_eq(game.upgrade_menu.star_id, -1)
	assert_eq(game.state, Game.State.PLAYING)


func test_pct_keys_and_shift_wheel() -> void:
	_key(KEY_1)
	assert_eq(game.send_pct, 0.25)
	_button(MOUSE_BUTTON_WHEEL_UP, Vector2(10, 10), true, true)
	assert_eq(game.send_pct, 0.5)
	_key(KEY_4)
	assert_eq(game.send_pct, 1.0)


func test_pause_menu_and_commands_blocked_in_pause() -> void:
	_key(KEY_SPACE)
	assert_eq(game.state, Game.State.PAUSED)
	assert_false(game.pause_menu.visible)
	_click(0)
	assert_eq(game.input_controller.selection.size(), 0)
	game.advance(1.0)
	assert_eq(game.sim.elapsed, 0.0)
	_key(KEY_SPACE)
	assert_eq(game.state, Game.State.PLAYING)
	_key(KEY_ESCAPE)
	assert_true(game.pause_menu.visible)
	_key(KEY_ESCAPE)
	assert_false(game.pause_menu.visible)
	assert_eq(game.state, Game.State.PLAYING)


func test_speed_keys_are_clamped() -> void:
	for i: int in 20:
		_key(KEY_EQUAL)
	assert_eq(game.sim.game_speed, Balance.GAME_SPEED_MAX)
	_key(KEY_F)
	assert_eq(game.sim.game_speed, 1.0)
	for i: int in 20:
		_key(KEY_MINUS)
	assert_eq(game.sim.game_speed, Balance.GAME_SPEED_MIN)


func test_wheel_zooms_to_cursor_and_home_fits() -> void:
	var cursor := Vector2(300, 200)
	var fit_zoom := game.camera.zoom
	var fit_pos := game.camera.position
	var before := game.camera.screen_to_world(cursor)
	_button(MOUSE_BUTTON_WHEEL_UP, cursor, true)
	game.camera.settle()
	assert_gt(game.camera.zoom.x, fit_zoom.x)
	assert_almost_eq(game.camera.screen_to_world(cursor), before, Vector2.ONE * 0.01)
	for i: int in 40:
		_button(MOUSE_BUTTON_WHEEL_UP, cursor, true)
	game.camera.settle()
	assert_almost_eq(game.camera.zoom.x, CameraRig.ZOOM_MAX, 0.001)
	_key(KEY_HOME)
	game.camera.settle()
	assert_eq(game.camera.zoom, fit_zoom)
	assert_eq(game.camera.position, fit_pos)


func _random_battle(mode: SceneRouter.Mode, options: Dictionary = {}) -> Game:
	var params := MapGen.Params.new()
	params.seed = 3
	params.player_count = 2
	var battle: Game = SCENE.instantiate()
	add_child_autofree(battle)
	battle.setup(MapGen.generate(params), mode, options)
	battle.set_process(false)
	return battle


func test_ai_players_get_driver_and_act() -> void:
	var battle := _random_battle(SceneRouter.Mode.RANDOM)
	assert_eq(battle.controllers.get_child_count(), 1, "один драйвер на всех ИИ")
	for i: int in 30 * 60:
		battle.advance(Balance.FIXED_DT)
		for controller: Node in battle.controllers.get_children():
			controller._process(Balance.FIXED_DT)
	assert_gt(battle.sim.moves_of(2), 0)
	assert_eq(battle.sim.moves_of(1), 0, "за человека ИИ не ходит")


func test_network_ai_only_on_host() -> void:
	assert_eq(_random_battle(SceneRouter.Mode.NETWORK, {"net_role": "client"}).controllers.get_child_count(), 0)
	assert_eq(_random_battle(SceneRouter.Mode.NETWORK, {"net_role": "host"}).controllers.get_child_count(), 1)


## Побеждает на уровне кампании с номером index (с нуля), не трогая настоящее сохранение.
func _win_campaign(index: int) -> Game:
	var path := SaveService.path
	var levels := SaveService.levels
	SaveService.path = "user://test_next_save.json"
	SaveService.levels = {}
	var battle: Game = SCENE.instantiate()
	add_child_autofree(battle)
	battle.setup(SaveService.campaign_levels()[index], SceneRouter.Mode.CAMPAIGN, {})
	battle.set_process(false)
	battle.finish(battle.local_player_id)
	if index + 1 < SaveService.campaign_ids.size():
		assert_true(SaveService.is_unlocked(SaveService.campaign_ids[index + 1]), "следующий уровень открыт")
	DirAccess.remove_absolute(SaveService.path)
	SaveService.path = path
	SaveService.levels = levels
	return battle


func test_campaign_victory_has_next_to_following_level() -> void:
	var battle := _win_campaign(0)
	assert_true(battle.result_panel.next_button.visible)
	assert_true(battle.next_sink.is_valid())
	var args := battle.next_sink.get_bound_arguments()
	assert_eq((args[0] as LevelData).id, SaveService.campaign_ids[1])
	assert_eq(args[1], SceneRouter.Mode.CAMPAIGN)
	assert_true(battle.result_panel.star_row.visible, "у уровня кампании есть цели")


## «Дальше» читает файл следующего id, а не всю кампанию по порядку файлов.
func test_next_loads_following_id_only() -> void:
	var ids := SaveService.campaign_ids
	SaveService.campaign_ids = PackedStringArray([ids[0], ids[4]])
	var battle := _win_campaign(0)
	SaveService.campaign_ids = ids
	assert_eq((battle.next_sink.get_bound_arguments()[0] as LevelData).id, ids[4])


func test_last_campaign_level_has_no_next() -> void:
	var battle := _win_campaign(SaveService.campaign_ids.size() - 1)
	assert_eq(battle.state, Game.State.VICTORY)
	assert_false(battle.result_panel.next_button.visible)


func test_random_battle_has_no_next() -> void:
	game.finish(game.local_player_id)
	assert_eq(game.state, Game.State.VICTORY)
	assert_false(game.result_panel.next_button.visible)


func test_click_with_mouse_wobble_still_selects_star() -> void:
	# курсор дрогнул дальше порога и отпущен на той же звезде — это клик, а не drag
	_drag(_screen(0) + Vector2(-8.0, 0.0), _screen(0) + Vector2(8.0, 0.0))
	assert_eq(game.input_controller.selection, [0] as Array[int])
	assert_eq(commands.size(), 0)
