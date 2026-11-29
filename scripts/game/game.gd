class_name Game extends Node2D
## Игровая партия: владеет Sim, собирает отображение, HUD и ввод.
##
## Порядок использования: instantiate Game.tscn → setup(level, mode, options) → add_controller(...).
## options["speed"] — ступень Balance.GAME_SPEEDS, выбранная перед боем; в бою не меняется. Без него
## остаётся множитель ядра (1×): так собирают партию инструменты и тесты.
## setup можно звать до или после добавления в дерево, но только один раз.
## Узлы из $Controllers обрабатываются только в состоянии PLAYING
## (кому нужен ход в паузе — задаёт себе process_mode = ALWAYS).
## Колбэки *_sink подменяются снаружи; по умолчанию restart и menu идут в SceneRouter.
## «Завоевание»: перезапуска нет, выход и закрытие окна посреди боя — сдача после подтверждения,
## итог уходит в ConquestService в finish, «меню» — это меню завоевания.

enum State { LOADING, PLAYING, PAUSED, VICTORY, DEFEAT }

signal command_issued(cmd: Dictionary)  # каждая команда игрока в формате Sim.apply_command
signal state_changed(new_state: State)

const MIN_WINDOW := Vector2i(1280, 720)
const RESULT_DELAY := 0.8  # с: дать увидеть вспышку последнего захвата
const LOSS_COLOR := Color("#ff2d2d")
const FOG_TINT := Color(0.5, 0.52, 0.62)  # затемнение звезды, которую сейчас не видно

var sim: Sim
var local_player_id: int = 1
## По умолчанию sim.apply_command; сеть подменяет. Любой подставленный sink оборачивается записью партии.
var command_sink: Callable:
	set(sink):
		command_sink = func(cmd: Dictionary) -> Variant:
			return sink.call(cmd) if match_log == null else match_log.apply(cmd, sink)
var restart_sink: Callable
var menu_sink: Callable
var next_sink: Callable  # если задан, после победы есть кнопка «Дальше»; в завоевании — переход после боя
var quit_sink: Callable  # выход из игры после сдачи; по умолчанию SceneTree.quit

var level: LevelData
var match_log: MatchLog  # null — партия не записывается
var fog: FogOfWar  # null — тумана войны нет
var cluster_view: ClusterView
var special_lanes: SpecialLaneView
var mode: SceneRouter.Mode = SceneRouter.Mode.RANDOM
var options: Dictionary = {}
var state: State = State.LOADING
var send_pct: float = 1.0
var stepping: bool = false  # идёт sim.step: запуски в это время — вейпоинты

var controllers: Node = Node.new()
var palette: Palette
var background: Background
var lane_view: LaneView
var fleet_layer: FleetLayer
var star_views: Dictionary = {}  # id звезды -> StarView
var overlay: GameOverlay
var fx: GameFx
var camera: CameraRig
var input_controller: InputController
var hud: Hud
var upgrade_menu: UpgradeMenu
var pause_menu: PauseMenu
var result_panel: ResultPanel
var surrender_dialog: ModalDialog  # открытое подтверждение сдачи, иначе null


func _init() -> void:
	controllers.name = "Controllers"
	controllers.process_mode = Node.PROCESS_MODE_DISABLED
	add_child(controllers)


func _ready() -> void:
	get_window().min_size = MIN_WINDOW
	get_viewport().size_changed.connect(_on_viewport_resized)
	if camera != null:
		camera.make_current()
		camera.fit()
	AudioService.play_music(&"battle")
	_update_auto_quit()


