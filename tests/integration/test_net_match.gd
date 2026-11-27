extends GutTest
## Сетевая партия: проверки хоста и клиента в процессе и полные партии «сервер + два headless-экземпляра».
## Процессы гасятся в after_all (и при провале теста); сервер вдобавок следит за --parent-pid,
## а участники выходят по своему сторожевому таймеру.

const GAME := preload("res://scenes/game/Game.tscn")
const LOBBY := preload("res://scenes/menus/net/NetLobby.tscn")
const DUEL := "res://data/levels/test/duel.json"
const SERVER_TIMEOUT_MS := 180000
const PEER_TIMEOUT_MS := 170000

var pids: Array[int] = []
var server_port: int = 0
var start_error: String = ""


## Перехватывает то, что NetSession отправил бы серверу.
class SpyClient:
	extends SignalRClient
	var sent: Array = []

	func send(target: String, args: Array) -> void:
		sent.append([target, args])


func after_all() -> void:
	for pid: int in pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	pids.clear()


func after_each() -> void:
	NetSession.close()


# --- в процессе ---

func _game(role: String, options: Dictionary = {}) -> NetGameController:
	var game: Game = GAME.instantiate()
	add_child_autofree(game)
	options["net_role"] = role
	var level: LevelData = LevelIO.load_file(DUEL)["level"]
	level.players[1].is_ai = false
	level.players[1].is_remote = true
	game.setup(level, SceneRouter.Mode.NETWORK, options)
	# партию двигают только сами тесты
	game.set_process(false)
	var controller := NetGameController.new()
	game.add_controller(controller)
	controller.setup(game)
	return controller


func _command(player: int, src: int, dst: int) -> Dictionary:
	return {"k": "cmd", "c": {"t": "send", "p": player, "src": [src], "dst": dst, "pct": 1.0}}


func test_client_command_rejected_for_foreign_player() -> void:
	var host := _game("host", {"members": {"guest": 2}, "local_player_id": 1})
	var sim := host.game.sim
	var own_ships := sim.star_by_id(0).ships
	# p не свой слот
	assert_false(host.on_client_payload("guest", _command(1, 0, 2)))
	# p свой, а звезда чужая
	assert_false(host.on_client_payload("guest", _command(2, 0, 2)))
	# неизвестный отправитель
	assert_false(host.on_client_payload("stranger", _command(2, 1, 5)))
	# мусор вместо команды
	for garbage: Variant in [null, 5, "send", [], {}, {"p": "2"}, {"p": 2.5, "t": "send"}]:
		assert_false(host.on_client_payload("guest", {"k": "cmd", "c": garbage}), str(garbage))
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.star_by_id(0).ships, own_ships)
	assert_eq(host.rejected, 10)
	# своя команда проходит, в том числе с float после JSON
	var parsed: Dictionary = JSON.parse_string(JSON.stringify(_command(2, 1, 5)))
	assert_true(host.on_client_payload("guest", parsed))
	assert_eq(sim.fleets.size(), 1)
	assert_eq(sim.fleets[0].owner, 2)


