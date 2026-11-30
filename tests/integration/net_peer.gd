extends Node
## Участник сетевой партии для test_net_*.gd, отдельный headless-экземпляр игры:
##   godot --headless --path . res://tests/integration/net_peer.tscn -- <host|client|client2> <порт> <сценарий> <файл результата> [png]
## png — снять в этот файл кадр партии (нужен рендер, без --headless; см. tools/net_shots.gd).
## Сценарии: match — партия до победы; leave — клиент выходит посреди партии; quit — выходит хост;
## rematch — после конца партии хост возвращается в лобби и начинает вторую в той же комнате;
## teams — 2 на 2 через настоящее лобби хоста: host и client против client2 и ИИ;
## fog — партия на 150 звёздах (туман «авто»), каждый проверяет, что рисует только свою видимость.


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
	const FOG_STARS := 150
	const FOG_SHOT := 30.0  # с игрового времени
	const FOG_END := 45.0  # с игрового времени: хост присуждает себе победу
	const ELIMINATED_FOR := 20.0  # с игрового времени: сколько выбывший смотрит партию до победы команды
	## 2 на 2: звёзды 0 (игрок 2) — 1 (союзный игрок 1) — 2 (слабый нейтрал); за стеной из 90
	## нейтральных кораблей — противники 3 и 4.
	const TEAM_LEVEL := {"id": "net_teams", "name": "Команды по сети", "size": [1920, 1080], "seed": 1,
		"players": [{"id": 1, "team": 1}, {"id": 2, "team": 1}, {"id": 3, "team": 2}, {"id": 4, "team": 2}],
		"stars": [
			{"id": 0, "pos": [200, 540], "size": "L", "owner": 2, "ships": 30},
			{"id": 1, "pos": [560, 540], "size": "L", "owner": 1, "ships": 20},
			{"id": 2, "pos": [880, 300], "size": "S", "owner": 0, "ships": 3},
			{"id": 3, "pos": [1480, 540], "size": "L", "owner": 3, "ships": 20},
			{"id": 4, "pos": [1740, 540], "size": "M", "owner": 4, "ships": 10},
			{"id": 5, "pos": [1160, 540], "size": "XL", "owner": 0, "ships": 90}],
		"lanes": [[0, 1], [1, 2], [2, 5], [5, 3], [3, 4]]}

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
	var shot_path: String = ""
	var digests: Dictionary = {}  # игровое время снимка -> хеш состояния
	var seen: Dictionary = {}  # teams и fog: наблюдения, уходят в результат
	var stage: int = 0  # teams: что уже сделано
	var stage_at: float = 0.0
	var lobby_ms: int = 0
	var target_id: int = -1  # match: общая цель группового автопути клиента
	var max_waypoints: int = 0  # match: сколько звёзд игрока 2 одновременно слали на одну
	var last_ships: float = 0.0  # teams: корабли союзной звезды 1 в прошлом кадре
	var last_incoming: int = 0  # teams: летело к ней подкрепления в прошлом кадре

	func _ready() -> void:
		var args := OS.get_cmdline_user_args()
		role = args[0]
		port = args[1].to_int()
		scenario = args[2]
		result_path = args[3]
		shot_path = args[4] if args.size() > 4 else ""
		Engine.max_fps = 60
		Engine.time_scale = TIME_SCALE
		NetSession.failed.connect(func(message: String) -> void: finish({"error": message}))
		NetSession.connection_changed.connect(_on_lobby)
		NetSession.room_changed.connect(_on_room)
		NetSession.lobby_received.connect(_on_lobby_data)
		NetSession.client.message.connect(_on_hub_message)
		NetSession.connect_server("127.0.0.1:%d" % port, role)

	func _on_lobby() -> void:
		if entering:
			for info: Dictionary in NetSession.rooms:
				# второй клиент входит после первого: слоты достаются по порядку входа
				if role != "host" and NetSession.room.is_empty() and info["name"] == scenario \
						and (role == "client" or (info["members"] as Array).size() >= 2):
					NetSession.join_room(str(info["id"]))
					entering = false
			return
		entering = true
		if role == "host":
			NetSession.create_room(scenario)

	func _on_room() -> void:
		if role != "host" or NetSession.in_match or NetSession.room.is_empty():
			return
		if scenario == "teams":
			# команды выбираются в настоящем лобби, старт — в _drive_lobby
			if lobby_ms == 0:
				lobby_ms = Time.get_ticks_msec()
				SceneRouter.goto_scene.call_deferred(NetGameController.LOBBY_SCENE)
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
		if scenario == "fog":
			params.star_count = FOG_STARS
			params.player_count = 4
			params.map_size = MapGen.SIZES[MapGen.size_for(FOG_STARS)]
		var guest: Array = members.filter(func(m: Dictionary) -> bool: return m["id"] != NetSession.player_id)
		var slots: Array[Dictionary] = [
			{"p": 1, "member": "", "difficulty": PlayerState.Difficulty.HARD},
			{"p": 2, "member": guest[0]["id"], "difficulty": -1},
		]
		if scenario == "fog":
			for id: int in [3, 4]:
				slots.append({"p": id, "member": "", "difficulty": PlayerState.Difficulty.HARD})
		NetSession.start_match(MapGen.generate(params), slots)

	## teams: хост настраивает комнату в сцене лобби и жмёт «Старт», когда все вошли.
	func _drive_lobby() -> void:
		var lobby := get_tree().current_scene
		if lobby == null or lobby.scene_file_path != NetGameController.LOBBY_SCENE or NetSession.in_match:
			return
		if lobby.get("level_file") == null:
			lobby.set("level_file", LevelIO.parse(JSON.stringify(TEAM_LEVEL))["level"])
			(lobby.get("source_option") as OptionButton).select(1)
			(lobby.get("team_option") as OptionButton).select(1)
			lobby.set("team_choices", {1: 1, 2: 1, 3: 2, 4: 2})
			lobby.set("choices", {4: PlayerState.Difficulty.EASY})
			lobby.call("update_map")
		if (NetSession.room["members"] as Array).size() < 3 or (lobby.get("start_button") as Button).disabled:
			lobby_ms = Time.get_ticks_msec()
		elif Time.get_ticks_msec() - lobby_ms > 1000:
			_on_lobby_data({"map": LevelIO.to_json(lobby.get("level") as LevelData)})
			first_room = str(NetSession.room["id"])
			(lobby.get("start_button") as Button).pressed.emit()

	## teams: команды, какими участник видел их в лобби.
	func _on_lobby_data(data: Dictionary) -> void:
		var parsed := LevelIO.parse(str(data.get("map", "")))
		if parsed["ok"]:
			seen["lobby_teams"] = (parsed["level"] as LevelData).players.map(
					func(p: PlayerState) -> int: return p.team)

	## Хост получает свой же Broadcast: это ровно то состояние, которое он разослал.
	func _on_hub_message(target: String, args: Array) -> void:
		if role != "host" or target != "FromHost":
			return
		var data: Variant = JSON.parse_string(str(args[0]))
		if data is Dictionary and data.get("k") == "snap":
			_record(data["s"])
			seen["max_snapshot_bytes"] = maxi(int(seen.get("max_snapshot_bytes", 0)),
					JSON.stringify(args[0]).to_utf8_buffer().size())

	## Клиент: вызывается после того, как контроллер применил снимок.
	func _on_snapshot(data: Dictionary) -> void:
		if not data.has("s") or game == null or not is_instance_valid(game) \
				or absf(game.sim.elapsed - float(data["s"]["t"])) > 1e-6:
			return
		var applied := game.sim.to_snapshot()
		var to_progress := _controller().to_progress
		# позиции флотов у клиента сглаживаются между снимками — сравнивается то, что пришло
		for fleet: Dictionary in applied["fleets"]:
			fleet["progress"] = to_progress.get(int(fleet["id"]), fleet["progress"])
		_record(applied)
		if scenario == "teams" and not game.sim.is_alive(game.local_player_id):
			seen["snapshots_eliminated"] = int(seen.get("snapshots_eliminated", 0)) + 1
		elif scenario == "fog":
			# что пришло по сети о скрытом туманом
			var hidden: Array = game.sim.stars.filter(
					func(s: StarState) -> bool: return s.owner != 0 and not game.fog.is_visible(s.id))
			seen["payload_stars"] = (data["s"]["stars"] as Array).size()
			seen["payload_hidden_owned"] = maxi(int(seen.get("payload_hidden_owned", 0)), hidden.size())

	func _record(s: Dictionary) -> void:
		var parts: PackedStringArray = []
		for d: Dictionary in s["stars"]:
			parts.append("%d:%d:%.2f:%s%d:%d" % [d["id"], d["owner"], d["ships"], d["upgrade"],
					d["upgrade_level"], d["waypoint_target"]])
		for d: Dictionary in s["fleets"]:
			parts.append("f%d:%d:%d:%d:%.1f:%s" % [d["id"], d["owner"], d["count"], d["leg"], d["progress"],
					str((d["path"] as Array).map(func(v: Variant) -> int: return int(v)))])
		for d: Dictionary in s["players"]:
			parts.append("p%d:%d" % [d["id"], int(d.get("team", 0))])
		digests["%.4f" % float(s["t"])] = ";".join(parts).md5_text()

	func _process(_delta: float) -> void:
		if Time.get_ticks_msec() - started_ms > WATCHDOG_MS:
			finish({"error": "участник не дождался конца за %d с" % (WATCHDOG_MS / 1000.0)})
			return
		if finished:
			return
		# клиент обновляет список комнат, пока хост не создал свою
		if scenario == "teams" and role == "host" and game == null and not NetSession.room.is_empty():
			_drive_lobby()
		if role != "host" and game == null and NetSession.is_online() and NetSession.room.is_empty() \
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
		if scenario == "teams" or scenario == "fog":
			_observe(controller)
			return
		if role == "host":
			if scenario == "leave" and game.sim.players[1].is_ai:
				finish({"is_ai": true, "difficulty": game.sim.players[1].difficulty,
						"remote": game.sim.players[1].is_remote})
			elif scenario == "quit" and game.sim.elapsed > LEAVE_AT:
				finish({"quit": true})
			if scenario == "match":
				_count_waypoints()
		else:
			if scenario == "match":
				_group_waypoint()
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
					"ai_moves": game.sim.moves_of(1), "speed": game.sim.game_speed, "waypoints": max_waypoints})

	## match: клиент один раз выделяет все звёзды и щёлкает правой по своей; через 3 с снимает так же.
	func _group_waypoint() -> void:
		var own: Array = game.sim.stars.filter(
				func(s: StarState) -> bool: return s.owner == game.local_player_id)
		if (stage == 0 and own.size() < 3) or (stage == 1 and game.sim.elapsed < stage_at + 3.0) or stage > 1:
			return
		if stage == 0:
			stage_at = game.sim.elapsed
			target_id = (own.back() as StarState).id
			var ids: Array[int] = []
			ids.assign(own.map(func(s: StarState) -> int: return s.id))
			game.input_controller.select(ids)
		stage += 1
		for pressed: bool in [true, false]:
			var event := InputEventMouseButton.new()
			event.button_index = MOUSE_BUTTON_RIGHT
			event.position = game.camera.world_to_screen(game.sim.star_by_id(target_id).pos)
			event.pressed = pressed
			game.input_controller.handle(event)

	func _count_waypoints() -> void:
		var per_target: Dictionary = {}
		for star: StarState in game.sim.stars:
			if star.owner == 2 and star.waypoint_target != -1:
				per_target[star.waypoint_target] = int(per_target.get(star.waypoint_target, 0)) + 1
				max_waypoints = maxi(max_waypoints, per_target[star.waypoint_target])

	## teams и fog: наблюдения каждый кадр, после конца партии — результат.
	func _observe(controller: NetGameController) -> void:
		if game.state != Game.State.VICTORY and game.state != Game.State.DEFEAT:
			if scenario == "teams":
				_teams(controller)
			else:
				_fog()
			return
		game.refresh_views()
		var result := seen.duplicate()
		result.merge({"winner": game.sim.winner(), "state": game.state, "digests": digests,
				"title": game.result_panel.title.text,
				"teams": game.sim.players.map(func(p: PlayerState) -> int: return p.team)})
		if game.fog != null:
			result["visible_after_end"] = game.fog.visible.size()
			result["stars"] = game.sim.stars.size()
		finish(result)

	## Проход через союзную звезду и подкрепление шлёт client (игрок 2), наблюдают все у себя;
	## затем хост выбивает игрока 2 и позже отдаёт победу его команде.
	func _teams(controller: NetGameController) -> void:
		var sim := game.sim
		var ally := sim.star_by_id(1)
		var incoming := 0
		for fleet: FleetState in sim.fleets:
			if fleet.owner != 2:
				continue
			if fleet.path == PackedInt32Array([0, 1, 2]) and fleet.leg == 1:
				seen["passed_ally"] = ally.owner == 1
				if fleet.progress > 100.0:
					_shot()
			elif fleet.path == PackedInt32Array([0, 1]):
				incoming += fleet.count
		# флот исчез, а гарнизон союзника вырос на его размер и остался союзным
		if last_incoming > 0 and incoming == 0 and ally.owner == 1 and ally.ships - last_ships >= last_incoming - 0.5:
			seen["reinforced"] = last_incoming
		last_incoming = incoming
		last_ships = ally.ships
		if sim.star_by_id(2).owner == 2:
			seen["far_captured"] = true
		if not sim.is_alive(2):
			seen["eliminated_state"] = game.state
		if role == "client":
			if stage == 0 and game.issue({"t": "send", "p": 2, "src": [0], "dst": 2, "pct": 0.5}):
				stage = 1
			elif stage == 1 and seen.has("far_captured") \
					and game.issue({"t": "send", "p": 2, "src": [0], "dst": 1, "pct": 0.5}):
				stage = 2
			if not sim.is_alive(2) and not controller.status.text.is_empty():
				seen["eliminated_status"] = controller.status.text
		elif role == "host":
			if stage == 0 and seen.has("reinforced"):
				stage = 1
				stage_at = sim.elapsed
				for star: StarState in sim.stars:
					if star.owner == 2:
						star.owner = 0
						star.waypoint_target = -1
				sim.fleets.assign(sim.fleets.filter(func(f: FleetState) -> bool: return f.owner != 2))
			elif stage == 1 and sim.elapsed > stage_at + ELIMINATED_FOR:
				stage = 2
				for star: StarState in sim.stars:
					if sim.team_of(star.owner) == 2:
						star.owner = 1
				sim.fleets.assign(sim.fleets.filter(func(f: FleetState) -> bool: return sim.team_of(f.owner) != 2))

	## Сверяет нарисованное с видимостью этого участника; люди шлют корабли ботом.
	func _fog() -> void:
		var fog := game.fog
		if fog == null:
			finish({"error": "туман не включился"})
			return
		var sim := game.sim
		game.refresh_views()
		var visible := Visibility.compute(sim, game.local_player_id)
		for label: Dictionary in game.fleet_layer.labels:
			var key: Vector3i = label["key"]  # (владелец, откуда, куда)
			if key.x != game.local_player_id and not visible.has(key.y) and not visible.has(key.z):
				seen["leaked_fleets"] = int(seen.get("leaked_fleets", 0)) + 1
		var hidden := sim.fleets.filter(func(f: FleetState) -> bool: return not fog.sees_fleet(f)).size()
		seen["hidden_fleets"] = maxi(int(seen.get("hidden_fleets", 0)), hidden)
		for star: StarState in sim.stars:
			var view: StarView = game.star_views[star.id]
			if view.visible != fog.is_seen(star.id) or (view.visible and view.fogged == visible.has(star.id)):
				seen["leaked_stars"] = int(seen.get("leaked_stars", 0)) + 1
			if not visible.has(star.id) and not game.hud.tooltip_text_for(star).contains("Корабли: ?"):
				seen["leaked_tooltips"] = int(seen.get("leaked_tooltips", 0)) + 1
		seen["visible_ids"] = visible.keys()
		seen["max_hidden_stars"] = maxi(int(seen.get("max_hidden_stars", 0)), sim.stars.size() - visible.size())
		if sim.elapsed >= FOG_SHOT:
			_shot()
		if sim.elapsed >= next_move:
			next_move = sim.elapsed + BOT_PERIOD
			_act()
		if role == "host" and sim.elapsed > FOG_END:
			for star: StarState in sim.stars:
				star.owner = 1
			sim.fleets.clear()

	## Один кадр партии в shot_path (только когда он задан).
	func _shot() -> void:
		if shot_path.is_empty():
			return
		var path := shot_path
		shot_path = ""
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(path)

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
		NetSession.snapshot_received.connect(_on_snapshot)
		if scenario == "teams" or scenario == "fog":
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
