extends Node
## Участник сетевой партии для test_net_match.gd, отдельный headless-экземпляр игры:
##   godot --headless --path . res://tests/integration/net_peer.tscn -- <host|client> <порт> <сценарий> <файл результата>
## Сценарии: match — партия до победы; leave — клиент выходит посреди партии; quit — выходит хост;
## rematch — после конца партии хост возвращается в лобби и начинает вторую в той же комнате.


func _ready() -> void:
	# смена сцены на игровую удалит эту сцену, поэтому участник живёт прямо в корне
	get_tree().root.add_child.call_deferred(Peer.new())


class Peer:
	extends Node

	const SPEED := 3.0  # скорость партии у хоста
	const TIME_SCALE := 3.0  # дополнительное ускорение обоих экземпляров
	const WATCHDOG_MS := 150000
	const LEAVE_AT := 6.0  # с игрового времени
	const BOT_PERIOD := 2.0  # с игрового времени

	var role: String
	var port: int
	var scenario: String
	var result_path: String
	var started_ms: int = Time.get_ticks_msec()
	var game: Game
	var finished: bool = false
	var entering: bool = false
	var refresh_ms: int = 0
	var next_move: float = 0.0
	var notice: String = ""
	var previous_id: int = 0  # rematch: id законченной первой партии
	var over_ms: int = 0
	var first_room: String = ""

	func _ready() -> void:
		var args := OS.get_cmdline_user_args()
		role = args[0]
		port = args[1].to_int()
		scenario = args[2]
		result_path = args[3]
		Engine.max_fps = 60
		Engine.time_scale = TIME_SCALE
		NetSession.failed.connect(func(message: String) -> void: finish({"error": message}))
		NetSession.connection_changed.connect(_on_lobby)
		NetSession.room_changed.connect(_on_room)
		NetSession.connect_server("127.0.0.1:%d" % port, role)

	func _on_lobby() -> void:
		if entering:
			for info: Dictionary in NetSession.rooms:
				if role == "client" and NetSession.room.is_empty() and info["name"] == scenario:
					NetSession.join_room(str(info["id"]))
					entering = false
			return
		entering = true
		if role == "host":
			NetSession.create_room(scenario)

	func _on_room() -> void:
		if role != "host" or NetSession.in_match or NetSession.room.is_empty():
			return
		if (NetSession.room["members"] as Array).size() < 2:
			return
		first_room = str(NetSession.room["id"])
		_start_match()

	func _start_match() -> void:
		var members: Array = NetSession.room["members"]
		var params := MapGen.Params.new()
		params.seed = 5
		params.star_count = 12
		var guest: Array = members.filter(func(m: Dictionary) -> bool: return m["id"] != NetSession.player_id)
		var slots: Array[Dictionary] = [
			{"p": 1, "member": "", "difficulty": PlayerState.Difficulty.HARD},
			{"p": 2, "member": guest[0]["id"], "difficulty": -1},
		]
		NetSession.start_match(MapGen.generate(params), slots)

	func _process(_delta: float) -> void:
		if Time.get_ticks_msec() - started_ms > WATCHDOG_MS:
			finish({"error": "участник не дождался конца за %d с" % (WATCHDOG_MS / 1000.0)})
			return
		if finished:
			return
		# клиент обновляет список комнат, пока хост не создал свою
		if role == "client" and game == null and NetSession.is_online() and NetSession.room.is_empty() \
				and Time.get_ticks_msec() - refresh_ms > 500:
			refresh_ms = Time.get_ticks_msec()
			NetSession.refresh_rooms()
		if game == null:
			var current := get_tree().current_scene as Game
			if current != null and current.get_instance_id() != previous_id and current.sim != null \
					and current.controllers.get_child_count() > 0:
				_enter_game(current)
			# rematch: хост дошёл до лобби и начинает вторую партию в той же комнате
			elif role == "host" and previous_id != 0 and not NetSession.in_match and get_tree().current_scene != null \
					and get_tree().current_scene.scene_file_path == NetGameController.LOBBY_SCENE:
				_start_match()
			return
		if not is_instance_valid(game):
			return
		if scenario == "rematch":
			_rematch()
			return
		var controller := _controller()
		if role == "host":
			if scenario == "leave" and game.sim.players[1].is_ai:
				finish({"is_ai": true, "difficulty": game.sim.players[1].difficulty,
						"remote": game.sim.players[1].is_remote})
			elif scenario == "quit" and game.sim.elapsed > LEAVE_AT:
				finish({"quit": true})
		else:
			if scenario == "leave" and game.sim.elapsed > LEAVE_AT:
				finish({"left": true, "elapsed": game.sim.elapsed})
				return
			if game.sim.elapsed >= next_move and game.state == Game.State.PLAYING:
				next_move = game.sim.elapsed + BOT_PERIOD
				_act()
			if controller != null:
				notice = controller.notice
		if game.state == Game.State.VICTORY or game.state == Game.State.DEFEAT:
			finish({"winner": game.sim.winner(), "elapsed": game.sim.elapsed, "state": game.state,
					"accepted": controller.accepted, "rejected": controller.rejected,
					"ai_moves": game.sim.moves_of(1)})

	## Первую партию хост выигрывает принудительно и уходит в лобби; клиент ждёт на экране итогов.
	func _rematch() -> void:
		var over := game.state == Game.State.VICTORY or game.state == Game.State.DEFEAT
		if previous_id == 0:
			if role == "host" and not over and game.sim.elapsed > LEAVE_AT:
				for star: StarState in game.sim.stars:
					star.owner = 1
			elif over:
				if over_ms == 0:
					over_ms = Time.get_ticks_msec()
				elif Time.get_ticks_msec() - over_ms > 1000:
					previous_id = game.get_instance_id()
					if role == "host":
						game.restart()
					game = null
		elif game.get_instance_id() != previous_id and game.sim.elapsed > (LEAVE_AT if role == "host" else 1.0):
			finish({"rematch": true, "same_room": str(NetSession.room.get("id", "")) == first_room})

	func _enter_game(current: Game) -> void:
		game = current
		if first_room.is_empty():
			first_room = str(NetSession.room.get("id", ""))
		if role == "host":
			game.sim.game_speed = SPEED
			return
		game.menu_sink = func() -> void: finish({"menu": true, "message": notice})
		# чужая команда: хост обязан её отклонить
		var foreign: Array = game.sim.stars.filter(func(s: StarState) -> bool: return s.owner == 1)
		NetSession.send_to_host({"k": "cmd", "c": {"t": "send", "p": 1,
				"src": [(foreign[0] as StarState).id], "dst": 0, "pct": 1.0}})

	## Бот как в tools/bot_run.gd: всё с сильнейшей звезды в ближайшую достижимую чужую.
	func _act() -> void:
		var sim := game.sim
		var source: StarState = null
		for star: StarState in sim.stars:
			if star.owner == game.local_player_id and (source == null or star.ships > source.ships):
				source = star
		if source == null:
			return
		var target: StarState = null
		for star: StarState in sim.stars:
			if star.owner == game.local_player_id or sim.path_for(game.local_player_id, source.id, star.id).is_empty():
				continue
			if target == null or source.pos.distance_squared_to(star.pos) < source.pos.distance_squared_to(target.pos):
				target = star
		if target != null:
			game.issue({"t": "send", "p": game.local_player_id, "src": [source.id], "dst": target.id, "pct": 1.0})

	func _controller() -> NetGameController:
		for node: Node in game.controllers.get_children():
			if node is NetGameController:
				return node
		return null

	## Пишет результат и выходит. Хост задерживается, чтобы последний снимок дошёл до клиента.
	func finish(result: Dictionary) -> void:
		if finished:
			return
		finished = true
		var file := FileAccess.open(result_path + ".tmp", FileAccess.WRITE)
		file.store_string(JSON.stringify(result))
		file.close()
		DirAccess.rename_absolute(result_path + ".tmp", result_path)
		var delay := 2.0 if role == "host" and not result.has("quit") else 0.0
		await get_tree().create_timer(delay, true, false, true).timeout
		get_tree().quit()