func test_six_slots_commands_and_snapshot() -> void:
	var params := MapGen.Params.new()
	params.seed = 3
	params.star_count = Balance.DEFAULT_STARS[6]
	params.player_count = 6
	params.map_size = MapGen.SIZES[Balance.DEFAULT_MAP_SIZE[6]]
	var level := MapGen.generate(params)
	var ids: Array[int] = []
	for player: PlayerState in level.players:
		ids.append(player.id)
		player.is_ai = false
		player.is_remote = player.id != 1
	var connected: Array = range(1, 7).map(func(i: int) -> Dictionary: return {"id": "m%d" % i})
	var assigned := NetSession.assign_slots(ids, {}, connected)
	assert_true(assigned["ready"])
	assert_eq((assigned["slots"] as Array).back(), {"p": 6, "member": "m6", "difficulty": -1})

	var members: Dictionary = {}
	for id: int in range(2, 7):
		members["m%d" % id] = id
	var game: Game = GAME.instantiate()
	add_child_autofree(game)
	game.setup(level, SceneRouter.Mode.NETWORK, {"net_role": "host", "members": members, "local_player_id": 1})
	game.set_process(false)
	var host := NetGameController.new()
	game.add_controller(host)
	host.setup(game)
	for id: int in [5, 6]:
		var start: StarState = game.sim.stars.filter(func(s: StarState) -> bool: return s.owner == id)[0]
		var near: int = game.sim.graph.neighbors(start.id)[0]
		assert_true(host.on_client_payload("m%d" % id, _command(id, start.id, near)), "команда игрока %d" % id)
	assert_eq(game.sim.fleets.map(func(f: FleetState) -> int: return f.owner), [5, 6])

	var copy := Sim.from_level(LevelIO.parse(LevelIO.to_json(level))["level"] as LevelData)
	assert_true(copy.apply_snapshot(JSON.parse_string(JSON.stringify(game.sim.to_snapshot()))))
	assert_eq(copy.players.size(), 6)
	assert_eq(copy.fleets.map(func(f: FleetState) -> int: return f.owner), [5, 6])
	assert_eq(copy.moves_of(6), 1)


func test_host_rejects_commands_while_paused() -> void:
	var host := _game("host", {"members": {"guest": 2}})
	host.game.set_paused(true)
	assert_false(host.on_client_payload("guest", _command(2, 1, 5)))
	assert_eq(host.game.sim.fleets.size(), 0)


func test_host_keeps_playing_after_own_elimination() -> void:
	var host := _game("host", {"members": {"guest": 2}, "local_player_id": 1})
	host.game.sim.star_by_id(0).owner = 0
	# третья сторона, чтобы выбывание хоста не заканчивало партию
	host.game.sim.star_by_id(2).owner = 3
	host.game.advance(0.1)
	assert_eq(host.game.state, Game.State.PLAYING, "выбывший хост продолжает считать партию")


func test_member_left_adds_normal_ai() -> void:
	var host := _game("host", {"members": {"guest": 2}})
	host.on_member_left("guest")
	var player := host.game.sim.players[1]
	assert_true(player.is_ai)
	assert_false(player.is_remote)
	assert_eq(player.difficulty, PlayerState.Difficulty.NORMAL)
	var drivers: Array = host.game.controllers.get_children().filter(func(n: Node) -> bool: return n is AIDriver)
	assert_eq(drivers.size(), 1)
	assert_eq((drivers[0] as AIDriver).bots.size(), 1)


func test_client_applies_snapshot_and_interpolates() -> void:
	var client := _game("client", {"local_player_id": 2})
	var game := client.game
	assert_true(game.sim.paused, "клиент сам партию не считает")
	var host := Sim.from_level(LevelIO.load_file(DUEL)["level"])
	assert_true(host.cmd_send(2, PackedInt32Array([1]), 5, 1.0))
	host.fleets[0].progress = 10.0
	client.apply_host_snapshot({"k": "snap", "s": host.to_snapshot(), "speed": 2.0, "paused": false})
	assert_eq(game.sim.game_speed, 2.0)
	assert_eq(game.sim.fleets.size(), 1)
	assert_eq(game.sim.fleets[0].progress, 0.0, "новый флот летит с начала ребра")
	client._process(client.blend_length / 2.0)
	assert_almost_eq(game.sim.fleets[0].progress, 5.0, 0.01)
	client._process(1.0)
	assert_almost_eq(game.sim.fleets[0].progress, 10.0, 0.01)
	# захват виден игре, конец партии — по ключу end
	watch_signals(Events)
	for star: StarState in host.stars:
		star.owner = 2
	client.apply_host_snapshot({"k": "snap", "s": host.to_snapshot(), "speed": 1.0, "paused": false, "end": 2})
	assert_signal_emitted(Events, "star_captured")
	assert_eq(game.state, Game.State.VICTORY)


