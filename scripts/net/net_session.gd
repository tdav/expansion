extends Node
## Сетевой сеанс (автолоад NetSession): соединение с хабом, комната, обмен payload и запуск партии.
## Живёт между сценами: лобби и игра только читают состояние и слушают сигналы.
##
## Протокол payload — JSON-объект с ключом "k":
##   хост → комната (Broadcast):
##     {"k":"lobby","map":<JSON уровня>,"slots":["строка слота",…]}  — комната до старта
##     {"k":"lobby","busy":true}  — кто-то вошёл посреди партии
##     {"k":"start","level":<JSON уровня>,"members":{<id соединения>: <id игрока>},"fog":0..2,
##      ["names":{"<id игрока>": имя}]}
##       fog — Visibility.Mode, один на всех; туман только на клиентах: снимок всем идёт полным
##       команды партии — поле team игроков внутри level
##     {"k":"snap","s":<Sim.to_snapshot()>,"speed":x,"paused":bool[,"end":<id победителя | -1>]}
##     {"k":"end","w":<id победителя | -1>}  — дубль итога: проходит, даже если снимок не влез в лимит
##   клиент → хост (SendToHost):
##     {"k":"cmd","c":<команда Sim.apply_command>}

signal connection_changed  # вошли в лобби или обновили список комнат
signal room_changed  # вошли в комнату, вышли из неё или сменился состав
signal lobby_received(data: Dictionary)  # клиент: хост прислал карту и слоты
signal failed(message: String)  # отказ хаба или неудачное подключение
signal closed(reason: String)  # соединение оборвалось (не по нашей просьбе)
signal host_left
signal member_left(member_id: String)
signal client_payload(sender_id: String, data: Dictionary)  # только у хоста
signal snapshot_received(data: Dictionary)  # только у клиента: "snap" или "end"

const PROTOCOL_VERSION := 2  # 2: до 6 игроков в партии
const DEFAULT_PORT := 5080
## Схемы адреса -> [схема WebSocket, порт по умолчанию]. Без схемы — ws и DEFAULT_PORT.
const SCHEMES: Dictionary[String, Array] = {
	"ws": ["ws", 80], "http": ["ws", 80], "wss": ["wss", 443], "https": ["wss", 443],
}
## Команда клиента крошечная; всё крупнее — мусор или попытка подвесить хост.
const MAX_CLIENT_PAYLOAD := 4096
## Сервер рвёт соединение на сообщениях больше 256 КБ. Предел — для payload уже после экранирования
## (строкой внутри arguments); запас — на обёртку вызова.
const MAX_HOST_PAYLOAD := 250 * 1024
const HOST_LEFT_TEXT := "Хост покинул игру"

var client: SignalRClient = SignalRClient.new()
var player_id: String = ""  # id своего соединения; пусто, пока не вошли в лобби
var rooms: Array = []  # RoomInfo из JoinLobby
var room: Dictionary = {}  # RoomInfo своей комнаты; пусто вне комнаты
var in_match: bool = false
var last_lobby: Dictionary = {}
var last_snapshot: Dictionary = {}
var last_end: Dictionary = {}  # клиент: сообщение "end", если оно пришло раньше, чем собралась сцена
var lost_reason: String = ""  # почему пропала комната: партия читает это, если сигнал пришёл до неё
var pending: Dictionary = {}  # id вызова -> Callable(result)
var player_name: String = ""


func _ready() -> void:
	add_child(client)
	client.connected.connect(func() -> void:
		call_hub("JoinLobby", [player_name, PROTOCOL_VERSION], on_joined_lobby))
	client.disconnected.connect(_on_disconnected)
	client.completion.connect(_on_completion)
	client.message.connect(on_message)


## "хост[:порт]" или "ws|wss|http|https://хост[:порт][/]" -> адрес хаба; пусто, если строка не годится.
## Единственное место разбора: сюда же приходит адрес страницы из браузера.
static func hub_url(address: String) -> String:
	var rest := address.strip_edges()
	var scheme := "ws"
	var port := DEFAULT_PORT
	var scheme_end := rest.find("://")
	if scheme_end >= 0:
		var known: Array = SCHEMES.get(rest.left(scheme_end).to_lower(), [])
		if known.is_empty():
			return ""
		scheme = known[0]
		port = known[1]
		# адрес, скопированный из браузера, кончается на «/»
		rest = rest.substr(scheme_end + 3).trim_suffix("/")
	var parts := rest.split(":")
	if parts.size() > 2 or parts[0].is_empty():
		return ""
	for bad: String in [" ", "/", "?", "#", "@"]:
		if parts[0].contains(bad):
			return ""
	if parts.size() == 2:
		if not parts[1].is_valid_int():
			return ""
		port = parts[1].to_int()
	if port < 1 or port > 65535:
		return ""
	return "%s://%s:%d/game" % [scheme, parts[0], port]


