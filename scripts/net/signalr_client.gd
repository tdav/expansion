class_name SignalRClient
extends Node
## Клиент SignalR поверх WebSocketPeer: без negotiate, MessagePack hub protocol версии 1
## (dotnet/aspnetcore, src/SignalR/docs/specs/HubProtocol.md).
## Рукопожатие — JSON, закрытый байтом 0x1E; дальше каждое сообщение — длина (varint) и массив MessagePack.
## Границы сообщений с границами пакетов WebSocket не связаны.

signal connected
## Приходит ровно один раз на каждое connect_to, включая неудачное подключение и close().
signal disconnected(reason: String)
## Вызов метода клиента сервером; byte[] сервера приходит как PackedByteArray.
signal message(target: String, args: Array)
## Ответ на invoke; error пуст при успехе.
signal completion(invocation_id: int, result: Variant, error: String)

enum State { IDLE, CONNECTING, HANDSHAKE, OPEN }
enum Type { INVOCATION = 1, COMPLETION = 3, PING = 6, CLOSE = 7 }

const RECORD_SEPARATOR: int = 0x1E
const PING_INTERVAL_MS: int = 15000
const SERVER_TIMEOUT_MS: int = 30000
const CONNECT_TIMEOUT_MS: int = 10000
## Снимки боя крупнее стандартных 64 КБ WebSocketPeer. Этот же предел — на одно сообщение сервера.
const BUFFER_SIZE: int = 1 << 20
const MAX_HANDSHAKE: int = 4096
const OLD_SERVER: String = "Сервер не принял подключение: вероятно, он старой версии. Обновите сервер."
## Сервер рвёт соединение на кадрах больше (MaximumReceiveMessageSize, вместе с длиной).
const MAX_SEND_FRAME: int = 256 * 1024
## Виды результата в COMPLETION.
const RESULT_ERROR: int = 1
const RESULT_VALUE: int = 3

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
	_write(frame([Type.INVOCATION, {}, str(_next_id), target, args, []]))
	return _next_id


## Вызывает метод хаба без ожидания ответа. Без соединения ничего не делает.
func send(target: String, args: Array) -> void:
	if _state == State.OPEN:
		_write(send_frame(target, args))


## Кадр вызова без ожидания ответа: по нему отправитель узнаёт размер на проводе.
static func send_frame(target: String, args: Array) -> PackedByteArray:
	return frame([Type.INVOCATION, {}, null, target, args, []])


## Сообщение с длиной впереди.
static func frame(data: Array) -> PackedByteArray:
	var body: PackedByteArray = MsgPack.encode(data)
	var bytes: PackedByteArray = []
	var length: int = body.size()
	while length > 0x7f:
		bytes.append(0x80 | (length & 0x7f))
		length >>= 7
	bytes.append(length)
	bytes.append_array(body)
	return bytes


## Следующий кадр в buffer, начиная с from: (начало тела, длина тела).
## Длина -1 — кадр пришёл не целиком, -2 — длина негодная или больше BUFFER_SIZE.
static func next_frame(buffer: PackedByteArray, from: int) -> Vector2i:
	var length: int = 0
	for i: int in 5:
		if from + i >= buffer.size():
			return Vector2i(from, -1)
		var byte: int = buffer[from + i]
		length |= (byte & 0x7f) << (7 * i)
		if byte < 0x80:
			var start: int = from + i + 1
			if length == 0 or length > BUFFER_SIZE:
				return Vector2i(start, -2)
			return Vector2i(start, length if length <= buffer.size() - start else -1)
	return Vector2i(from, -2)


func _process(_delta: float) -> void:
	if _state == State.IDLE:
		return
	var peer: WebSocketPeer = _peer
	peer.poll()
	var ready_state: WebSocketPeer.State = peer.get_ready_state()

	if _state == State.CONNECTING and ready_state == WebSocketPeer.STATE_OPEN:
		_state = State.HANDSHAKE
		var hello: PackedByteArray = JSON.stringify({"protocol": "messagepack", "version": 1}).to_utf8_buffer()
		hello.append(RECORD_SEPARATOR)
		_write(hello)

	# сначала разбираем пришедшее: в очереди может лежать Close с причиной разрыва
	while peer.get_available_packet_count() > 0:
		_last_received_ms = Time.get_ticks_msec()
		_buffer.append_array(peer.get_packet())
		_read_buffer()
		# обработчик сигнала мог закрыть соединение или открыть новое
		if _peer != peer:
			return

	var now: int = Time.get_ticks_msec()
	if ready_state == WebSocketPeer.STATE_CLOSED:
		# отказ в рукопожатии до нас обычно не доходит: WebSocketPeer теряет пакет, если следом сразу закрытие
		# (GH-125237; в Godot 4.8 ещё так — тест test_oversized_frame_closes_with_reason видит текст Close не всегда)
		match _state:
			State.CONNECTING:
				_drop("Не удалось подключиться к серверу")
			State.HANDSHAKE:
				_drop(OLD_SERVER)
			_:
				_drop("Связь с сервером потеряна")
	elif _state != State.OPEN and now - _last_received_ms > CONNECT_TIMEOUT_MS:
		_drop("Сервер не отвечает")
	elif _state == State.OPEN and now - _last_received_ms > SERVER_TIMEOUT_MS:
		_drop("Сервер не отвечает")
	elif _state == State.OPEN and now - _last_sent_ms >= PING_INTERVAL_MS:
		_write(frame([Type.PING]))