func test_client_command_prechecked_without_changing_state() -> void:
	var client := _game("client", {"local_player_id": 2})
	client.apply_host_snapshot(_snap(client.game.sim))
	assert_true(client.game.issue({"t": "send", "p": 2, "src": [1], "dst": 5, "pct": 1.0}))
	assert_eq(client.game.sim.fleets.size(), 0)
	assert_false(client.game.issue({"t": "send", "p": 2, "src": [0], "dst": 2, "pct": 1.0}))


func test_client_refuses_command_about_to_hit_closing_blocker() -> void:
	var client := _game("client", {"local_player_id": 2})
	var sim := client.game.sim
	sim.star_by_id(5).kind = StarState.Kind.BLOCKER
	sim.elapsed = Balance.BLOCKER_OPEN - 0.1  # открыт, но закроется раньше, чем команда дойдёт
	client.apply_host_snapshot(_snap(sim))
	assert_false(client.game.issue({"t": "send", "p": 2, "src": [1], "dst": 5, "pct": 1.0}))
	sim.elapsed = 1.0
	assert_true(client.game.issue({"t": "send", "p": 2, "src": [1], "dst": 5, "pct": 1.0}))


func test_client_timers_run_between_snapshots() -> void:
	var client := _game("client", {"local_player_id": 2})
	var sim := client.game.sim
	client.apply_host_snapshot(_snap(sim))
	client._process(client.blend_length / 2.0)
	assert_almost_eq(sim.view_time() - sim.elapsed, client.blend_length / 2.0, 0.001)
	client._process(1.0)
	assert_almost_eq(sim.view_time() - sim.elapsed, client.blend_length, 0.001)
	client.apply_host_snapshot(_snap(sim, true))
	client._process(0.05)
	assert_eq(sim.view_time(), sim.elapsed, "на паузе хоста таймеры стоят")


func test_client_cannot_pause() -> void:
	var client := _game("client", {"local_player_id": 2})
	client.game.set_paused(true)
	await wait_physics_frames(2)
	assert_eq(client.game.state, Game.State.PLAYING)


func _snap(sim: Sim, paused: bool = false) -> Dictionary:
	return {"k": "snap", "s": sim.to_snapshot(), "speed": 1.0, "paused": paused}


## Подменяет транспорт на время одного действия и возвращает разосланные хостом сообщения.
func _broadcasts(action: Callable) -> Array:
	var original := NetSession.client
	var spy: SpyClient = autofree(SpyClient.new())
	NetSession.client = spy
	action.call()
	NetSession.client = original
	return spy.sent.map(func(sent: Array) -> Dictionary: return JSON.parse_string(sent[1][0]))


# итог партии не должен зависеть от того, влез ли снимок в лимит
func test_host_sends_end_separately_from_snapshot() -> void:
	var host := _game("host", {"members": {"guest": 2}})
	var is_end := func(data: Dictionary) -> bool: return data["k"] == "end"
	var ends: Array = _broadcasts(host.send_snapshot.bind(2)).filter(is_end)
	assert_eq(ends.size(), 1)
	if ends.size() == 1:
		assert_eq(int(ends[0]["w"]), 2)
	assert_eq(_broadcasts(host.send_snapshot).filter(is_end).size(), 0)


func test_client_finishes_on_end_message() -> void:
	var client := _game("client", {"local_player_id": 2})
	NetSession.in_match = true
	NetSession.on_message("FromHost", [JSON.stringify({"k": "end", "w": 2})])
	assert_eq(client.game.state, Game.State.VICTORY)


# сервер считает размер сообщения после экранирования строки внутри arguments
func test_broadcast_limit_counts_escaping() -> void:
	assert_eq(_broadcasts(NetSession.broadcast.bind({"k": "x", "s": "\"".repeat(90 * 1024)})).size(), 0)
	assert_eq(_broadcasts(NetSession.broadcast.bind({"k": "x", "s": "a".repeat(190 * 1024)})).size(), 1)


func _press(action: StringName) -> void:
	var event := InputEventAction.new()
	event.action = action
	event.pressed = true
	get_viewport().push_input(event)


