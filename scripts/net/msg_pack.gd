class_name MsgPack
extends RefCounted
## MessagePack (github.com/msgpack/msgpack, spec.md) — только то, что нужно конверту SignalR:
## nil, bool, целые, float, строки, байты, массивы и словари со строковыми ключами. Расширений (ext) нет.
## Данные приходят из сети: при любом нарушении decode возвращает null и заполняет error, ничего не выделяя
## под заявленные, но не пришедшие байты.

const MAX_DEPTH: int = 16

var error: String = ""  # непусто — данные негодные

var _in: StreamPeerBuffer


static func encode(value: Variant) -> PackedByteArray:
	var out := StreamPeerBuffer.new()
	out.big_endian = true
	_put(out, value)
	return out.data_array


## Ровно одно значение: лишние байты после него — ошибка.
func decode(bytes: PackedByteArray) -> Variant:
	error = ""
	_in = StreamPeerBuffer.new()
	_in.big_endian = true
	_in.data_array = bytes
	var value: Variant = _get_value(0)
	if error.is_empty() and _in.get_available_bytes() > 0:
		error = "лишние байты после значения"
	return value if error.is_empty() else null


static func _put(out: StreamPeerBuffer, value: Variant) -> void:
	match typeof(value):
		TYPE_NIL:
			out.put_u8(0xc0)
		TYPE_BOOL:
			out.put_u8(0xc3 if value else 0xc2)
		TYPE_INT:
			_put_int(out, value)
		TYPE_FLOAT:
			out.put_u8(0xcb)
			out.put_double(value)
		TYPE_STRING:
			var bytes := (value as String).to_utf8_buffer()
			if bytes.size() < 32:
				out.put_u8(0xa0 | bytes.size())
			else:
				_put_size(out, bytes.size(), 0xd9, 0xda)
			out.put_data(bytes)
		TYPE_PACKED_BYTE_ARRAY:
			_put_size(out, (value as PackedByteArray).size(), 0xc4, 0xc5)
			out.put_data(value as PackedByteArray)
		TYPE_ARRAY:
			var items: Array = value
			if items.size() < 16:
				out.put_u8(0x90 | items.size())
			else:
				_put_size(out, items.size(), 0, 0xdc)
			for item: Variant in items:
				_put(out, item)
		TYPE_DICTIONARY:
			var map: Dictionary = value
			if map.size() < 16:
				out.put_u8(0x80 | map.size())
			else:
				_put_size(out, map.size(), 0, 0xde)
			for key: Variant in map:
				_put(out, str(key))
				_put(out, map[key])
		_:
			push_error("MsgPack: тип %s не поддерживается" % type_string(typeof(value)))
			out.put_u8(0xc0)


## Код и размер: code8 — для 8 бит (0 — такого кода нет), code16 и следующий за ним — для 16 и 32 бит.
static func _put_size(out: StreamPeerBuffer, size: int, code8: int, code16: int) -> void:
	if code8 != 0 and size <= 0xff:
		out.put_u8(code8)
		out.put_u8(size)
	elif size <= 0xffff:
		out.put_u8(code16)
		out.put_u16(size)
	else:
		out.put_u8(code16 + 1)
		out.put_u32(size)


static func _put_int(out: StreamPeerBuffer, value: int) -> void:
	if value >= -32 and value <= 127:
		out.put_8(value)
	elif value >= 0:
		if value <= 0xff:
			out.put_u8(0xcc)
			out.put_u8(value)
		elif value <= 0xffff:
			out.put_u8(0xcd)
			out.put_u16(value)
		elif value <= 0xffffffff:
			out.put_u8(0xce)
			out.put_u32(value)
		else:
			out.put_u8(0xcf)
			out.put_u64(value)
	elif value >= -0x80:
		out.put_u8(0xd0)
		out.put_8(value)
	elif value >= -0x8000:
		out.put_u8(0xd1)
		out.put_16(value)
	elif value >= -0x80000000:
		out.put_u8(0xd2)
		out.put_32(value)
	else:
		out.put_u8(0xd3)
		out.put_64(value)


func _fail(text: String) -> Variant:
	if error.is_empty():
		error = text
	return null


func _has(count: int) -> bool:
	if count <= _in.get_available_bytes():
		return true
	_fail("данные обрываются")
	return false


