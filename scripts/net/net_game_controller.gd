class_name NetGameController extends Node
## Сетевая партия поверх Game: Game.add_controller(controller), затем controller.setup(game).
## Хост считает Sim, принимает команды клиентов и рассылает снимки; клиент шлёт команды и рисует снимки.

const SNAPSHOT_PERIOD_MS := 100
## Не больше стольких команд от одного отправителя за окно: каждая «send» — это поиск путей по всей карте.
## Человек столько не нажмёт, запас нужен на пачку команд после задержки в сети.
const COMMANDS_PER_WINDOW := 10
const COMMAND_WINDOW_MS := 100
## «wp» и «wpc» считаются отдельно: групповой автопуть — по команде на звезду в одном кадре. Одна такая
## команда — один поиск пути, а одна «send» — до поиска на каждую звезду, так что предел нагрузки прежний.
const WAYPOINTS_PER_STAR := 2
## с игрового времени: на столько вперёд клиент проверяет команду — хост применит её позже снимка
## ponytail: фиксированный запас; при долгой сети или быстром темпе хоста нужен ответ хоста об отказе
const PROBE_AHEAD := 0.25
const EXIT_DELAY := 5.0  # с: сколько висит сообщение об обрыве до выхода в меню
const LOBBY_SCENE := "res://scenes/menus/net/NetLobby.tscn"

var game: Game
var is_host: bool = false
var members: Dictionary = {}  # хост: id соединения -> id игрока
var accepted: int = 0  # команды клиентов, прошедшие проверку
var rejected: int = 0
var last_send_ms: int = 0
var windows: Dictionary = {}  # хост: id соединения (вейпоинты — с «:wp») -> Vector2i(начало окна в мс, команд в окне)
var host_ready: bool = false  # клиент: пришёл хотя бы один снимок — хост принимает команды

var from_progress: Dictionary = {}  # клиент: id флота -> progress на момент прихода снимка
var to_progress: Dictionary = {}  # клиент: id флота -> progress из снимка
var blend_time: float = 0.0
var blend_length: float = SNAPSHOT_PERIOD_MS / 1000.0
var host_paused: bool = false

var status: Label = Label.new()
var notice: String = ""  # непусто — партия оборвана, показано сообщение


func _init() -> void:
	# на паузе и после конца партии обмен продолжается
	process_mode = Node.PROCESS_MODE_ALWAYS


func setup(target: Game) -> void:
	game = target
	is_host = game.options.get("net_role") == "host"
	game.menu_sink = func() -> void:
		NetSession.close()
		SceneRouter.goto_menu()
	# «Заново» в сети нет: после конца партии эта кнопка возвращает в лобби
	game.restart_sink = func() -> void:
		if game.state == Game.State.VICTORY or game.state == Game.State.DEFEAT:
			SceneRouter.goto_scene(LOBBY_SCENE)
	for button: Button in game.pause_menu.find_children("*", "Button", true, false):
		button.visible = button.text != "Заново"
	for button: Button in game.result_panel.find_children("*", "Button", true, false):
		if button.text.begins_with("Ещё раз"):
			button.text = "В лобби (R)"

	var layer := CanvasLayer.new()
	layer.layer = 2
	add_child(layer)
	status.theme = Hud.make_theme(game.palette.font)
	status.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP, Control.PRESET_MODE_MINSIZE, 110)
	status.grow_horizontal = Control.GROW_DIRECTION_BOTH
	status.add_theme_font_size_override("font_size", 26)
	layer.add_child(status)

	# партия кончилась: комната остаётся, и следующий «старт» хоста должен быть принят
	game.state_changed.connect(func(state: Game.State) -> void:
		if state == Game.State.VICTORY or state == Game.State.DEFEAT:
			NetSession.in_match = false)

	NetSession.host_left.connect(show_notice.bind(NetSession.HOST_LEFT_TEXT))
	NetSession.closed.connect(show_notice)
	if is_host:
		members = (game.options.get("members", {}) as Dictionary).duplicate()
		NetSession.client_payload.connect(on_client_payload)
		NetSession.member_left.connect(on_member_left)
		game.sim.game_over.connect(send_snapshot)
		# кто-то мог уйти, пока грузилась сцена
		if not NetSession.room.is_empty():
			var present: Array = (NetSession.room["members"] as Array).map(
					func(m: Dictionary) -> String: return str(m["id"]))
			for id: String in members.keys():
				if not present.has(id):
					on_member_left(id)
		send_snapshot()
	else:
		game.sim.paused = true  # локальная симуляция стоит: состояние приходит от хоста
		game.command_sink = send_command
		game.state_changed.connect(_on_state_changed)
		NetSession.snapshot_received.connect(apply_host_snapshot)
		# итог мог прийти, пока грузилась сцена: берём оба до применения, finish() их не меняет
		for data: Dictionary in [NetSession.last_snapshot, NetSession.last_end]:
			if not data.is_empty():
				apply_host_snapshot(data)
	if not NetSession.lost_reason.is_empty():
		show_notice(NetSession.lost_reason)