func test_client_cannot_change_speed() -> void:
	var client := _game("client", {"local_player_id": 2})
	assert_false(client.game.hud.speed_slider.editable)
	for action: StringName in [&"speed_up", &"speed_down"]:
		_press(action)
		assert_eq(client.game.sim.game_speed, 1.0, str(action))


func test_host_can_change_speed() -> void:
	var host := _game("host", {"members": {"guest": 2}})
	assert_true(host.game.hud.speed_slider.editable)
	_press(&"speed_up")
	assert_gt(host.game.sim.game_speed, 1.0)


func test_client_command_denied_until_host_ready_and_on_pause() -> void:
	var client := _game("client", {"local_player_id": 2})
	var command := {"t": "send", "p": 2, "src": [1], "dst": 5, "pct": 1.0}
	assert_false(client.game.issue(command), "снимка от хоста ещё не было")
	client.apply_host_snapshot(_snap(client.game.sim, true))
	assert_false(client.game.issue(command), "хост на паузе")
	client.apply_host_snapshot(_snap(client.game.sim))
	assert_true(client.game.issue(command))


func test_host_limits_command_rate() -> void:
	var host := _game("host", {"members": {"guest": 2, "other": 1}})
	var waypoint := {"k": "cmd", "c": {"t": "wp", "p": 2, "src": 1, "dst": 5}}
	for i: int in 50:
		host.on_client_payload("guest", waypoint)
	assert_between(host.accepted, 1, 10)
	assert_eq(host.accepted + host.rejected, 50)
	# лимит свой у каждого отправителя
	assert_true(host.on_client_payload("other", {"k": "cmd", "c": {"t": "wp", "p": 1, "src": 0, "dst": 2}}))
	OS.delay_msec(150)  # окно меряется настоящим временем, а не физическими кадрами
	assert_true(host.on_client_payload("guest", waypoint), "в следующем окне команды снова принимаются")


func test_client_ignores_broken_snapshot() -> void:
	var client := _game("client", {"local_player_id": 2})
	var sim := client.game.sim
	var before := sim.to_snapshot()
	for broken: Dictionary in [{"k": "snap"}, {"k": "snap", "s": 5, "speed": 1.0, "paused": false},
			{"k": "snap", "s": before, "paused": false}, {"k": "snap", "s": before, "speed": 2.0, "paused": 1},
			{"k": "snap", "s": {"v": 1}, "speed": 2.0, "paused": false}, {"k": "end", "w": "я"}]:
		client.apply_host_snapshot(broken)
		assert_eq(sim.game_speed, 1.0, str(broken).left(80))
	var stranger := _snap(sim)
	var extra: Dictionary = sim.stars[0].to_dict()
	extra["id"] = 999
	(stranger["s"]["stars"] as Array).append(extra)
	client.apply_host_snapshot(stranger)
	client.game.refresh_views()
	assert_eq(sim.to_snapshot()["stars"], before["stars"])
	assert_eq(client.game.state, Game.State.PLAYING)


func test_finished_match_keeps_room() -> void:
	for role: String in ["host", "client"]:
		NetSession.room = {"id": "r", "name": "Комната", "hostId": "h", "members": []}
		NetSession.in_match = true
		var controller := _game(role, {"local_player_id": 2})
		controller.game.finish(2)
		assert_false(NetSession.in_match, "%s готов к следующему старту" % role)
		remove_child(controller.game)
		assert_false(NetSession.room.is_empty(), "%s остаётся в комнате" % role)


func test_leaving_unfinished_match_leaves_room() -> void:
	NetSession.room = {"id": "r", "name": "Комната", "hostId": "h", "members": []}
	var controller := _game("client", {"local_player_id": 2})
	remove_child(controller.game)
	assert_true(NetSession.room.is_empty())


