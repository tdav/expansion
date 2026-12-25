extends GutTest
## Payload сетевой партии (NetSession.pack/unpack) и кадры SignalR (SignalRClient.frame/next_frame).

const SessionScript := preload("res://scripts/net/net_session.gd")
const CLIENT := SessionScript.MAX_CLIENT_PAYLOAD
const HOST := SessionScript.MAX_HOST_PAYLOAD


func _deflated(json: String) -> PackedByteArray:
	var payload: PackedByteArray = [SessionScript.FORMAT_DEFLATE]
	payload.append_array(json.to_utf8_buffer().compress(FileAccess.COMPRESSION_DEFLATE))
	return payload


func _plain(json: String) -> PackedByteArray:
	var payload: PackedByteArray = [SessionScript.FORMAT_JSON]
	payload.append_array(json.to_utf8_buffer())
	return payload


func test_small_is_plain_json_big_is_deflate() -> void:
	var command := {"k": "cmd", "c": {"t": "send"}}
	assert_eq(NetSession.pack(command), _plain(JSON.stringify(command)))
	var big := {"k": "lobby", "map": "звезда ".repeat(5000), "slots": ["Игрок №1"]}
	var packed := NetSession.pack(big)
	assert_eq(packed[0], SessionScript.FORMAT_DEFLATE)
	assert_lt(packed.size() * 5, JSON.stringify(big).to_utf8_buffer().size())
	assert_eq(NetSession.unpack(packed, HOST), big)
	# zlib (RFC 1950), а не голый DEFLATE: формат одинаков на всех платформах
	assert_eq(packed[1], 0x78)


func test_incompressible_goes_plain() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 1
	var noise := PackedByteArray()
	for i: int in 300:
		noise.append(rng.randi() % 256)
	var packed := NetSession.pack_json(noise)
	assert_eq(packed[0], SessionScript.FORMAT_JSON)
	assert_eq(packed.slice(1), noise)


## Числа после разбора — те же типы, что были у JSON: их ждут LevelIO.is_int/is_number.
func test_number_types_same_as_json() -> void:
	var snapshot := {"k": "snap", "speed": 1.0, "paused": false, "end": 2, "s": {"t": 1.25, "stars": range(0, 200)}}
	for source: Dictionary in [snapshot, {"k": "cmd", "c": {"p": 2, "src": [1], "pct": 0.5}}]:
		var plain: Dictionary = JSON.parse_string(JSON.stringify(source))
		assert_eq(var_to_str(NetSession.unpack(NetSession.pack(source), HOST)), var_to_str(plain))


func test_garbage_is_empty_dictionary() -> void:
	var cases: Array = [null, 5, "{}", [], {}, PackedByteArray(), PackedByteArray([0]), PackedByteArray([1]),
			PackedByteArray([2, 123, 125]), PackedByteArray([255, 123, 125]), _deflated("[1,2]")]
	for text: String in ["не json", "[1,2]", "5", "{обрыв", ""]:
		cases.append(_plain(text))
	for case: Variant in cases:
		assert_eq(NetSession.unpack(case, HOST), {}, str(case))


func test_broken_deflate_is_empty_dictionary() -> void:
	var good := _deflated(JSON.stringify({"k": "x", "s": "снимок".repeat(100)}))
	var broken: Array[PackedByteArray] = [PackedByteArray([1, 2, 3, 4]), good.slice(0, good.size() - 1), good.slice(0, 5)]
	for payload: PackedByteArray in broken:
		assert_eq(NetSession.unpack(payload, HOST), {})
	assert_engine_error_count(broken.size())


## decompress_dynamic на этом зависает навсегда (Godot 4.7.2 и 4.8) — так гость мог бы подвесить хост.
func test_bytes_after_deflate_stream_do_not_hang() -> void:
	var payload := _deflated(JSON.stringify({"k": "x"}))
	payload.append_array([1, 2, 3])
	assert_eq(NetSession.unpack(payload, CLIENT), {"k": "x"})


func test_unpacked_size_is_limited() -> void:
	var fits := {"k": "cmd", "s": ""}
	fits["s"] = "a".repeat(CLIENT - JSON.stringify(fits).length())
	var json := JSON.stringify(fits)
	assert_eq(json.length(), CLIENT)
	assert_eq(NetSession.unpack(_deflated(json), CLIENT), fits)
	assert_eq(NetSession.unpack(_plain(json), CLIENT), fits)
	# на байт больше предела — уже нет, в обоих форматах; хосту такой размер разрешён
	fits["s"] += "a"
	json = JSON.stringify(fits)
	assert_eq(NetSession.unpack(_deflated(json), CLIENT), {})
	assert_eq(NetSession.unpack(_plain(json), CLIENT), {})
	assert_eq(NetSession.unpack(_deflated(json), HOST), fits)
	# «бомба»: 64 МБ в 64 КБ
	var zeros := PackedByteArray()
	zeros.resize(64 << 20)
	var bomb: PackedByteArray = [SessionScript.FORMAT_DEFLATE]
	bomb.append_array(zeros.compress(FileAccess.COMPRESSION_DEFLATE))
	zeros.clear()
	assert_lt(bomb.size(), 100 * 1024)
	assert_eq(NetSession.unpack(bomb, HOST), {})
	assert_engine_error_count(2)


# --- кадры ---

## Примеры из HubProtocol.md.
func test_frame_matches_spec() -> void:
	assert_eq(SignalRClient.frame([6]).hex_encode(), "029106")
	assert_eq(SignalRClient.send_frame("method", [42]).hex_encode(), "0e960180c0a66d6574686f64912a90")
	assert_eq(SignalRClient.frame([1, {}, "xyz", "method", [42], []]).hex_encode(),
			"11960180a378797aa66d6574686f64912a90")


func test_frame_length_prefix() -> void:
	for size: int in [0x78, 0x7a, 0x7b, 0x3ff0, 0x3ff9, 0x4000, 300000]:
		var body := PackedByteArray()
		body.resize(size)
		var bytes: PackedByteArray = SignalRClient.frame([body])
		var next: Vector2i = SignalRClient.next_frame(bytes, 0)
		assert_eq(next.x + next.y, bytes.size())
		assert_true((MsgPack.new().decode(bytes.slice(next.x)) as Array)[0] == body)
		# ни один обрыв не принимается за целое
		for cut: int in [0, 1, next.x, bytes.size() - 1]:
			assert_eq(SignalRClient.next_frame(bytes.slice(0, cut), 0).y, -1, "обрыв на %d из %d" % [cut, size])


func test_bad_length_rejected_at_once() -> void:
	for text: String in ["00", "8080808080", "ffffffffff", "ffffffff7f", "ffffffff0f", "8080808001"]:
		assert_eq(SignalRClient.next_frame(text.hex_decode(), 0).y, -2, text)
	assert_eq(SignalRClient.next_frame("808040".hex_decode(), 0).y, -1, "ровно 1 МиБ: ждём тело")
	assert_eq(SignalRClient.next_frame("818040".hex_decode(), 0).y, -2, "на байт больше предела")


func test_broadcast_frame_size() -> void:
	var payload := PackedByteArray()
	payload.resize(1000)
	# длина 2, массив 1, тип 1, заголовки 1, nil 1, имя 10, массив 1, bin16 3, потоки 1
	assert_eq(SignalRClient.send_frame("Broadcast", [payload]).size(), 1000 + 2 + 1 + 1 + 1 + 1 + 10 + 1 + 3 + 1)
