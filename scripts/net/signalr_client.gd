class_name SignalRClient
extends Node
## Клиент SignalR поверх WebSocketPeer: без negotiate, JSON hub protocol версии 1
## (dotnet/aspnetcore, src/SignalR/docs/specs/HubProtocol.md).
## Каждое сообщение — JSON-объект, закрытый байтом 0x1E.

signal connected
## Приходит ровно один раз на каждое connect_to, включая неудачное подключение и close().
signal disconnected(reason: String)
## Вызов метода клиента сервером. Числа из JSON приходят как float.
signal message(target: String, args: Array)
## Ответ на invoke; error пуст при успехе.
signal completion(invocation_id: int, result: Variant, error: String)

enum State { IDLE, CONNECTING, HANDSHAKE, OPEN }
enum Type { INVOCATION = 1, COMPLETION = 3, PING = 6, CLOSE = 7 }

const RECORD_SEPARATOR: int = 0x1E
const PING_INTERVAL_MS: int = 15000
const SERVER_TIMEOUT_MS: int = 30000
const CONNECT_TIMEOUT_MS: int = 10000
## Снимки боя крупнее стандартных 64 КБ WebSocketPeer.
const BUFFER_SIZE: int = 1 << 20

var _state: State = State.IDLE
var _peer: WebSocketPeer
var _buffer: PackedByteArray = []
var _next_id: int = 0
var _pending: Dictionary = {}   # id вызова -> true
var _last_sent_ms: int = 0
var _last_received_ms: int = 0


func _init() -> void:
	# пауза игры не должна обрывать соединение
	process_mode = Node.PROCESS_MODE_ALWAYS


## url вида ws://host:5080/game или wss://host:443/game. Об успехе сообщит connected.
func connect_to(url: String) -> Error:
	close()
	var peer := WebSocketPeer.new()
	peer.inbound_buffer_size = BUFFER_SIZE
	peer.outbound_buffer_size = BUFFER_SIZE
	var error: Error = peer.connect_to_url(url)
	if error != OK:
		return error
	_peer = peer
	_buffer.clear()
	_state = State.CONNECTING
	_last_received_ms = Time.get_ticks_msec()
	return OK


func close() -> void:
	_drop("Соединение закрыто")


## Вызывает метод хаба; ответ придёт сигналом completion. -1, если соединения нет.
func invoke(target: String, args: Array) -> int:
	if _state != State.OPEN:
		return -1
	_next_id += 1
	_pending[_next_id] = true
	_write({"type": Type.INVOCATION, "invocationId": str(_next_id), "target": target, "arguments": args})
	return _next_id


## Вызывает метод хаба без ожидания ответа. Без соединения ничего не делает.
func send(target: String, args: Array) -> void:
	if _state == State.OPEN:
		_write({"type": Type.INVOCATION, "target": target, "arguments": args})


func _process(_delta: float) -> void:
	if _state == State.IDLE:
		return
	var peer: WebSocketPeer = _peer
	peer.poll()
	var ready_state: WebSocketPeer.State = peer.get_ready_state()

	if _state == State.CONNECTING and ready_state == WebSocketPeer.STATE_OPEN:
		_state = State.HANDSHAKE
		_write({"protocol": "json", "version": 1})

	# сначала разбираем пришедшее: в очереди может лежать Close с причиной разрыва
	while peer.get_available_packet_count() > 0:
		_last_received_ms = Time.get_ticks_msec()
		_buffer.append_array(peer.get_packet())
		var end: int = _buffer.find(RECORD_SEPARATOR)
		while end >= 0:
			var record: String = _buffer.slice(0, end).get_string_from_utf8()
			_buffer = _buffer.slice(end + 1)
			_handle(record)
			# обработчик сигнала мог закрыть соединение или открыть новое
			if _peer != peer:
				return
			end = _buffer.find(RECORD_SEPARATOR)

	var now: int = Time.get_ticks_msec()
	if ready_state == WebSocketPeer.STATE_CLOSED:
		_drop("Не удалось подключиться к серверу" if _state == State.CONNECTING else "Связь с сервером потеряна")
	elif _state != State.OPEN and now - _last_received_ms > CONNECT_TIMEOUT_MS:
		_drop("Сервер не отвечает")
	elif _state == State.OPEN and now - _last_received_ms > SERVER_TIMEOUT_MS:
		_drop("Сервер не отвечает")
	elif _state == State.OPEN and now - _last_sent_ms >= PING_INTERVAL_MS:
		_write({"type": Type.PING})


func _write(data: Dictionary) -> void:
	var bytes: PackedByteArray = JSON.stringify(data).to_utf8_buffer()
	bytes.append(RECORD_SEPARATOR)
	_last_sent_ms = Time.get_ticks_msec()
	var error: Error = _peer.send(bytes, WebSocketPeer.WRITE_MODE_TEXT)
	if error != OK:
		push_warning("SignalR: сообщение не отправлено (%s)" % error_string(error))


func _handle(record: String) -> void:
	# JSON.parse_string пишет в лог при мусоре, JSON.parse — молча возвращает ошибку
	var json := JSON.new()
	if json.parse(record) != OK or not json.data is Dictionary:
		_drop("Сервер прислал непонятный ответ")
		return
	var data: Dictionary = json.data

	if _state == State.HANDSHAKE:
		if data.has("error"):
			_drop("Сервер отклонил подключение: %s" % data["error"])
			return
		_state = State.OPEN
		# сервер следит за таймаутом клиента только после первого его Ping:
		# без этого пропавший в первые 15 с игрок навсегда остался бы в комнате
		_write({"type": Type.PING})
		connected.emit()
		return

	match int(data.get("type", 0)):
		Type.INVOCATION:
			message.emit(str(data.get("target", "")), data.get("arguments", []) as Array)
		Type.COMPLETION:
			var id: int = str(data.get("invocationId", "")).to_int()
			if _pending.erase(id):
				var error: String = str(data.get("error", ""))
				# от HubException оставляем только текст для игрока
				var marker: int = error.find("HubException: ")
				if marker >= 0:
					error = error.substr(marker + "HubException: ".length())
				completion.emit(id, data.get("result"), error)
		Type.CLOSE:
			_drop(str(data.get("error", "Сервер закрыл соединение")))


## Единственное место разрыва: освобождает соединение и отвечает на все ждущие вызовы.
func _drop(reason: String) -> void:
	if _state == State.IDLE:
		return
	_state = State.IDLE
	_peer.close()
	_peer = null
	var waiting: Array = _pending.keys()
	_pending.clear()
	for id: int in waiting:
		completion.emit(id, null, reason)
	disconnected.emit(reason)


func _exit_tree() -> void:
	# узел удаляют — сервер должен сразу узнать об уходе игрока; сигналы уже никому не нужны
	if _state != State.IDLE:
		_peer.close()
		_state = State.IDLE
