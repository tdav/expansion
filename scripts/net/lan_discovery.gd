class_name LanDiscovery
extends Node
## Слушает UDP-маячок Expansion.Server: {"name","port","version"}.
## Серверы другой версии протокола пропускаются: подключиться к ним всё равно нельзя.

## Приходит на каждый маячок (раз в секунду с каждого сервера) — повторы отсеивает получатель.
signal server_found(name: String, address: String, port: int)

const DEFAULT_PORT: int = 47800
const MAX_PACKET: int = 512

var _udp: PacketPeerUDP


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


## Ошибка (порт занят другим экземпляром) не мешает ввести адрес вручную.
func start_listening(port: int = DEFAULT_PORT) -> Error:
	stop()
	var udp := PacketPeerUDP.new()
	var error: Error = udp.bind(port, "0.0.0.0")
	if error == OK:
		_udp = udp
	return error


func stop() -> void:
	if _udp != null:
		_udp.close()
		_udp = null


func _process(_delta: float) -> void:
	while _udp != null and _udp.get_available_packet_count() > 0:
		var packet: PackedByteArray = _udp.get_packet()
		var address: String = _udp.get_packet_ip()
		# пакет из сети — чужие данные: проверяем всё до использования
		var json := JSON.new()
		if packet.size() > MAX_PACKET or json.parse(packet.get_string_from_utf8()) != OK or not json.data is Dictionary:
			continue
		var data: Dictionary = json.data
		var server_name: Variant = data.get("name")
		var port: Variant = data.get("port")
		var version: Variant = data.get("version")
		if not version is float or version != NetSession.PROTOCOL_VERSION:
			continue
		if server_name is String and port is float and port >= 1.0 and port <= 65535.0:
			server_found.emit(server_name as String, address, int(port as float))


func _exit_tree() -> void:
	stop()
