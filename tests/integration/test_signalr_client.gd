extends GutTest
## Клиент SignalR и обнаружение в LAN против настоящего сервера.
## Сервер поднимает tools/start_test_server.ps1; он гасится в after_all, а при гибели
## самого Godot завершается сам (--parent-pid).

const WAIT_S: float = 8.0
const START_TIMEOUT_MS: int = 180000
## Обёртка крупного payload в кадре Broadcast: длина 3, массив 1, тип 1, заголовки 1, nil 1, имя 10, массив 1,
## bin32 5, потоки 1.
const FRAME_OVERHEAD: int = 24

var server_pids: Array[int] = []
var main_port: int = 0
var start_error: String = ""


func before_all() -> void:
	main_port = await _start_server(false)


func after_all() -> void:
	for pid: int in server_pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	server_pids.clear()


func _start_server(no_beacon: bool) -> int:
	var result_file: String = ProjectSettings.globalize_path("user://test_server_%d.txt" % Time.get_ticks_usec())
	var args: PackedStringArray = [
		"-NoProfile", "-ExecutionPolicy", "Bypass",
		"-File", ProjectSettings.globalize_path("res://tools/start_test_server.ps1"),
		"-ParentPid", str(OS.get_process_id()), "-ResultFile", result_file,
	]
	if no_beacon:
		args.append("-NoBeacon")
	var script_pid: int = OS.create_process("pwsh", args)
	if script_pid <= 0:
		start_error = "не удалось запустить pwsh (нужен PowerShell 7)"
		return 0
	var deadline: int = Time.get_ticks_msec() + START_TIMEOUT_MS
	while not FileAccess.file_exists(result_file):
		if Time.get_ticks_msec() > deadline:
			OS.kill(script_pid)
			start_error = "start_test_server.ps1 не ответил за %d с" % (START_TIMEOUT_MS / 1000.0)
			return 0
		await get_tree().create_timer(0.2).timeout
	var line: String = FileAccess.get_file_as_string(result_file).strip_edges().trim_prefix("﻿")
	DirAccess.remove_absolute(result_file)
	var parts: PackedStringArray = line.split(" ")
	if parts.size() != 3 or parts[0] != "OK":
		start_error = line
		return 0
	server_pids.append(parts[1].to_int())
	return parts[2].to_int()


func _server_ready(port: int) -> bool:
	if port == 0:
		fail_test("Тестовый сервер не запущен: %s" % start_error)
		return false
	return true


## Клиент и всё, что он прислал.
class Probe:
	extends RefCounted
	var client: SignalRClient = SignalRClient.new()
	var is_connected: bool = false
	var reasons: Array[String] = []
	var messages: Array[Dictionary] = []
	var completions: Dictionary = {}

	func _init() -> void:
		client.connected.connect(func() -> void: is_connected = true)
		client.disconnected.connect(func(reason: String) -> void:
			is_connected = false
			reasons.append(reason))
		client.message.connect(func(target: String, args: Array) -> void:
			messages.append({"target": target, "args": args}))
		client.completion.connect(func(id: int, result: Variant, error: String) -> void:
			completions[id] = {"result": result, "error": error})

	func find(target: String) -> Array:
		for m: Dictionary in messages:
			if m["target"] == target:
				return m["args"]
		return []

	func has(target: String) -> bool:
		return messages.any(func(m: Dictionary) -> bool: return m["target"] == target)


func _connected_probe(port: int) -> Probe:
	var probe := Probe.new()
	add_child_autofree(probe.client)
	assert_eq(probe.client.connect_to("ws://127.0.0.1:%d/game" % port), OK)
	await wait_until(func() -> bool: return probe.is_connected, WAIT_S)
	assert_true(probe.is_connected, "подключение: %s" % str(probe.reasons))
	return probe


## Вызывает метод хаба и ждёт ответ: {"result", "error"}.
func _call(probe: Probe, target: String, args: Array) -> Dictionary:
	var id: int = probe.client.invoke(target, args)
	await wait_until(func() -> bool: return probe.completions.has(id), WAIT_S)
	if not probe.completions.has(id):
		fail_test("нет ответа на %s" % target)
		return {"result": null, "error": "нет ответа"}
	return probe.completions[id]