func _write(bytes: PackedByteArray) -> void:
	_last_sent_ms = Time.get_ticks_msec()
	var error: Error = _peer.send(bytes, WebSocketPeer.WRITE_MODE_BINARY)
	if error != OK:
		push_warning("SignalR: сообщение не отправлено (%s)" % error_string(error))


## Разбирает всё, что пришло целиком; остаток ждёт следующего пакета.
func _read_buffer() -> void:
	var peer: WebSocketPeer = _peer
	var from: int = 0
	if _state == State.HANDSHAKE:
		var end: int = _buffer.find(RECORD_SEPARATOR)
		if end > MAX_HANDSHAKE or (end < 0 and _buffer.size() > MAX_HANDSHAKE):
			_drop("Сервер прислал непонятный ответ")
			return
		if end < 0:
			return
		from = end + 1
		_handle_handshake(_buffer.slice(0, end))
	while _peer == peer:
		var next: Vector2i = next_frame(_buffer, from)
		if next.y == -2:
			_drop("Сервер прислал сообщение негодной длины")
			return
		if next.y < 0:
			_buffer = _buffer.slice(from)
			return
		from = next.x + next.y
		_handle(_buffer.slice(next.x, from))


func _handle_handshake(record: PackedByteArray) -> void:
	# JSON.parse_string пишет в лог при мусоре, JSON.parse — молча возвращает ошибку
	var json := JSON.new()
	if json.parse(record.get_string_from_ascii()) != OK or not json.data is Dictionary:
		_drop("Сервер прислал непонятный ответ")
		return
	var data: Dictionary = json.data
	if data.has("error"):
		var text: String = str(data["error"])
		# так отвечает сервер до протокола 3: двоичного протокола у него нет
		if text.contains("is not supported"):
			_drop(OLD_SERVER)
		else:
			_drop("Сервер отклонил подключение: %s" % text)
		return
	_state = State.OPEN
	# сервер следит за таймаутом клиента только после первого его Ping:
	# без этого пропавший в первые 15 с игрок навсегда остался бы в комнате
	_write(frame([Type.PING]))
	connected.emit()


func _handle(body: PackedByteArray) -> void:
	var codec := MsgPack.new()
	var value: Variant = codec.decode(body)
	if not codec.error.is_empty():
		_drop("Сервер прислал испорченное сообщение: %s" % codec.error)
		return
	var data: Array = value if value is Array else []
	var type: Variant = data[0] if not data.is_empty() else null
	# незнакомые типы пропускаются, как велит спецификация
	var valid: bool = type is int
	match type:
		Type.INVOCATION:
			valid = data.size() >= 5 and data[3] is String and data[4] is Array
			if valid:
				message.emit(data[3] as String, data[4] as Array)
		Type.COMPLETION:
			valid = data.size() >= 4 and data[2] is String and data[3] is int \
					and (data.size() >= 5 or not data[3] in [RESULT_ERROR, RESULT_VALUE])
			if valid and _pending.erase((data[2] as String).to_int()):
				var error: String = ""
				if data[3] == RESULT_ERROR:
					error = str(data[4])
					# от HubException оставляем только текст для игрока
					var marker: int = error.find("HubException: ")
					if marker >= 0:
						error = error.substr(marker + "HubException: ".length())
				completion.emit((data[2] as String).to_int(), data[4] if data[3] == RESULT_VALUE else null, error)
		Type.CLOSE:
			_drop(data[1] as String if data.size() >= 2 and data[1] is String else "Сервер закрыл соединение")
	if not valid:
		_drop("Сервер прислал непонятный ответ")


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
