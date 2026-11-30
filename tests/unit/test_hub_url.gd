extends GutTest
## Разбор адреса сервера (NetSession.hub_url): один и тот же для поля настольного клиента и страницы в браузере.


func test_without_scheme_is_plain_ws_on_game_port() -> void:
	assert_eq(NetSession.hub_url("192.168.1.10"), "ws://192.168.1.10:5080/game")
	assert_eq(NetSession.hub_url("192.168.1.10:6000"), "ws://192.168.1.10:6000/game")
	assert_eq(NetSession.hub_url(" host.local:6000 "), "ws://host.local:6000/game")
	# порт 443 без схемы — по-прежнему ws, а не догадка про wss
	assert_eq(NetSession.hub_url("host.local:443"), "ws://host.local:443/game")
	# слово «https» без «://» — обычное имя компьютера
	assert_eq(NetSession.hub_url("https:6000"), "ws://https:6000/game")


func test_secure_scheme_defaults_to_443() -> void:
	for scheme: String in ["wss://", "https://", "HTTPS://"]:
		assert_eq(NetSession.hub_url(scheme + "game.example"), "wss://game.example:443/game", scheme)
		assert_eq(NetSession.hub_url(scheme + "game.example:8443"), "wss://game.example:8443/game", scheme)
		assert_eq(NetSession.hub_url(scheme + "10.0.0.5:8443"), "wss://10.0.0.5:8443/game", scheme)


func test_plain_scheme_defaults_to_80() -> void:
	for scheme: String in ["ws://", "http://", "Http://"]:
		assert_eq(NetSession.hub_url(scheme + "game.example"), "ws://game.example:80/game", scheme)
		assert_eq(NetSession.hub_url(scheme + "192.168.1.10:5080"), "ws://192.168.1.10:5080/game", scheme)


func test_trailing_slash_of_pasted_page_address() -> void:
	assert_eq(NetSession.hub_url(" https://game.example/ "), "wss://game.example:443/game")
	assert_eq(NetSession.hub_url("http://localhost:5080/"), "ws://localhost:5080/game")


func test_garbage_is_refused() -> void:
	for bad: String in ["", "   ", ":", ":5080", "host:", "host:abc", "host:0", "host:65536", "host:-1", "a:1:2", "host/",
			"host/path", "a b", "ws://", "wss://", "http://", "https://", "https:///", "https://:443", "https://host:",
			"https://host:abc", "https://host:0", "https://host:70000", "https://host//", "https://host/path",
			"https://host:443/path", "https://host?x", "https://user@host", "https://https://host", "https://a b",
			"ftp://host", "file://", "://host", "//host", "https://[::1]:443"]:
		assert_eq(NetSession.hub_url(bad), "", "«%s»" % bad)


func test_refusal_is_a_clear_message() -> void:
	watch_signals(NetSession)
	NetSession.connect_server("https://host:abc", "Тест")
	assert_signal_emitted(NetSession, "failed")
	var text: String = get_signal_parameters(NetSession, "failed")[0]
	assert_string_contains(text, "https://")
	assert_false(NetSession.is_online())