func setup(level_data: LevelData, game_mode: SceneRouter.Mode, game_options: Dictionary) -> void:
	assert(sim == null, "Game.setup вызывается один раз")
	level = level_data
	mode = game_mode
	options = game_options
	sim = Sim.from_level(level)
	if options.has("speed"):
		set_speed(float(options["speed"]))
	local_player_id = int(options.get("local_player_id", SettingsService.local_player_id))
	if command_sink.is_null():
		command_sink = sim.apply_command
	if mode == SceneRouter.Mode.CAMPAIGN and next_sink.is_null():
		# кнопку показывает только победа, а она же и открывает следующий уровень
		var index := SaveService.campaign_ids.find(level.id)
		if index >= 0 and index + 1 < SaveService.campaign_ids.size():
			# читаем только следующий уровень: имя файла кампании равно его id
			var next := LevelIO.load_file(SaveService.CAMPAIGN_DIR.path_join(SaveService.campaign_ids[index + 1] + ".json"))
			if next["ok"]:
				next_sink = SceneRouter.goto_game.bind(next["level"], mode, options)
	palette = Palette.new(SettingsService.colorblind, sim.players)
	# в кампании и обучении тумана нет
	var fog_mode := int(options.get("fog", Visibility.Mode.AUTO)) as Visibility.Mode
	if mode in [SceneRouter.Mode.RANDOM, SceneRouter.Mode.NETWORK, SceneRouter.Mode.CONQUEST] \
			and Visibility.enabled(fog_mode, sim.stars.size()):
		fog = FogOfWar.new(sim, local_player_id)
		fog.update(0.0)
	# в браузере записи нет: файл оттуда не достать
	if SettingsService.match_log and not MenuScreen.web:
		var names: Dictionary = {}
		var difficulty := ""
		for player: PlayerState in sim.players:
			names[player.id] = player_name(player.id)
			if player.is_ai and difficulty.is_empty():
				difficulty = PlayerState.DIFFICULTY_NAMES[player.difficulty]
		match_log = MatchLog.new(sim, level, {"mode": str(SceneRouter.Mode.find_key(mode)).to_lower(),
				"local": local_player_id, "fog": fog != null, "difficulty": difficulty, "names": names})
		sim.star_captured.connect(match_log.capture)

	background = Background.new()
	add_child(background)
	var world := Node2D.new()
	world.name = "World"
	add_child(world)
	cluster_view = ClusterView.new()
	cluster_view.fog = fog
	cluster_view.bind(sim, palette)
	world.add_child(cluster_view)
	lane_view = LaneView.new()
	lane_view.fog = fog
	world.add_child(lane_view)
	lane_view.bind(sim)
	special_lanes = SpecialLaneView.new()
	special_lanes.fog = fog
	special_lanes.bind(sim, palette)
	# за родителем: подсветка пути из LaneView должна лежать поверх штрихов особых рёбер
	special_lanes.show_behind_parent = true
	lane_view.add_child(special_lanes)
	fleet_layer = FleetLayer.new()
	fleet_layer.palette = palette
	fleet_layer.fog = fog
	world.add_child(fleet_layer)
	fleet_layer.bind(sim)
	var anomaly_view := AnomalyView.new()
	anomaly_view.fog = fog
	anomaly_view.bind(sim, palette)
	world.add_child(anomaly_view)
	# под звёздами: вспышка встречи у самой звезды не закрывает её число
	var clash_fx := ClashFx.new()
	clash_fx.fog = fog
	clash_fx.bind(sim, palette)
	world.add_child(clash_fx)
	var pulse_fx := PulseFx.new()
	pulse_fx.fog = fog
	pulse_fx.bind(sim)
	world.add_child(pulse_fx)
	for star: StarState in sim.stars:
		var view := StarView.new()
		world.add_child(view)
		view.bind(star, palette)
		star_views[star.id] = view
	var special_stars := SpecialStarView.new()
	special_stars.fog = fog
	special_stars.bind(sim, palette)
	world.add_child(special_stars)
	fx = GameFx.new()
	world.add_child(fx)
	overlay = GameOverlay.new()
	overlay.game = self
	world.add_child(overlay)

	camera = CameraRig.new()
	camera.map_size = Vector2(level.size)
	camera.background = background
	add_child(camera)
	fleet_layer.camera = camera
	input_controller = InputController.new()
	input_controller.game = self
	add_child(input_controller)
	hud = Hud.new(self)
	add_child(hud)
	upgrade_menu = UpgradeMenu.new(self)
	add_child(upgrade_menu)
	pause_menu = PauseMenu.new(self)
	add_child(pause_menu)
	result_panel = ResultPanel.new(self)
	add_child(result_panel)

	sim.star_captured.connect(_on_star_captured)
	sim.fleet_launched.connect(_on_fleet_launched)
	sim.game_over.connect(finish)
	fx.setup(self)
	if fog != null:
		camera.set_area(fog.area)
	camera.fit()
	if is_inside_tree():
		camera.make_current()
	set_state(State.PLAYING)
	_add_ai()
	refresh_views()


## Точка расширения: ИИ-драйвер, сетевой контроллер, туториал.
func add_controller(node: Node) -> void:
	controllers.add_child(node)


## Команда игрока. false — отклонена (sink без результата считается принявшим).
func issue(cmd: Dictionary) -> bool:
	command_issued.emit(cmd)
	var result: Variant = command_sink.call(cmd)
	return result != false


## may_switch — звезду с апгрейдом другого типа перевести на kind (до уровня 1). При действии
## на несколько звёзд выключается: иначе одно нажатие молча срезало бы уровни по всей карте.
func upgrade(star_id: int, kind: StarState.Upgrade, may_switch: bool = true) -> void:
	var star := sim.star_by_id(star_id)
	var command := {"t": "up", "p": local_player_id, "s": star_id, "k": int(kind)}
	if may_switch and star != null and star.upgrade != StarState.Upgrade.NONE and star.upgrade != kind:
		command = {"t": "sw", "p": local_player_id, "s": star_id}
	if not issue(command):
		deny(star_id)