## Хост: команда принимается, только если p — слот отправителя; звёзды проверяет Sim.
func on_client_payload(sender_id: String, data: Dictionary) -> bool:
	var slot: int = members.get(sender_id, 0)
	var cmd: Variant = data.get("c")
	var ok := false
	if slot != 0 and game.state == Game.State.PLAYING and cmd is Dictionary:
		var player: Variant = (cmd as Dictionary).get("p")
		if LevelIO.is_int(player) and int(player) == slot:
			var now := Time.get_ticks_msec()
			var waypoint: bool = (cmd as Dictionary).get("t") in ["wp", "wpc"]
			var key := sender_id + (":wp" if waypoint else "")
			var limit := maxi(COMMANDS_PER_WINDOW, WAYPOINTS_PER_STAR * game.sim.stars.size()) if waypoint \
					else COMMANDS_PER_WINDOW
			var window: Vector2i = windows.get(key, Vector2i(now, 0))
			if now - window.x >= COMMAND_WINDOW_MS:
				window = Vector2i(now, 0)
			windows[key] = window + Vector2i(0, 1)
			# через command_sink: так команда клиента попадает в запись партии
			ok = window.y < limit and game.command_sink.call(cmd as Dictionary) != false
	if ok:
		accepted += 1
	else:
		rejected += 1
	return ok


## Хост: звёзды ушедшего переходят под ИИ normal (дизайн §6a).
func on_member_left(member_id: String) -> void:
	if not members.has(member_id):
		return
	var slot: int = members[member_id]
	members.erase(member_id)
	for player: PlayerState in game.sim.players:
		if player.id == slot:
			player.is_ai = true
			player.is_remote = false
			player.difficulty = PlayerState.Difficulty.NORMAL
			player.prod_bonus = 1.0
	# один AIDriver на партию: повторный setup подхватывает нового бота
	var driver: AIDriver = null
	for node: Node in game.controllers.get_children():
		if node is AIDriver:
			driver = node
	if driver == null:
		driver = AIDriver.new()
		game.add_controller(driver)
	driver.setup(game)


## Хост: winner передаётся только из game_over — такой снимок завершает партию у клиентов.
func send_snapshot(winner: Variant = null) -> void:
	var data := {"k": "snap", "s": game.sim.to_snapshot(), "speed": game.sim.game_speed,
			"paused": game.state == Game.State.PAUSED}
	if winner != null:
		data["end"] = winner
	last_send_ms = Time.get_ticks_msec()
	NetSession.broadcast(data)
	# итог дублируется крошечным сообщением: снимок может не пройти по размеру
	if winner != null:
		NetSession.broadcast({"k": "end", "w": winner})


## Клиент: заранее проверяет команду на копии партии (чтобы показать отказ) и шлёт хосту.
## Пока хост не готов или стоит на паузе, он команду отбросит — отказываем сразу.
func send_command(cmd: Dictionary) -> bool:
	if not host_ready or host_paused:
		return false
	if cmd.get("t") in ["wp", "wpc"]:
		# от времени не зависят и меняют только цель и счётчик ходов: проверяем на месте и возвращаем
		# как было — копия партии на каждую звезду группы подвесила бы кадр
		var moves: Dictionary = game.sim.moves.duplicate()
		var source := game.sim.star_by_id(int(cmd["src"]))
		var target := source.waypoint_target if source != null else -1
		if not game.sim.apply_command(cmd):
			return false
		source.waypoint_target = target
		game.sim.moves = moves
		NetSession.send_to_host({"k": "cmd", "c": cmd})
		return true
	var probe := Sim.new()
	probe.graph = game.sim.graph
	for star: StarState in game.sim.stars:
		probe.stars.append(StarState.from_dict(star.to_dict()))
	var snapshot := game.sim.to_snapshot()
	# команда должна проходить и сейчас, и чуть позже: иначе на закрытии блокиратора она пропадёт молча
	for ahead: float in [0.0, PROBE_AHEAD]:
		probe.apply_snapshot(snapshot)
		probe.elapsed += ahead
		if not probe.apply_command(cmd):
			return false
	NetSession.send_to_host({"k": "cmd", "c": cmd})
	return true


