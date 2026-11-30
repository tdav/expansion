extends GutTest
## Клиент SignalR против поддельного сервера: границы сообщений не совпадают с пакетами WebSocket,
## испорченные и вредные сообщения рвут соединение с понятной причиной.

const WAIT_S: float = 5.0

var listener: TCPServer
var server: WebSocketPeer
var client: SignalRClient
var is_open: bool
var reasons: Array[String]
var messages: Array[Array]
var completions: Array[Array]


func before_each() -> void:
	is_open = false
	reasons = []
	messages = []
	completions = []
	server = null
	listener = TCPServer.new()
	assert_eq(listener.listen(0, "127.0.0.1"), OK)
	client = SignalRClient.new()
	add_child_autofree(client)
	client.connected.connect(func() -> void: is_open = true)
	client.disconnected.connect(func(reason: String) -> void: reasons.append(reason))
	client.message.connect(func(target: String, args: Array) -> void: messages.append([target, args]))
	client.completion.connect(func(id: int, result: Variant, error: String) -> void:
		completions.append([id, result, error]))


func after_each() -> void:
	client.close()
	listener.stop()


func _process(_delta: float) -> void:
	if listener != null and listener.is_connection_available():
		server = WebSocketPeer.new()
		server.accept_stream(listener.take_connection())
	if server != null:
		server.poll()


## Подключает клиента и возвращает его рукопожатие.
func _connect() -> Dictionary:
	server = null
	assert_eq(client.connect_to("ws://127.0.0.1:%d/game" % listener.get_local_port()), OK)
	await wait_until(func() -> bool: return server != null and server.get_available_packet_count() > 0, WAIT_S)
	reasons.clear()
	var hello: PackedByteArray = server.get_packet()
	assert_eq(hello[-1], SignalRClient.RECORD_SEPARATOR)
	return JSON.parse_string(hello.slice(0, hello.size() - 1).get_string_from_utf8())


func _open() -> void:
	is_open = false
	await _connect()
	_reply("7b7d1e")
	await wait_until(func() -> bool: return is_open, WAIT_S)
	assert_true(is_open)


func _reply(hex: String) -> void:
	_reply_bytes(hex.hex_decode())


func _reply_bytes(bytes: PackedByteArray) -> void:
	server.send(bytes, WebSocketPeer.WRITE_MODE_BINARY)


func _drop_reason() -> String:
	await wait_until(func() -> bool: return not reasons.is_empty(), WAIT_S)
	assert_eq(reasons.size(), 1)
	return "" if reasons.is_empty() else reasons[0]


func test_handshake_and_message_in_same_packet() -> void:
	assert_eq(await _connect(), {"protocol": "messagepack", "version": 1.0})
	var bytes: PackedByteArray = "7b7d1e".hex_decode()
	bytes.append_array(SignalRClient.send_frame("FromHost", [PackedByteArray([0x1e, 0, 255])]))
	_reply_bytes(bytes)
	await wait_until(func() -> bool: return not messages.is_empty(), WAIT_S)
	assert_eq(messages, [["FromHost", [PackedByteArray([0x1e, 0, 255])]]] as Array[Array])
	# первым после рукопожатия — Ping, двоичным кадром
	await wait_until(func() -> bool: return server.get_available_packet_count() > 0, WAIT_S)
	assert_eq(server.get_packet().hex_encode(), "029106")
	assert_false(server.was_string_packet())


func test_handshake_byte_by_byte() -> void:
	await _connect()
	for byte: String in ["7b", "7d", "1e"]:
		_reply(byte)
	await wait_until(func() -> bool: return is_open, WAIT_S)
	assert_true(is_open)


func test_many_messages_in_one_packet() -> void:
	await _open()
	var bytes := PackedByteArray()
	var expected: Array[Array] = []
	for i: int in 50:
		bytes.append_array(SignalRClient.send_frame("M%d" % i, [i]))
		bytes.append_array(SignalRClient.frame([6]))
		expected.append(["M%d" % i, [i]])
	_reply_bytes(bytes)
	await wait_until(func() -> bool: return messages.size() == 50, WAIT_S)
	assert_eq(messages, expected)