func test_handshake_and_join_lobby() -> void:
	if not _server_ready(main_port):
		return
	var probe: Probe = await _connected_probe(main_port)
	var joined: Dictionary = await _call(probe, "JoinLobby", ["Игрок", NetSession.PROTOCOL_VERSION])
	assert_eq(joined["error"], "")
	var lobby: Dictionary = joined["result"]
	assert_true(str(lobby.get("playerId", "")).length() > 0)
	assert_true(lobby.get("rooms") is Array)

	var rejected: Dictionary = await _call(probe, "JoinLobby", ["Игрок", 99])
	assert_string_starts_with(str(rejected["error"]), "Версия игры")
	probe.client.close()


func test_two_clients_host_relay() -> void:
	if not _server_ready(main_port):
		return
	var host: Probe = await _connected_probe(main_port)
	var guest: Probe = await _connected_probe(main_port)
	await _call(host, "JoinLobby", ["Хост", NetSession.PROTOCOL_VERSION])
	var joined: Dictionary = await _call(guest, "JoinLobby", ["Гость", NetSession.PROTOCOL_VERSION])
	var guest_id: String = joined["result"]["playerId"]
	var created: Dictionary = await _call(host, "CreateRoom", ["Бой"])
	var room_id: String = created["result"]["id"]
	await _call(guest, "JoinRoom", [room_id])
	await wait_until(func() -> bool: return host.has("RoomUpdated"), WAIT_S)
	assert_eq((host.find("RoomUpdated")[0]["members"] as Array).size(), 2)

	# сервер содержимое не разбирает: любые байты доходят как есть
	var command: PackedByteArray = []
	for i: int in 256:
		command.append(i)
	guest.client.send("SendToHost", [command])
	await wait_until(func() -> bool: return host.has("FromClient"), WAIT_S)
	assert_eq(host.find("FromClient"), [guest_id, command])

	# крупнее стандартных буферов WebSocketPeer (64 КБ) и ровно в предел сервера
	var snapshot := PackedByteArray()
	snapshot.resize(SignalRClient.MAX_SEND_FRAME - FRAME_OVERHEAD)
	for i: int in snapshot.size():
		snapshot[i] = (i * 31 + i / 256) & 0xff
	assert_eq(SignalRClient.send_frame("Broadcast", [snapshot]).size(), SignalRClient.MAX_SEND_FRAME)
	host.client.send("Broadcast", [snapshot])
	await wait_until(func() -> bool: return guest.has("FromHost"), WAIT_S)
	assert_true(guest.find("FromHost") == [snapshot], "снимок дошёл без искажений")
	assert_eq(host.reasons, [] as Array[String], "кадр в предел сервера соединение не рвёт")

	host.client.close()
	await wait_until(func() -> bool: return guest.has("HostLeft"), WAIT_S)
	assert_true(guest.has("HostLeft"))
	assert_eq(host.reasons.size(), 1)
	guest.client.close()


func test_ping_keeps_connection_30s() -> void:
	if not _server_ready(main_port):
		return
	var probe: Probe = await _connected_probe(main_port)
	# сервер рвёт молчащее соединение через 30 с
	await wait_seconds(35)
	assert_eq(probe.reasons, [] as Array[String])
	var joined: Dictionary = await _call(probe, "JoinLobby", ["Терпеливый", NetSession.PROTOCOL_VERSION])
	assert_eq(joined["error"], "")
	probe.client.close()


func test_names_errors_and_reconnect() -> void:
	if not _server_ready(main_port):
		return
	var host: Probe = await _connected_probe(main_port)
	await _call(host, "JoinLobby", ["Ёжик №1 🚀", NetSession.PROTOCOL_VERSION])
	var created: Dictionary = await _call(host, "CreateRoom", ["Бой «За звёзды» — 日本"])
	var room: Dictionary = created["result"]
	assert_eq(room.keys(), ["id", "name", "hostId", "members"])
	assert_eq(room["name"], "Бой «За звёзды» — 日本")
	assert_eq(room["members"], [{"id": room["hostId"], "name": "Ёжик №1 🚀"}])
	# отказ хаба — только текст для игрока
	var refused: Dictionary = await _call(host, "CreateRoom", ["Вторая"])
	assert_eq(refused, {"result": null, "error": "Вы уже в комнате."})
	var left: Dictionary = await _call(host, "LeaveRoom", [])
	assert_eq(left, {"result": null, "error": ""})
	# тот же клиент подключается заново
	host.client.close()
	assert_eq(host.client.connect_to("ws://127.0.0.1:%d/game" % main_port), OK)
	await wait_until(func() -> bool: return host.is_connected, WAIT_S)
	var again: Dictionary = await _call(host, "JoinLobby", ["Снова", NetSession.PROTOCOL_VERSION])
	assert_eq(again["error"], "")
	host.client.close()


