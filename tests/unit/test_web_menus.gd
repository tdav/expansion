extends GutTest
## Веб-ветка меню (MenuScreen.web подменяется): без «Выход», лобби без UDP и с адресом страницы.
## Та же проверка с web = false держит настольное поведение.

var real_web: bool


func before_all() -> void:
	real_web = MenuScreen.web


func after_each() -> void:
	MenuScreen.web = real_web


func open(scene: String, page_address: String = "") -> Control:
	var screen: Control = (load(scene) as PackedScene).instantiate()
	if not page_address.is_empty():
		screen.set("page_address", page_address)
	add_child_autofree(screen)
	return screen


func captions(root: Node) -> Array[String]:
	var result: Array[String] = []
	for item: Node in root.find_children("*", "Button", true, false):
		if not item is OptionButton:
			result.append((item as Button).text)
	return result


func test_main_menu_hides_exit_in_web() -> void:
	MenuScreen.web = true
	var menu := open("res://scenes/menus/MainMenu.tscn")
	assert_false(captions(menu).has("Выход"))
	assert_true(captions(menu).has("Сеть"))


func test_main_menu_keeps_exit_on_desktop() -> void:
	MenuScreen.web = false
	assert_true(captions(open("res://scenes/menus/MainMenu.tscn")).has("Выход"))


func test_lobby_in_web_uses_page_server_without_udp() -> void:
	MenuScreen.web = true
	var lobby := open("res://scenes/menus/net/NetLobby.tscn", "192.168.1.20:5090")
	var discovery: LanDiscovery = lobby.get("discovery")
	assert_null(discovery.get("_udp"), "поиск по UDP не запускается")
	var address: LineEdit = lobby.get("address_edit")
	assert_eq(address.text, "192.168.1.20:5090")
	assert_false(address.editable)
	assert_eq(NetSession.hub_url(address.text), "ws://192.168.1.20:5090/game")
	assert_false(lobby.find_children("*", "Label", true, false).any(
			func(l: Label) -> bool: return l.text == "Серверы в локальной сети:" and l.visible), "интерфейс поиска скрыт")
	assert_false((lobby.get("beacon_label") as Label).visible)
	assert_eq((lobby.get("source_option") as OptionButton).item_count, 1, "файла уровня в браузере нет")


func test_lobby_in_web_over_https_uses_wss() -> void:
	MenuScreen.web = true
	var lobby := open("res://scenes/menus/net/NetLobby.tscn", "https://game.example")
	var address: LineEdit = lobby.get("address_edit")
	assert_eq(address.text, "https://game.example")
	assert_eq(NetSession.hub_url(address.text), "wss://game.example:443/game")


func test_lobby_on_desktop_listens_udp() -> void:
	MenuScreen.web = false
	var lobby := open("res://scenes/menus/net/NetLobby.tscn")
	# порт 47800 может держать соседний клиент — тогда об этом честно пишет подпись
	var discovery: LanDiscovery = lobby.get("discovery")
	assert_true(discovery.get("_udp") != null or (lobby.get("beacon_label") as Label).text.contains("47800"))
	assert_true((lobby.get("beacon_label") as Label).visible)
	assert_true((lobby.get("address_edit") as LineEdit).editable)
	assert_eq((lobby.get("source_option") as OptionButton).item_count, 2)