## Отказ: звук и мигание звезды красным.
func deny(star_id: int) -> void:
	Events.deny.emit()
	if star_views.has(star_id):
		(star_views[star_id] as StarView).flash(LOSS_COLOR)
		(star_views[star_id] as StarView).blink_number()


## Только ступени Balance.GAME_SPEEDS: иное значение — ближайшая ступень.
func set_speed(value: float) -> void:
	sim.game_speed = Balance.GAME_SPEEDS[Balance.speed_index(value)]


## with_menu — пауза-меню по Esc, без него — тактическая пауза по Space.
func set_paused(on: bool, with_menu: bool = false) -> void:
	if state != State.PLAYING and state != State.PAUSED:
		return
	pause_menu.visible = on and with_menu
	set_state(State.PAUSED if on else State.PLAYING)


func set_state(new_state: State) -> void:
	state = new_state
	controllers.process_mode = Node.PROCESS_MODE_INHERIT if state == State.PLAYING else Node.PROCESS_MODE_DISABLED
	if state != State.PLAYING:
		input_controller.cancel_drag()
		upgrade_menu.close()
	_update_auto_quit()
	state_changed.emit(state)


func restart() -> void:
	if mode == SceneRouter.Mode.CONQUEST:
		return  # проигранный бой завоевания не переиграть
	if restart_sink.is_valid():
		restart_sink.call()
	else:
		SceneRouter.goto_game(level, mode, options)


func to_menu() -> void:
	var galaxy := ConquestService.galaxy
	if mode == SceneRouter.Mode.CONQUEST and galaxy != null and galaxy.outcome() != Galaxy.Outcome.RUNNING:
		# сдача закончила партию: в меню мимо «Итога партии» не уходим (next_sink задан в finish)
		if next_sink.is_valid():
			next_sink.call()
		else:
			SceneRouter.goto_scene(ConquestService.RESULT_SCENE)
	elif menu_sink.is_valid():
		menu_sink.call()
	elif mode == SceneRouter.Mode.CONQUEST:
		SceneRouter.goto_scene(ConquestService.MENU_SCENE)
	else:
		SceneRouter.goto_menu()


## Поражение стороны игрока: побеждает любой его противник.
func surrender() -> void:
	for player: PlayerState in sim.players:
		if not sim.friendly(player.id, local_player_id):
			finish(player.id)
			return


## Подтверждение сдачи; after — что сделать после неё (выйти в меню, закрыть игру).
## Бой на это время стоит; «Отмена» возвращает как было.
func confirm_surrender(after: Callable = Callable()) -> void:
	if surrender_dialog != null:
		return
	var was_playing := state == State.PLAYING
	set_paused(true, pause_menu.visible)
	surrender_dialog = ModalDialog.new("Бой будет засчитан как поражение.", "Сдаться")
	surrender_dialog.theme = UiTheme.build()
	surrender_dialog.confirmed.connect(func() -> void:
		surrender()
		if after.is_valid():
			after.call())
	# своё окно слоем выше меню паузы и панели итога
	var layer := CanvasLayer.new()
	layer.layer = 5
	surrender_dialog.tree_exited.connect(func() -> void:
		surrender_dialog = null
		layer.queue_free()
		input_controller.process_mode = Node.PROCESS_MODE_INHERIT
		if was_playing:
			set_paused(false))
	# горячие клавиши боя (Space снял бы паузу) под окном молчат
	input_controller.process_mode = Node.PROCESS_MODE_DISABLED
	layer.add_child(surrender_dialog)
	add_child(layer)


## Один кадр партии.
func advance(delta: float) -> void:
	if state != State.PLAYING:
		return
	stepping = true
	sim.step(delta)
	stepping = false
	if match_log != null:
		match_log.tick()
	# в партии на 3-4 игроков локальный выбывает раньше, чем определится победитель
	# в сети выбывший остаётся зрителем (а выбывший хост продолжает считать партию)
	if state == State.PLAYING and mode != SceneRouter.Mode.NETWORK and not sim.side_alive(local_player_id):
		finish(-1)


## Имя участника для экранов: из лобби (options.names), иначе по номеру.
func player_name(id: int) -> String:
	if id == local_player_id:
		return "Вы"
	var names: Dictionary = options.get("names", {})
	if names.has(str(id)):
		return str(names[str(id)])
	var ai := sim.players.any(func(p: PlayerState) -> bool: return p.id == id and p.is_ai)
	return "%s %d" % ["ИИ" if ai else "Игрок", id]