func test_oversized_frame_closes_with_reason() -> void:
	if not _server_ready(main_port):
		return
	var probe: Probe = await _connected_probe(main_port)
	await _call(probe, "JoinLobby", ["Жадный", NetSession.PROTOCOL_VERSION])
	await _call(probe, "CreateRoom", ["Комната"])
	var payload := PackedByteArray()
	payload.resize(SignalRClient.MAX_SEND_FRAME - FRAME_OVERHEAD + 1)
	probe.client.send("Broadcast", [payload])
	await wait_until(func() -> bool: return not probe.reasons.is_empty(), WAIT_S)
	assert_eq(probe.reasons.size(), 1)
	gut.p("кадр на байт больше предела: %s" % str(probe.reasons))


func test_server_death_is_reported() -> void:
	var port: int = await _start_server(true)
	if not _server_ready(port):
		return
	var probe: Probe = await _connected_probe(port)
	var pid: int = server_pids.back()
	OS.kill(pid)
	await wait_until(func() -> bool: return not probe.reasons.is_empty(), WAIT_S)
	assert_eq(probe.reasons.size(), 1)
	assert_eq(probe.client.invoke("JoinLobby", ["Поздно", NetSession.PROTOCOL_VERSION]), -1)


func test_unreachable_address_reports_disconnect() -> void:
	var probe := Probe.new()
	add_child_autofree(probe.client)
	assert_eq(probe.client.connect_to("ws://127.0.0.1:1/game"), OK)
	await wait_until(func() -> bool: return not probe.reasons.is_empty(), 15.0)
	assert_eq(probe.reasons.size(), 1)
	assert_false(probe.is_connected)


func test_beacon_received() -> void:
	if not _server_ready(main_port):
		return
	var discovery := LanDiscovery.new()
	add_child_autofree(discovery)
	var found: Array[Dictionary] = []
	discovery.server_found.connect(func(server_name: String, address: String, port: int) -> void:
		found.append({"name": server_name, "address": address, "port": port}))
	assert_eq(discovery.start_listening(), OK, "порт маячка 47800 занят?")
	var ours: Callable = func(f: Dictionary) -> bool: return f["port"] == main_port
	await wait_until(func() -> bool: return found.any(ours), 5.0)
	assert_true(found.any(ours), "маячок не получен: разрешите dotnet в брандмауэре Windows (частная сеть)")
	if found.any(ours):
		var beacon: Dictionary = found.filter(ours)[0]
		assert_true((beacon["name"] as String).length() > 0)
		assert_true((beacon["address"] as String).is_valid_ip_address())
	discovery.stop()


func test_ManualConnect_WithoutBeacon() -> void:
	var port: int = await _start_server(true)
	if not _server_ready(port):
		return
	var discovery := LanDiscovery.new()
	add_child_autofree(discovery)
	var ports: Array[int] = []
	discovery.server_found.connect(func(_n: String, _a: String, found_port: int) -> void: ports.append(found_port))
	assert_eq(discovery.start_listening(), OK)
	await wait_seconds(2.5)
	assert_does_not_have(ports, port, "с --no-beacon маячка быть не должно")
	var probe: Probe = await _connected_probe(port)
	var joined: Dictionary = await _call(probe, "JoinLobby", ["Вручную", NetSession.PROTOCOL_VERSION])
	assert_eq(joined["error"], "")
	probe.client.close()
	discovery.stop()


func test_discovery_ignores_garbage() -> void:
	var discovery := LanDiscovery.new()
	add_child_autofree(discovery)
	var found: Array[String] = []
	discovery.server_found.connect(func(server_name: String, _a: String, _p: int) -> void: found.append(server_name))
	assert_eq(discovery.start_listening(47811), OK)
	var sender := PacketPeerUDP.new()
	sender.set_dest_address("127.0.0.1", 47811)
	for text: String in [
		"не json", "[1,2]", "{}",
		'{"name":5,"port":5080,"version":3}',
		'{"name":"x","port":"5080","version":3}',
		'{"name":"x","port":70000,"version":3}',
		'{"name":"без версии","port":5080}',
		'{"name":"старая версия","port":5080,"version":2}',
		'{"name":"новая версия","port":5080,"version":4}',
		'{"name":"строка","port":5080,"version":"3"}',
		'{"name":"годный","port":5080,"version":3}',
	]:
		sender.put_packet(text.to_utf8_buffer())
	await wait_until(func() -> bool: return not found.is_empty(), 3.0)
	assert_eq(found, ["годный"] as Array[String])
	sender.close()
	discovery.stop()
