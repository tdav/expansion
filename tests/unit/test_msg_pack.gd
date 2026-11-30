extends GutTest
## Кодер MessagePack: эталонные байты из спецификации, круговые прогоны, обрывы и вредные данные.


func _hex(text: String) -> PackedByteArray:
	return text.hex_decode()


func test_reference_bytes_both_ways() -> void:
	var cases: Array[Array] = [
		[null, "c0"], [false, "c2"], [true, "c3"],
		[0, "00"], [127, "7f"], [-1, "ff"], [-32, "e0"],
		[128, "cc80"], [255, "ccff"], [256, "cd0100"], [65535, "cdffff"], [65536, "ce00010000"],
		[0xffffffff, "ceffffffff"], [0x100000000, "cf0000000100000000"], [9223372036854775807, "cf7fffffffffffffff"],
		[-33, "d0df"], [-128, "d080"], [-129, "d1ff7f"], [-32768, "d18000"], [-32769, "d2ffff7fff"],
		[-2147483648, "d280000000"], [-2147483649, "d3ffffffff7fffffff"],
		[-9223372036854775807 - 1, "d38000000000000000"],
		[1.5, "cb3ff8000000000000"], [-0.25, "cbbfd0000000000000"],
		["", "a0"], ["xyz", "a378797a"], ["Я", "a2d0af"],
		[PackedByteArray(), "c400"], [PackedByteArray([1, 2, 255]), "c4030102ff"],
		[[], "90"], [[1, "a", null], "9301a161c0"],
		[{}, "80"], [{"a": 1, "b": [true]}, "82a16101a16291c3"],
	]
	for case: Array in cases:
		assert_eq(MsgPack.encode(case[0]).hex_encode(), case[1] as String, "код %s" % str(case[0]))
		var codec := MsgPack.new()
		assert_eq(codec.decode(_hex(case[1])), case[0], case[1] as String)
		assert_eq(codec.error, "", case[1] as String)


## Формы, которые сам кодер не выбирает, но по спецификации допустимы.
func test_reads_every_allowed_form() -> void:
	var cases: Array[Array] = [
		["cc05", 5], ["cd0005", 5], ["ce00000005", 5], ["cf0000000000000005", 5],
		["d005", 5], ["d10005", 5], ["d200000005", 5], ["d30000000000000005", 5], ["d0ff", -1],
		["ca3fc00000", 1.5], ["d90161", "a"], ["da000161", "a"], ["db0000000161", "a"],
		["c5000107", PackedByteArray([7])], ["c60000000107", PackedByteArray([7])],
		["dc000105", [5]], ["dd0000000105", [5]], ["de0001a16105", {"a": 5}], ["df00000001a16105", {"a": 5}],
	]
	for case: Array in cases:
		var codec := MsgPack.new()
		assert_eq(codec.decode(_hex(case[0])), case[1], case[0] as String)
		assert_eq(codec.error, "", case[0] as String)


func test_sizes_at_boundaries_round_trip() -> void:
	for size: int in [15, 16, 31, 32, 255, 256, 65535, 65536]:
		var bytes := PackedByteArray()
		bytes.resize(size)
		bytes.fill(0xe5)
		var list: Array = []
		list.resize(size)
		list.fill(1)
		var map: Dictionary = {}
		for i: int in size:
			map["k%d" % i] = i
		for value: Variant in ["x".repeat(size), bytes, list, map]:
			var codec := MsgPack.new()
			assert_true(codec.decode(MsgPack.encode(value)) == value, "%d %s" % [size, type_string(typeof(value))])
			assert_eq(codec.error, "")


func test_every_truncation_is_an_error() -> void:
	var value: Array = [1, {}, "7", "FromHost", [PackedByteArray([1, 2, 3]), "Комната", -40000, 1.5,
			{"id": "x", "list": [true, null, 0x100000000]}], []]
	var bytes: PackedByteArray = MsgPack.encode(value)
	for size: int in bytes.size():
		var codec := MsgPack.new()
		assert_null(codec.decode(bytes.slice(0, size)))
		assert_ne(codec.error, "", "обрыв на %d" % size)
	bytes.append(0xc0)
	var extra := MsgPack.new()
	assert_null(extra.decode(bytes))
	assert_eq(extra.error, "лишние байты после значения")


func test_hostile_data_is_rejected_quickly() -> void:
	var start: int = Time.get_ticks_msec()
	for text: String in [
		"c1",  # не используется
		"c70105aa", "c8000105aa", "c90000000105aa", "d405aa", "d505aabb", "d605aabbccdd", "d7050102030405060708",  # ext
		"c6ffffffff", "dbffffffff", "ddffffffff", "dfffffffff", "c6ffffffff01", "ddffffffffc0c0",  # огромные длины
		"cfffffffffffffffff",  # больше int64
		"8101c0", "81c0c0", "8190c0",  # ключ не строка
		"a1ff", "a1c3", "a2c328", "a2c080", "a3e08080", "a3eda080", "a4f4908080", "a4f0808080", "a180", "a3e28228",  # не UTF-8
	]:
		var codec := MsgPack.new()
		assert_null(codec.decode(_hex(text)), text)
		assert_ne(codec.error, "", text)
	for opener: String in ["91", "81a161"]:
		var codec := MsgPack.new()
		assert_null(codec.decode(_hex(opener.repeat(100000))))
		assert_eq(codec.error, "слишком глубокая вложенность")
	assert_lt(Time.get_ticks_msec() - start, 2000)


func test_valid_unicode_accepted() -> void:
	for text: String in ["Ёжик", "日本語", "🚀", "߿ࠀ￿"]:
		var codec := MsgPack.new()
		assert_eq(codec.decode(MsgPack.encode(text)), text)
		assert_eq(codec.error, "")


## Случайная порча не должна ронять разбор: либо значение, либо ошибка.
func test_random_corruption_never_breaks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 29
	var source: PackedByteArray = MsgPack.encode([1, {"a": "б"}, null, "RoomUpdated", [{"members": [{"id": "x"}]}], []])
	for i: int in 3000:
		var bytes: PackedByteArray = source.duplicate()
		for j: int in rng.randi_range(1, 4):
			bytes[rng.randi() % bytes.size()] = rng.randi() % 256
		var codec := MsgPack.new()
		var value: Variant = codec.decode(bytes)
		if not codec.error.is_empty() and value != null:
			fail_test("значение вместе с ошибкой: %s" % bytes.hex_encode())
			return
	pass_test("3000 порченых сообщений")