func test_lobby_reopens_current_room() -> void:
	NetSession.player_id = "h"
	NetSession.room = {"id": "r", "name": "Комната", "hostId": "h", "members": [{"id": "h", "name": "Хост"}]}
	var lobby: Control = LOBBY.instantiate()
	add_child_autofree(lobby)
	assert_true((lobby.get("room_view") as Control).visible)
	assert_not_null(lobby.get("level"), "у вернувшегося хоста снова есть карта")


func test_lobby_special_stars_reach_client() -> void:
	NetSession.player_id = "h"
	NetSession.room = {"id": "r", "name": "Комната", "hostId": "h", "members": [{"id": "h", "name": "Хост"}]}
	var lobby: Control = LOBBY.instantiate()
	add_child_autofree(lobby)
	var option: OptionButton = lobby.get("special_option")
	assert_eq(option.item_count, 3)
	var special := func(s: StarState) -> bool: return s.kind != StarState.Kind.NORMAL
	assert_false((lobby.get("level") as LevelData).stars.any(special), "по умолчанию особых звёзд нет")

	var seed_box: SpinBox = lobby.get("seed_box")
	seed_box.value = 0
	option.select(MapGen.Specials.MANY)
	# нужна карта и с пульсаром (импульсы), и с телепортами (pair)
	var sent: Array = []
	for map_seed: int in range(1, 50):
		sent = _broadcasts(func() -> void: seed_box.value = map_seed)
		var kinds: Array = (lobby.get("level") as LevelData).stars.map(func(s: StarState) -> int: return s.kind)
		if kinds.has(StarState.Kind.PULSAR) and kinds.has(StarState.Kind.TELEPORT):
			break
	var level: LevelData = lobby.get("level")
	assert_true(level.stars.any(special))
	assert_eq(sent.size(), 1)

	var host := Sim.from_level(level)
	while host.recent_pulses.is_empty() and host.elapsed < Balance.PULSAR_PERIOD * 2.0:
		host.step(Balance.FIXED_DT)
	assert_gt(host.recent_pulses.size(), 0)
	var client := Sim.from_level(LevelIO.parse(str(sent[0]["map"]))["level"] as LevelData)
	assert_true(client.apply_snapshot(JSON.parse_string(JSON.stringify(host.to_snapshot(), "", true, true))))
	for i: int in host.stars.size():
		assert_eq(client.stars[i].kind, host.stars[i].kind)
		assert_eq(client.stars[i].pair, host.stars[i].pair)
		assert_almost_eq(client.stars[i].phase, host.stars[i].phase, 1e-9)
	assert_eq(client.recent_pulses.size(), host.recent_pulses.size())
	for i: int in mini(client.recent_pulses.size(), host.recent_pulses.size()):
		assert_eq(client.recent_pulses[i]["star"], host.recent_pulses[i]["star"])
		assert_almost_eq(client.recent_pulses[i]["at"] as float, host.recent_pulses[i]["at"] as float, 1e-9)


func test_assign_slots() -> void:
	var members: Array = [{"id": "h"}, {"id": "g"}]
	var ids: Array[int] = [1, 2, 3]
	var waiting := NetSession.assign_slots(ids, {3: 2}, [{"id": "h"}])
	assert_false(waiting["ready"], "слот человека пуст")
	var ready := NetSession.assign_slots(ids, {3: 2}, members)
	assert_true(ready["ready"])
	assert_eq(ready["slots"][1], {"p": 2, "member": "g", "difficulty": -1})
	assert_eq(ready["slots"][2], {"p": 3, "member": "", "difficulty": 2})
	assert_false(NetSession.assign_slots(ids, {2: 0, 3: 0}, members)["ready"], "участнику нет слота")


func test_hub_url() -> void:
	assert_eq(NetSession.hub_url(" 192.168.1.5 "), "ws://192.168.1.5:5080/game")
	assert_eq(NetSession.hub_url("host.local:6000"), "ws://host.local:6000/game")
	for bad: String in ["", ":5080", "a:0", "a:70000", "a:b", "a/b", "a b", "ws://a"]:
		assert_eq(NetSession.hub_url(bad), "", bad)


