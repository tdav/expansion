extends Node
## Скриншоты сетевой партии (нужен рендер): тестовый сервер и участники из tests/integration/net_peer;
## кадры хоста и клиента складываются рядом (слева хост) в docs/shots/net_teams.png и net_fog.png.
##   godot --path . -s tools/run_node.gd -- res://tools/net_shots.gd

const TIMEOUT_MS := 120000


func _ready() -> void:
	var build := ProjectSettings.globalize_path("res://build")
	DirAccess.make_dir_recursive_absolute(build)
	var server_file := build + "/net_shots_server.txt"
	DirAccess.remove_absolute(server_file)
	OS.create_process("pwsh", ["-NoProfile", "-ExecutionPolicy", "Bypass",
			"-File", ProjectSettings.globalize_path("res://tools/start_test_server.ps1"),
			"-ParentPid", str(OS.get_process_id()), "-ResultFile", server_file, "-NoBeacon"])
	if not await _wait(func() -> bool: return FileAccess.file_exists(server_file)):
		return _fail("сервер не ответил")
	var line := FileAccess.get_file_as_string(server_file).strip_edges().trim_prefix("﻿").split(" ")
	if line.size() != 3 or line[0] != "OK":
		return _fail(" ".join(line))

	for scenario: String in ["teams", "fog"]:
		var roles: Array[String] = ["host", "client"]
		if scenario == "teams":
			roles.append("client2")
		var own: Array[int] = []
		var shots: Array[String] = []
		for role: String in roles:
			var base := "%s/shot_%s_%s" % [build, scenario, role]
			DirAccess.remove_absolute(base + ".png")
			shots.append(base + ".png")
			own.append(OS.create_process(OS.get_executable_path(), [
				"--path", ProjectSettings.globalize_path("res://"), "--resolution", "1280x720",
				"--log-file", base + ".log",
				"res://tests/integration/net_peer.tscn", "--", role, line[2], scenario, base + ".json",
				base + ".png",
			]))
		var done := await _wait(func() -> bool: return not own.any(OS.is_process_running))
		for pid: int in own:
			if OS.is_process_running(pid):
				OS.kill(pid)
		if not done or not FileAccess.file_exists(shots[0]) or not FileAccess.file_exists(shots[1]):
			OS.kill(line[1].to_int())
			return _fail("%s: нет кадров, см. build/shot_%s_*.log" % [scenario, scenario])
		var left := Image.load_from_file(shots[0])
		var right := Image.load_from_file(shots[1])
		var width := left.get_width()
		var both := Image.create_empty(width * 2 + 8, left.get_height(), false, left.get_format())
		both.fill(Color.WHITE)
		both.blit_rect(left, Rect2i(Vector2i.ZERO, left.get_size()), Vector2i.ZERO)
		both.blit_rect(right, Rect2i(Vector2i.ZERO, right.get_size()), Vector2i(width + 8, 0))
		both.save_png("res://docs/shots/net_%s.png" % scenario)
		print("сохранён net_%s.png" % scenario)

	OS.kill(line[1].to_int())
	get_tree().quit()


func _wait(ready: Callable) -> bool:
	var deadline := Time.get_ticks_msec() + TIMEOUT_MS
	while not ready.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await get_tree().create_timer(0.3).timeout
	return true


func _fail(reason: String) -> void:
	push_error("net_shots: " + reason)
	get_tree().quit(1)