func finish(winner_id: int) -> void:
	if state == State.VICTORY or state == State.DEFEAT:
		return
	# победа команды — победа и для выбывшего её игрока
	var won := winner_id != -1 and sim.friendly(winner_id, local_player_id)
	sim.is_over = true  # после конца туман открывает всё (у клиента сети партию считает хост)
	if match_log != null:
		match_log.finish(winner_id, won)
	pause_menu.visible = false
	set_state(State.VICTORY if won else State.DEFEAT)
	Events.game_over.emit(local_player_id if won else winner_id)
	if mode == SceneRouter.Mode.CONQUEST:
		# итог пишется до показа панели: закрытие окна на ней не повторит бой
		var galaxy := ConquestService.galaxy
		# бой без подготовленной атаки (отладка, тесты сцены) записывать некуда
		if galaxy != null and not galaxy.pending.is_empty():
			ConquestService.finish_battle(won)
		if next_sink.is_null():
			var over := galaxy != null and galaxy.outcome() != Galaxy.Outcome.RUNNING
			next_sink = SceneRouter.goto_scene.bind(
					ConquestService.RESULT_SCENE if over else ConquestService.GALAXY_SCENE)
	var moves := sim.moves_of(local_player_id)
	var stars := ResultPanel.stars_for(won, sim.elapsed, moves, level.challenges)
	if mode == SceneRouter.Mode.CAMPAIGN:
		stars = SaveService.record_result(level.id, won, sim.elapsed, moves, level.challenges)
	result_panel.open(won, stars, sim.elapsed, moves, RESULT_DELAY, winner_id)


## delta двигает плавное появление в тумане.
func refresh_views(delta: float = 0.0) -> void:
	if fog != null:
		fog.player_id = local_player_id
		fog.update(delta)
		camera.set_area(fog.area)
	var simple := sim.stars.size() > StarView.LOD_STARS and camera.zoom.x < StarView.LOD_ZOOM
	for star: StarState in sim.stars:
		var view: StarView = star_views[star.id]
		view.simple = simple
		view.team = sim.team_of(star.owner)
		if fog != null:
			view.visible = fog.is_seen(star.id)
			if not view.visible:
				continue
			view.fogged = not fog.is_visible(star.id)
			view.known_owner = fog.owner_of(star.id)
			view.team = sim.team_of(view.owner_shown())
			var alpha := fog.alpha(star.id)
			view.modulate = Color(FOG_TINT, alpha) if view.fogged else Color(1.0, 1.0, 1.0, alpha)
		var wanted: StringName = SettingsService.skin if star.owner == local_player_id else &"default"
		if view.skin != wanted:
			view.skin = wanted
		view.refresh()
	fleet_layer.refresh()
	input_controller.refresh()
	overlay.queue_redraw()
	hud.refresh()
	upgrade_menu.refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST and mode == SceneRouter.Mode.CONQUEST \
			and (state == State.PLAYING or state == State.PAUSED):
		confirm_surrender(quit_sink if quit_sink.is_valid() else get_tree().quit)


func _exit_tree() -> void:
	if mode == SceneRouter.Mode.CONQUEST:
		get_tree().auto_accept_quit = true


## В бою завоевания окно само не закрывается: сначала подтверждение сдачи.
func _update_auto_quit() -> void:
	if mode == SceneRouter.Mode.CONQUEST and is_inside_tree():
		get_tree().auto_accept_quit = state != State.PLAYING and state != State.PAUSED


func _process(delta: float) -> void:
	if sim == null:
		return
	advance(delta)
	refresh_views(delta)


## Один AIDriver ведёт всех ИИ-игроков. В сети ИИ считает только хост.
func _add_ai() -> void:
	if mode == SceneRouter.Mode.NETWORK and options.get("net_role") != "host":
		return
	if not sim.players.any(func(p: PlayerState) -> bool: return p.is_ai):
		return
	var driver := AIDriver.new()
	add_controller(driver)
	driver.setup(self)


func _on_viewport_resized() -> void:
	if camera != null and not camera.user_moved:
		camera.fit()


func _on_star_captured(star_id: int, old_owner: int, new_owner: int) -> void:
	var view: StarView = star_views[star_id]
	if new_owner == local_player_id:
		view.flash(Color.WHITE)
		overlay.popup(view.star.pos, "+звезда", palette.color_of(new_owner))
	elif old_owner == local_player_id:
		view.flash(LOSS_COLOR)
	else:
		view.flash(palette.color_of(new_owner))
	Events.star_captured.emit(star_id, old_owner, new_owner)


func _on_fleet_launched(fleet_id: int) -> void:
	# вейпоинты шлют по кораблю на каждом шаге — без звука
	if stepping:
		return
	for fleet: FleetState in sim.fleets:
		if fleet.id == fleet_id:
			Events.fleet_sent.emit(fleet.owner, fleet.count)
			return