func test_lobby_scene_opens_offline() -> void:
	var lobby: Control = LOBBY.instantiate()
	add_child_autofree(lobby)
	assert_true((lobby.get("connect_button") as Button).visible)
	assert_false((lobby.get("start_button") as Button).visible)
	assert_false((lobby.get("room_view") as Control).visible)


func test_net_params_teams() -> void:
	SceneRouter.game_scene = "res://tests/unit/router_stub/GameStub.tscn"
	NetSession.player_id = "h"
	var level: LevelData = LevelIO.load_file(DUEL)["level"]
	var slots: Array[Dictionary] = [{"p": 1, "member": "h", "difficulty": -1, "team": 2, "name": "Хост"},
			{"p": 2, "member": "", "difficulty": 1, "team": 1}]
	var sent: Array = _broadcasts(func() -> void: NetSession.start_match(level, slots))
	assert_eq(sent.size(), 1)
	var start: Dictionary = sent[0]
	var copy: LevelData = LevelIO.parse(str(start["level"]))["level"]
	assert_eq(copy.players.map(func(p: PlayerState) -> int: return p.team), [2, 1])
	assert_eq(start["names"], {"1": "Хост"})
	await wait_process_frames(5)
	var scene := get_tree().current_scene
	assert_eq((scene.get("options") as Dictionary).get("names"), {"1": "Хост"})
	scene.free()
	SceneRouter.game_scene = SceneRouter.GAME_SCENE


func test_lobby_start_requires_both_teams() -> void:
	NetSession.player_id = "h"
	NetSession.room = {"id": "r", "name": "Комната", "hostId": "h", "members": [{"id": "h", "name": "Хост"}]}
	var lobby: Control = LOBBY.instantiate()
	add_child_autofree(lobby)
	lobby.set("choices", {2: PlayerState.Difficulty.NORMAL})
	var original := NetSession.client
	NetSession.client = autofree(SpyClient.new())
	var option: OptionButton = lobby.get("team_option")
	var start: Button = lobby.get("start_button")
	option.select(1)
	lobby.call("update_map")
	assert_false(start.disabled, "по умолчанию игроки в разных командах")
	lobby.set("team_choices", {1: 1, 2: 1})
	lobby.call("update_map")
	assert_true(start.disabled)
	assert_string_contains(start.tooltip_text, "В каждой команде")
	assert_string_contains((lobby.get("status_label") as Label).text, "В каждой команде")
	lobby.set("team_choices", {1: 2, 2: 1})
	lobby.call("update_map")
	assert_false(start.disabled)
	var level: LevelData = lobby.get("level")
	assert_eq(level.players.map(func(p: PlayerState) -> int: return p.team), [2, 1])
	option.select(0)
	lobby.call("update_map")
	assert_false((lobby.get("level") as LevelData).players.any(func(p: PlayerState) -> bool: return p.team != 0))
	NetSession.client = original


# --- сервер и два экземпляра игры ---

func _wait_file(path: String, timeout_ms: int) -> String:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not FileAccess.file_exists(path):
		if Time.get_ticks_msec() > deadline:
			return ""
		await get_tree().create_timer(0.2).timeout
	return FileAccess.get_file_as_string(path).strip_edges().trim_prefix("﻿")


func _server() -> bool:
	if server_port == 0:
		var result_file := ProjectSettings.globalize_path("user://net_server_%d.txt" % Time.get_ticks_usec())
		var script_pid := OS.create_process("pwsh", [
			"-NoProfile", "-ExecutionPolicy", "Bypass",
			"-File", ProjectSettings.globalize_path("res://tools/start_test_server.ps1"),
			"-ParentPid", str(OS.get_process_id()), "-ResultFile", result_file, "-NoBeacon",
		])
		pids.append(script_pid)
		var line := await _wait_file(result_file, SERVER_TIMEOUT_MS)
		DirAccess.remove_absolute(result_file)
		var parts := line.split(" ")
		if parts.size() == 3 and parts[0] == "OK":
			pids.append(parts[1].to_int())
			server_port = parts[2].to_int()
		else:
			start_error = line
	if server_port == 0:
		fail_test("Тестовый сервер не запущен: %s" % start_error)
	return server_port != 0