## Раскладывает участников по слотам. choices: id игрока -> -1 (человек) или PlayerState.Difficulty.
## Первый слот всегда хоста, остальные «человеческие» занимаются по порядку входа в комнату.
## Возвращает {"slots": [{"p","member","difficulty"}], "ready": bool}; member пуст у ИИ и свободного слота.
static func assign_slots(player_ids: Array[int], choices: Dictionary, members: Array) -> Dictionary:
	var waiting: Array = members.duplicate()
	var slots: Array[Dictionary] = []
	var ready := true
	for i: int in player_ids.size():
		var difficulty: int = -1 if i == 0 else int(choices.get(player_ids[i], -1))
		var member := ""
		if difficulty == -1:
			if waiting.is_empty():
				ready = false
			else:
				member = str((waiting.pop_front() as Dictionary)["id"])
		slots.append({"p": player_ids[i], "member": member, "difficulty": difficulty})
	return {"slots": slots, "ready": ready and waiting.is_empty()}


func connect_server(address: String, name_text: String) -> void:
	var url := hub_url(address)
	if url.is_empty():
		failed.emit("Адрес должен быть вида IP, IP:порт или https://адрес.")
		return
	close()
	player_name = name_text
	lost_reason = ""
	if client.connect_to(url) != OK:
		failed.emit("Не удалось подключиться к серверу")


func is_online() -> bool:
	return not player_id.is_empty()


func is_host() -> bool:
	return not room.is_empty() and room.get("hostId") == player_id


## Обновляет список комнат: сервер сам его не рассылает.
func refresh_rooms() -> void:
	call_hub("JoinLobby", [player_name, PROTOCOL_VERSION], on_joined_lobby)


func create_room(room_name: String) -> void:
	_reset_room()
	call_hub("CreateRoom", [room_name], _on_entered_room)


func join_room(room_id: String) -> void:
	_reset_room()
	call_hub("JoinRoom", [room_id], _on_entered_room)


func leave_room() -> void:
	if room.is_empty():
		return
	client.send("LeaveRoom", [])
	_reset_room()
	room_changed.emit()


## Полный выход: комната и соединение.
func close() -> void:
	player_id = ""
	rooms = []
	pending.clear()
	_reset_room()
	client.close()


func send_to_host(data: Dictionary) -> void:
	client.send("SendToHost", [JSON.stringify(data)])


func broadcast(data: Dictionary) -> void:
	var text := JSON.stringify(data)
	# ponytail: огромный снимок пропускаем целиком; дельты или сжатие — если карты дорастут до тысяч флотов
	var size := JSON.stringify(text).to_utf8_buffer().size()
	if size > MAX_HOST_PAYLOAD:
		push_warning("NetSession: сообщение %d байт не отправлено" % size)
		return
	client.send("Broadcast", [text])


## Хост начинает партию: настраивает игроков уровня по слотам из assign_slots и рассылает старт.
## speed — индекс Balance.GAME_SPEEDS, выбранный хостом в лобби; клиентам темп приходит в снимках ("speed").
func start_match(level: LevelData, slots: Array[Dictionary], fog: Visibility.Mode = Visibility.Mode.AUTO,
		speed: int = Balance.GAME_SPEED_DEFAULT) -> void:
	var members: Dictionary = {}
	var names: Dictionary = {}
	for slot: Dictionary in slots:
		for player: PlayerState in level.players:
			if player.id != int(slot["p"]):
				continue
			var member := str(slot["member"])
			player.team = int(slot.get("team", player.team))
			if slot.has("name"):
				names[str(player.id)] = str(slot["name"])
			player.is_ai = member.is_empty()
			player.is_remote = not member.is_empty() and member != player_id
			if player.is_ai:
				player.difficulty = int(slot["difficulty"]) as PlayerState.Difficulty
			player.prod_bonus = AI.HARD_PROD_BONUS \
					if player.is_ai and player.difficulty == PlayerState.Difficulty.HARD else 1.0
			if not member.is_empty():
				members[member] = player.id
	var data := {"k": "start", "level": LevelIO.to_json(level), "members": members, "fog": int(fog), "names": names}
	broadcast(data)
	# хост без своего слота (так его использует тест) смотрит за первым игроком
	_launch(level, {"net_role": "host", "members": members, "fog": fog_of(data), "names": names,
			"local_player_id": int(members.get(player_id, level.players[0].id)),
			"speed": Balance.GAME_SPEEDS[clampi(speed, 0, Balance.GAME_SPEEDS.size() - 1)]})