## Клиент: применяет снимок, сообщает игре о захватах и запусках, готовит интерполяцию флотов.
## Сообщение {"k":"end"} только завершает партию. Негодные данные хоста пропускаются.
func apply_host_snapshot(data: Dictionary) -> void:
	if game.state == Game.State.VICTORY or game.state == Game.State.DEFEAT:
		return
	if data.get("k") == "end":
		if LevelIO.is_int(data.get("w")):
			game.finish(int(data["w"]))
		return
	var snapshot: Variant = data.get("s")
	var speed: Variant = data.get("speed")
	var paused: Variant = data.get("paused")
	if not snapshot is Dictionary or not LevelIO.is_number(speed) or not paused is bool:
		return
	var sim := game.sim
	var owners: Dictionary = {}
	for star: StarState in sim.stars:
		owners[star.id] = star.owner
	var shown: Dictionary = {}  # id флота -> показанное сейчас состояние
	for fleet: FleetState in sim.fleets:
		shown[fleet.id] = fleet
	var first := to_progress.is_empty() and sim.elapsed == 0.0

	if not sim.apply_snapshot(snapshot as Dictionary):
		return
	host_ready = true
	# темп задал хост (ступень из лобби, у тестов — свой множитель): клиент повторяет его как есть
	game.sim.game_speed = float(speed)
	host_paused = paused
	blend_length = clampf(blend_time, 0.05, 0.3)
	blend_time = 0.0
	from_progress.clear()
	to_progress.clear()
	for fleet: FleetState in sim.fleets:
		var old: FleetState = shown.get(fleet.id)
		to_progress[fleet.id] = fleet.progress
		# новый флот и новое ребро начинаются с нуля
		fleet.progress = old.progress if old != null and old.leg == fleet.leg else 0.0
		from_progress[fleet.id] = fleet.progress

	if not first:
		for star: StarState in sim.stars:
			if owners.has(star.id) and owners[star.id] != star.owner:
				sim.star_captured.emit(star.id, owners[star.id], star.owner)
		for fleet: FleetState in sim.fleets:
			# вейпоинты шлют корабли постоянно — без звука
			if not shown.has(fleet.id) \
					and sim.star_by_id(fleet.path[0]).waypoint_target != fleet.path[fleet.path.size() - 1]:
				sim.fleet_launched.emit(fleet.id)
	if LevelIO.is_int(data.get("end")):
		game.finish(int(data["end"]))


func show_notice(reason: String) -> void:
	if not notice.is_empty() or game.state == Game.State.VICTORY or game.state == Game.State.DEFEAT:
		return
	notice = reason
	# не set_paused: под сообщением проступала бы подсказка «ПАУЗА — Space»
	game.sim.paused = true
	game.input_controller.cancel_drag()
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.75)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.theme = Hud.make_theme(game.palette.font)
	layer.add_child(shade)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.add_child(center)
	var panel := PanelContainer.new()
	center.add_child(panel)
	var margin := MarginContainer.new()
	for side: String in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	panel.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 24)
	margin.add_child(box)
	var label := Label.new()
	label.text = reason
	label.custom_minimum_size.x = 460.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 30)
	box.add_child(label)
	var button := Hud.make_button("В меню", game.to_menu)
	button.size_flags_horizontal = Control.SIZE_SHRINK_END
	button.custom_minimum_size = Vector2(180.0, 48.0)
	box.add_child(button)
	var timer := Timer.new()
	timer.one_shot = true
	timer.timeout.connect(game.to_menu)
	add_child(timer)
	timer.start(EXIT_DELAY)


func _process(delta: float) -> void:
	if game == null:
		return
	var over := game.state == Game.State.VICTORY or game.state == Game.State.DEFEAT
	if is_host:
		if not over and notice.is_empty() and Time.get_ticks_msec() - last_send_ms >= SNAPSHOT_PERIOD_MS:
			send_snapshot()
	else:
		blend_time += delta
		var weight := minf(blend_time / blend_length, 1.0)
		# таймеры особых звёзд идут между снимками плавно; на паузе хоста стоят
		game.sim.view_ahead = 0.0 if host_paused else minf(blend_time, blend_length) * game.sim.game_speed
		for fleet: FleetState in game.sim.fleets:
			if to_progress.has(fleet.id):
				fleet.progress = lerpf(from_progress[fleet.id], to_progress[fleet.id], weight)
	if over or not notice.is_empty():
		status.text = ""
	elif host_paused:
		status.text = "Хост поставил паузу"
	elif not game.sim.is_alive(game.local_player_id):
		status.text = "Вы выбыли — наблюдайте за боем"
	else:
		status.text = ""


## Пауза только у хоста: у клиента Space не действует, а меню по Esc партию не останавливает.
func _on_state_changed(new_state: Game.State) -> void:
	if new_state == Game.State.PAUSED and not game.pause_menu.visible:
		game.set_paused.call_deferred(false)


## Уход посреди партии освобождает место в комнате (для хоста — закрывает её).
## После конца партии комната остаётся: из неё начинают следующую. «В меню» закрывает сеанс само.
func _exit_tree() -> void:
	if game.state != Game.State.VICTORY and game.state != Game.State.DEFEAT:
		NetSession.leave_room()