## Запускает хоста и клиента, ждёт их результаты: {"host": {...}, "client": {...}}.
func _play(scenario: String) -> Dictionary:
	var build := ProjectSettings.globalize_path("res://build")
	DirAccess.make_dir_recursive_absolute(build)
	var files: Dictionary = {}
	var own: Array[int] = []
	for role: String in ["host", "client"]:
		var result := "%s/net_%s_%s.json" % [build, scenario, role]
		DirAccess.remove_absolute(result)
		files[role] = result
		var pid := OS.create_process(OS.get_executable_path(), [
			"--headless", "--path", ProjectSettings.globalize_path("res://"),
			"--log-file", "%s/net_%s_%s.log" % [build, scenario, role],
			"res://tests/integration/net_peer.tscn", "--", role, str(server_port), scenario, result,
		])
		assert_gt(pid, 0, "не запустился %s" % role)
		pids.append(pid)
		own.append(pid)
	var results: Dictionary = {}
	for role: String in files:
		var text := await _wait_file(files[role], PEER_TIMEOUT_MS)
		var data: Variant = JSON.parse_string(text) if not text.is_empty() else null
		results[role] = data if data is Dictionary else {"error": "нет результата"}
	# участники выходят сами; зависших добиваем
	var deadline := Time.get_ticks_msec() + 15000
	while own.any(OS.is_process_running) and Time.get_ticks_msec() < deadline:
		await get_tree().create_timer(0.2).timeout
	for pid: int in own:
		if OS.is_process_running(pid):
			OS.kill(pid)
	for role: String in files:
		var log_text := FileAccess.get_file_as_string("%s/net_%s_%s.log" % [build, scenario, role])
		assert_false(log_text.contains("SCRIPT ERROR"), "ошибки скриптов у %s:\n%s" % [role, log_text])
		assert_false((results[role] as Dictionary).has("error"), "%s: %s" % [role, results[role].get("error")])
	gut.p("%s: %s" % [scenario, JSON.stringify(results)])
	return results


func test_net_match_completes_with_winner() -> void:
	if not await _server():
		return
	var results := await _play("match")
	var host: Dictionary = results["host"]
	var client: Dictionary = results["client"]
	if host.has("error") or client.has("error"):
		return
	assert_has([1.0, 2.0], host["winner"])
	assert_eq(client["winner"], host["winner"], "клиент и хост согласны о победителе")
	assert_lt(float(host["elapsed"]), 900.0)
	assert_gt(float(host["accepted"]), 0.0, "команды клиента дошли и применились")
	assert_gt(float(host["rejected"]), 0.0, "чужая команда клиента отклонена")
	assert_gt(float(host["ai_moves"]), 0.0, "ИИ хоста играл")
	var winner_state: int = Game.State.VICTORY if client["winner"] == 2.0 else Game.State.DEFEAT
	assert_eq(int(client["state"]), winner_state)


func test_rematch_in_same_room() -> void:
	if not await _server():
		return
	var results := await _play("rematch")
	for role: String in ["host", "client"]:
		assert_eq(results[role].get("rematch"), true, role)
		assert_eq(results[role].get("same_room"), true, role)


func test_remote_player_left_becomes_ai() -> void:
	if not await _server():
		return
	var results := await _play("leave")
	var host: Dictionary = results["host"]
	assert_eq(host.get("is_ai"), true)
	assert_eq(host.get("remote"), false)
	assert_eq(int(host.get("difficulty", -1)), PlayerState.Difficulty.NORMAL)


func test_host_left_returns_clients_to_menu() -> void:
	if not await _server():
		return
	var results := await _play("quit")
	var client: Dictionary = results["client"]
	assert_eq(client.get("menu"), true)
	assert_eq(client.get("message"), NetSession.HOST_LEFT_TEXT)
