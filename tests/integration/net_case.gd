extends GutTest
## Общая часть сетевых тестов «сервер + headless-экземпляры игры» (участник — net_peer.gd).
## Процессы гасятся в after_all (и при провале теста); сервер вдобавок следит за --parent-pid,
## а участники выходят по своему сторожевому таймеру.

const SERVER_TIMEOUT_MS := 180000
const PEER_TIMEOUT_MS := 170000

var pids: Array[int] = []
var server_port: int = 0
var start_error: String = ""


func after_all() -> void:
	for pid: int in pids:
		if OS.is_process_running(pid):
			OS.kill(pid)
	pids.clear()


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


## Запускает участников, ждёт их результаты: {"host": {...}, "client": {...}}.
func _play(scenario: String, roles: Array[String] = ["host", "client"]) -> Dictionary:
	var build := ProjectSettings.globalize_path("res://build")
	DirAccess.make_dir_recursive_absolute(build)
	var files: Dictionary = {}
	var own: Array[int] = []
	for role: String in roles:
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
	# хеши состояния — сотни строк, в лог не выводим
	var brief := results.duplicate(true)
	for role: String in brief:
		(brief[role] as Dictionary).erase("digests")
	gut.p("%s: %s" % [scenario, JSON.stringify(brief)])
	return results


## Все участники получали снимки и применили одно и то же состояние в одни и те же моменты партии.
func _assert_same_state(results: Dictionary, min_common: int) -> void:
	var host: Dictionary = results["host"]["digests"]
	for role: String in results:
		if role == "host":
			continue
		var other: Dictionary = results[role]["digests"]
		var common: Array = other.keys().filter(func(t: String) -> bool: return host.has(t))
		assert_gt(common.size(), min_common, "%s: общих с хостом снимков" % role)
		var differ: Array = common.filter(func(t: String) -> bool: return host[t] != other[t])
		assert_eq(differ, [], "%s: состояние разошлось с хостом в моменты t" % role)