func test_message_split_on_every_byte() -> void:
	await _open()
	var payload := PackedByteArray()
	payload.resize(200)
	payload.fill(0x1e)
	var bytes: PackedByteArray = SignalRClient.send_frame("FromHost", [payload])
	bytes.append_array(SignalRClient.send_frame("Ещё", []))
	for byte: int in bytes:
		_reply_bytes(PackedByteArray([byte]))
	await wait_until(func() -> bool: return messages.size() == 2, WAIT_S)
	assert_eq(messages, [["FromHost", [payload]], ["Ещё", []]] as Array[Array])


func test_completions() -> void:
	await _open()
	for i: int in 4:
		client.invoke("X", [])
	for tail: Array in [["1", 3, {"playerId": "x"}], ["2", 1, "An unexpected error. HubException: Нет мест."], ["3", 2],
			["4", 1, "Другая ошибка"], ["99", 2]]:
		_reply_bytes(SignalRClient.frame([3, {}] + tail))
	await wait_until(func() -> bool: return completions.size() == 4, WAIT_S)
	assert_eq(completions, [[1, {"playerId": "x"}, ""], [2, null, "Нет мест."], [3, null, ""],
			[4, null, "Другая ошибка"]] as Array[Array])


func test_unknown_types_and_extra_fields_ignored() -> void:
	await _open()
	# Ack, Sequence, будущий тип; заголовки и лишнее поле в конце вызова
	for data: Array in [[8, 36], [9, 19], [77, "новое"], [1, {"x": "y"}, null, "A", [], [], "лишнее"]]:
		_reply_bytes(SignalRClient.frame(data))
	await wait_until(func() -> bool: return messages.size() == 1, WAIT_S)
	assert_eq(messages.size(), 1)
	assert_eq(reasons, [] as Array[String])


func test_close_with_and_without_reason() -> void:
	await _open()
	client.invoke("X", [])
	_reply_bytes(SignalRClient.frame([7, "Сервер выключается", false]))
	assert_eq(await _drop_reason(), "Сервер выключается")
	assert_eq(completions, [[1, null, "Сервер выключается"]] as Array[Array], "ждущий вызов получил отказ")
	await _open()
	_reply_bytes(SignalRClient.frame([7, null]))
	assert_eq(await _drop_reason(), "Сервер закрыл соединение")


func test_old_server_without_messagepack() -> void:
	await _connect()
	_reply_bytes("{\"error\":\"The protocol 'messagepack' is not supported.\"}".to_ascii_buffer() + PackedByteArray([0x1e]))
	assert_eq(await _drop_reason(), SignalRClient.OLD_SERVER)
	# настоящий сервер закрывает соединение сразу за ответом
	await _connect()
	server.close()
	assert_eq(await _drop_reason(), SignalRClient.OLD_SERVER)


func test_bad_handshakes() -> void:
	for text: String in ["{\"error\":\"no\"}", "garbage", "[]", "", "x".repeat(5000)]:
		await _connect()
		_reply_bytes(text.to_ascii_buffer() + PackedByteArray([0x1e]))
		assert_ne(await _drop_reason(), "", text.left(20))
	# без конца записи — тоже не копим бесконечно
	await _connect()
	_reply_bytes("x".repeat(5000).to_ascii_buffer())
	assert_eq(await _drop_reason(), "Сервер прислал непонятный ответ")
	assert_false(is_open)


func test_hostile_messages_drop_connection() -> void:
	var short := SignalRClient.send_frame("FromHost", [PackedByteArray([1, 2, 3])])
	short[0] -= 1  # кадр короче содержимого
	var cases: Array[Array] = [
		["00", "негодной длины"], ["ffffffffff", "негодной длины"], ["ffffffff07", "негодной длины"],
		["01c1", "испорченное"], [short.hex_encode(), "обрываются"], ["05ddffffffff", "обрываются"],
		["0591d40102c0", "неподдерживаемый"], ["0291a1", "обрываются"], ["0391a1ff", "UTF-8"],
		["0105", "непонятный"], ["0190", "непонятный"], ["0291c0", "непонятный"], ["0280c0", "лишние"],
		["029101", "непонятный"], ["06960180010190", "обрываются"], ["07960180c0019090", "непонятный"],
		["05940380c002", "непонятный"], ["06940380a13101", "непонятный"],
	]
	for case: Array in cases:
		await _open()
		client.invoke("X", [])
		_reply(case[0])
		assert_string_contains(await _drop_reason(), case[1] as String)
	assert_eq(messages, [] as Array[Array])