## Режим тумана из сообщения «старт»; без поля или с негодным значением — «авто».
static func fog_of(data: Dictionary) -> int:
	var value: Variant = data.get("fog")
	if LevelIO.is_int(value) and int(value) >= 0 and int(value) < Visibility.TITLES.size():
		return int(value)
	return Visibility.Mode.AUTO


func call_hub(target: String, args: Array, on_done: Callable) -> void:
	var id := client.invoke(target, args)
	if id < 0:
		failed.emit("Нет соединения с сервером")
		return
	pending[id] = on_done


func on_joined_lobby(result: Dictionary) -> void:
	player_id = str(result["playerId"])
	rooms = result["rooms"]
	connection_changed.emit()


## Разбор вызовов клиента от сервера. Payload чужой — проверяется до использования.
func on_message(target: String, args: Array) -> void:
	match target:
		"RoomUpdated":
			if not room.is_empty() and args[0]["id"] == room["id"]:
				room = args[0]
				room_changed.emit()
				# вошедшему посреди партии объясняем, чего он ждёт
				if in_match and is_host():
					broadcast({"k": "lobby", "busy": true})
		"MemberLeft":
			member_left.emit(str(args[0]))
		"HostLeft":
			_reset_room()
			lost_reason = HOST_LEFT_TEXT
			host_left.emit()
			room_changed.emit()
		"FromClient":
			var text := str(args[1])
			if is_host() and text.length() <= MAX_CLIENT_PAYLOAD:
				var data := _parse(text)
				if data.get("k") == "cmd":
					client_payload.emit(str(args[0]), data)
		"FromHost":
			# Broadcast доходит и до самого хоста
			if not is_host():
				_on_host_payload(_parse(str(args[0])))


func _on_host_payload(data: Dictionary) -> void:
	match data.get("k"):
		"lobby":
			if not in_match:
				last_lobby = data
				lobby_received.emit(data)
		"start":
			if in_match or not data.get("level") is String or not data.get("members") is Dictionary:
				return
			var parsed := LevelIO.parse(data["level"] as String)
			var members: Dictionary = data["members"]
			if parsed["ok"] and members.has(player_id):
				var names: Variant = data.get("names")
				_launch(parsed["level"] as LevelData,
						{"net_role": "client", "local_player_id": int(members[player_id]), "fog": fog_of(data),
						"names": names if names is Dictionary else {}})
		"snap":
			if in_match:
				last_snapshot = data
				snapshot_received.emit(data)
		"end":
			if in_match:
				last_end = data
				snapshot_received.emit(data)


func _parse(text: String) -> Dictionary:
	var json := JSON.new()
	if json.parse(text) != OK or not json.data is Dictionary:
		return {}
	return json.data


func _launch(level: LevelData, options: Dictionary) -> void:
	in_match = true
	last_snapshot = {}
	last_end = {}
	SceneRouter.goto_game(level, SceneRouter.Mode.NETWORK, options)
	# подключается после setup из SceneRouter, значит игра к этому моменту уже собрана
	get_tree().scene_changed.connect(func() -> void:
		var game := get_tree().current_scene as Game
		if game != null:
			var controller := NetGameController.new()
			game.add_controller(controller)
			controller.setup(game), CONNECT_ONE_SHOT)


func _reset_room() -> void:
	room = {}
	in_match = false
	last_lobby = {}
	last_snapshot = {}
	last_end = {}
	lost_reason = ""


func _on_entered_room(result: Dictionary) -> void:
	room = result
	room_changed.emit()


func _on_completion(id: int, result: Variant, error: String) -> void:
	if not pending.has(id):
		return
	var on_done: Callable = pending[id]
	pending.erase(id)
	if not error.is_empty():
		failed.emit(error)
	elif result is Dictionary:
		on_done.call(result)


func _on_disconnected(reason: String) -> void:
	# close() сам обнуляет player_id: такой разрыв — наш, о нём никому не сообщаем
	var was_online := is_online()
	player_id = ""
	rooms = []
	pending.clear()
	_reset_room()
	if was_online:
		lost_reason = reason
		closed.emit(reason)
	elif reason != "Соединение закрыто":
		failed.emit(reason)
