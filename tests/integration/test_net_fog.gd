extends "res://tests/integration/net_case.gd"
## Туман войны по сети на 150 звёздах: снимок всем идёт полным, прячет только вид каждого участника.


func test_net_fog_match() -> void:
	if not await _server():
		return
	var results := await _play("fog")
	var host: Dictionary = results["host"]
	var client: Dictionary = results["client"]
	if host.has("error") or client.has("error"):
		return
	for role: String in results:
		var result: Dictionary = results[role]
		for leak: String in ["leaked_fleets", "leaked_stars", "leaked_tooltips"]:
			assert_eq(int(result.get(leak, 0)), 0, "%s: %s" % [role, leak])
		assert_gt(float(result.get("max_hidden_stars", 0)), 0.0, "%s: часть карты скрыта" % role)
		assert_gt(float(result.get("hidden_fleets", 0)), 0.0, "%s: были флоты вне видимости" % role)
		assert_eq(result.get("visible_after_end"), result.get("stars"), "%s: после конца видно всё" % role)
	assert_ne(host.get("visible_ids"), client.get("visible_ids"), "у каждого своя видимость")
	# сервер — ретранслятор: скрытое туманом приходит клиенту, а снимок укладывается в лимит
	assert_eq(int(client.get("payload_stars", 0)), 150)
	assert_gt(float(client.get("payload_hidden_owned", 0)), 0.0)
	assert_lt(float(host.get("max_snapshot_bytes", INF)), float(SignalRClient.MAX_SEND_FRAME))
	_assert_same_state(results, 20)