func _get_value(depth: int) -> Variant:
	if depth > MAX_DEPTH:
		return _fail("слишком глубокая вложенность")
	if not _has(1):
		return null
	var code: int = _in.get_u8()
	if code <= 0x7f:
		return code
	if code >= 0xe0:
		return code - 0x100
	if code <= 0x8f:
		return _get_map(code & 0x0f, depth)
	if code <= 0x9f:
		return _get_array(code & 0x0f, depth)
	if code <= 0xbf:
		return _get_string(code & 0x1f)
	match code:
		0xc0:
			return null
		0xc2:
			return false
		0xc3:
			return true
		0xc4, 0xc5, 0xc6:
			return _get_bytes(_get_uint(1 << (code - 0xc4)))
		0xca:
			return _in.get_float() if _has(4) else 0.0
		0xcb:
			return _in.get_double() if _has(8) else 0.0
		0xcc, 0xcd, 0xce, 0xcf:
			var value: int = _get_uint(1 << (code - 0xcc))
			# uint64 больше int64 в Godot не представим
			return value if value >= 0 else _fail("слишком большое число")
		0xd0:
			return _in.get_8() if _has(1) else 0
		0xd1:
			return _in.get_16() if _has(2) else 0
		0xd2:
			return _in.get_32() if _has(4) else 0
		0xd3:
			return _in.get_64() if _has(8) else 0
		0xd9, 0xda, 0xdb:
			return _get_string(_get_uint(1 << (code - 0xd9)))
		0xdc, 0xdd:
			return _get_array(_get_uint(2 << (code - 0xdc)), depth)
		0xde, 0xdf:
			return _get_map(_get_uint(2 << (code - 0xde)), depth)
	return _fail("неподдерживаемый код 0x%02x" % code)


func _get_uint(width: int) -> int:
	if not _has(width):
		return 0
	match width:
		1:
			return _in.get_u8()
		2:
			return _in.get_u16()
		4:
			return _in.get_u32()
	return _in.get_u64()


func _get_bytes(size: int) -> PackedByteArray:
	if not error.is_empty() or size == 0 or not _has(size):
		return PackedByteArray()
	return _in.get_data(size)[1]


func _get_string(size: int) -> String:
	var bytes: PackedByteArray = _get_bytes(size)
	if not _is_utf8(bytes):
		_fail("неверный UTF-8")
		return ""
	return bytes.get_string_from_utf8()


## Элемент занимает хотя бы байт: заявленное число элементов сверяется с остатком до разбора.
func _get_array(count: int, depth: int) -> Array:
	var items: Array = []
	if error.is_empty() and _has(count):
		for i: int in count:
			items.append(_get_value(depth + 1))
			if not error.is_empty():
				break
	return items


func _get_map(count: int, depth: int) -> Dictionary:
	var map: Dictionary = {}
	if error.is_empty() and _has(count * 2):
		for i: int in count:
			var key: Variant = _get_value(depth + 1)
			if error.is_empty() and not key is String:
				_fail("ключ словаря — не строка")
			if not error.is_empty():
				break
			map[key] = _get_value(depth + 1)
	return map


## Своя проверка: get_string_from_utf8 на мусоре пишет ошибки в лог и молча подставляет символы.
static func _is_utf8(bytes: PackedByteArray) -> bool:
	var tail: int = 0  # сколько байтов продолжения ждём
	var low: int = 0x80  # допустимые границы следующего: так отсекаются длинные формы, суррогаты и > U+10FFFF
	var high: int = 0xbf
	for byte: int in bytes:
		if tail > 0:
			if byte < low or byte > high:
				return false
			tail -= 1
			low = 0x80
			high = 0xbf
		elif byte >= 0x80:
			if byte >= 0xc2 and byte <= 0xdf:
				tail = 1
			elif byte >= 0xe0 and byte <= 0xef:
				tail = 2
				low = 0xa0 if byte == 0xe0 else 0x80
				high = 0x9f if byte == 0xed else 0xbf
			elif byte >= 0xf0 and byte <= 0xf4:
				tail = 3
				low = 0x90 if byte == 0xf0 else 0x80
				high = 0x8f if byte == 0xf4 else 0xbf
			else:
				return false
	return tail == 0
