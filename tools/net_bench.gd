extends Node
## Замер сетевой партии на настоящем соединении: хост и гость в одном процессе, сервер — отдельный,
## между ними ретранслятор TCP, который считает байты на проводе (с кадрами WebSocket).
##   godot --headless --path . -s tools/run_node.gd -- res://tools/net_bench.gd <порт сервера>
## Снимки — настоящей партии ИИ, 10 раз в секунду, WINDOW_MS на строку. «хост» — сборка и отправка снимка
## (NetSession.broadcast) плюс разбор собственного эха; «гость» — от кадра WebSocket до словаря снимка.

const PERIOD_MS := 100
const WARMUP_MS := 1500
const WINDOW_MS := 15000
const CASES: Array[Array] = [[20, 2, false], [120, 4, false], [120, 4, true], [200, 6, true]]

var listener: TCPServer = TCPServer.new()
var links: Array[Dictionary] = []
var server_port: int = 0
var received: int = 0


func _ready() -> void:
	Engine.max_fps = 240
	server_port = OS.get_cmdline_user_args()[1].to_int()
	listener.listen(0, "127.0.0.1")
	var host := await _session("host")
	var guest := await _session("guest")
	guest.snapshot_received.connect(func(_data: Dictionary) -> void: received += 1)
	host.create_room("bench")
	await _until(func() -> bool: return host.is_host())
	guest.join_room(str(host.room["id"]))
	await _until(func() -> bool: return (host.room["members"] as Array).size() == 2)
	guest.in_match = true
	for node: Node in [host.client, guest.client]:
		node.set_process(false)
	for spec: Array in CASES:
		await _case(spec, host, guest)
	get_tree().quit()


func _session(player: String) -> Node:
	var session: Node = (load("res://scripts/net/net_session.gd") as GDScript).new()
	add_child(session)
	session.failed.connect(func(text: String) -> void: print("ОШИБКА ", player, ": ", text))
	session.connect_server("127.0.0.1:%d" % listener.get_local_port(), player)
	await _until(session.is_online)
	return session


func _until(done: Callable) -> void:
	var deadline := Time.get_ticks_msec() + 15000
	while not done.call():
		if Time.get_ticks_msec() > deadline:
			print("ОШИБКА: не дождались")
			get_tree().quit(1)
			return
		await get_tree().process_frame


func _case(spec: Array, host: Node, guest: Node) -> void:
	var params := MapGen.Params.new()
	params.seed = 7
	params.star_count = spec[0]
	params.player_count = spec[1]
	params.map_size = MapGen.SIZES[MapGen.size_for(int(spec[0]))]
	params.human_players = 0
	params.difficulty = PlayerState.Difficulty.HARD
	var sim := Sim.from_level(MapGen.generate(params))
	var bots: Array[AI] = []
	for player: PlayerState in sim.players:
		bots.append(AI.new(player.id, player.difficulty, player.aggression, player.id))
	while not sim.is_over and sim.elapsed < 60.0:
		_think(sim, bots)
	if spec[2]:
		# автопути: каждая звезда — к самой дальней своей
		for star: StarState in sim.stars:
			var best: StarState = null
			for other: StarState in sim.stars:
				if star.owner != 0 and other.owner == star.owner and other != star and (best == null
						or star.pos.distance_to(other.pos) > star.pos.distance_to(best.pos)):
					best = other
			if best != null:
				sim.cmd_set_waypoint(star.owner, star.id, best.id)
		while not sim.is_over and sim.elapsed < 75.0:
			sim.step(0.1)

	var host_times: Array[float] = []
	var guest_times: Array[float] = []
	var json_bytes := 0
	var started := Time.get_ticks_msec()
	var next := started
	var measuring := false
	var before := 0
	var up := 0
	var down := 0
	while Time.get_ticks_msec() - started < WARMUP_MS + WINDOW_MS:
		if not measuring and Time.get_ticks_msec() - started >= WARMUP_MS:
			measuring = true
			host_times.clear()
			guest_times.clear()
			before = received
			up = links[0]["up"]
			down = links[1]["down"]
			links[0]["down0"] = links[0]["down"]
		var tick := Time.get_ticks_msec() >= next
		var spent := 0
		if tick:
			next += PERIOD_MS
			_think(sim, bots)
			var data := {"k": "snap", "s": sim.to_snapshot(), "speed": sim.game_speed, "paused": false}
			json_bytes = JSON.stringify(data).length()
			spent = Time.get_ticks_usec()
			host.broadcast(data)
			spent = Time.get_ticks_usec() - spent
		# эхо предыдущего снимка приходит хосту в другом кадре, чем отправка
		var t := Time.get_ticks_usec()
		host.client._process(0.0)
		t = Time.get_ticks_usec() - t
		if tick:
			host_times.append((spent + t) / 1000.0)
		elif t > 100 and not host_times.is_empty():
			host_times[-1] += t / 1000.0
		var had := received
		t = Time.get_ticks_usec()
		guest.client._process(0.0)
		t = Time.get_ticks_usec() - t
		if received > had:
			guest_times.append(t / 1000.0 / (received - had))
		await get_tree().process_frame
	host_times.sort()
	guest_times.sort()
	var seconds := WINDOW_MS / 1000.0
	print("NETBENCH звёзд %d игроков %d автопути %s флотов %d JSON %d Б: снимков %d, хост отдал %.0f Б/с, хост принял %.0f Б/с, гость принял %.0f Б/с, хост %.2f мс (p95 %.2f), гость %.2f мс (p95 %.2f)" % [
			spec[0], spec[1], spec[2], sim.fleets.size(), json_bytes, received - before,
			(int(links[0]["up"]) - up) / seconds, (int(links[0]["down"]) - int(links[0]["down0"])) / seconds,
			(int(links[1]["down"]) - down) / seconds,
			host_times[host_times.size() / 2], host_times[int(host_times.size() * 0.95)],
			guest_times[guest_times.size() / 2], guest_times[int(guest_times.size() * 0.95)]])


func _think(sim: Sim, bots: Array[AI]) -> void:
	if sim.is_over:
		return
	for bot: AI in bots:
		for command: Dictionary in bot.think(sim, 0.1):
			sim.apply_command(command)
	sim.step(0.1)


func _process(_delta: float) -> void:
	while listener.is_connection_available():
		var target := StreamPeerTCP.new()
		target.connect_to_host("127.0.0.1", server_port)
		links.append({"client": listener.take_connection(), "server": target, "up": 0, "down": 0, "down0": 0})
	for link: Dictionary in links:
		var client: StreamPeerTCP = link["client"]
		var server: StreamPeerTCP = link["server"]
		client.poll()
		server.poll()
		if server.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			continue
		for way: Array in [[client, server, "up"], [server, client, "down"]]:
			var size := (way[0] as StreamPeerTCP).get_available_bytes()
			if size > 0:
				var chunk: PackedByteArray = (way[0] as StreamPeerTCP).get_data(size)[1]
				(way[1] as StreamPeerTCP).put_data(chunk)
				link[way[2]] = int(link[way[2]]) + chunk.size()
