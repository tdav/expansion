extends "res://tools/video/scenes/video_scene.gd"


func _init() -> void:
	id = "c12"
	heading = "Режимы игры"


const MENUS := "res://scenes/menus/"


## Щелчок по кнопке меню — только вид: переход делает сама сцена.
func tap(text: String) -> void:
	await move(find_button(text), 0.6)
	ripples.append({"pos": cursor, "at": now()})
	await wait(0.35)


func play() -> void:
	open_screen(MENUS + "MainMenu.tscn")
	await at(0, 0.1)
	mark(find_button("Кампания"), 1.5)
	await tap("Кампания")
	open_screen(MENUS + "LevelSelect.tscn")
	caption("Кампания: 30 уровней", 3.5)
	await at(0, 0.42)
	caption("★ за победу, за скорость и за экономию ходов", 4.5)
	await move(Vector2(520, 330), 1.0)
	await at(0, 0.78)
	open_screen(MENUS + "Skins.tscn")
	caption("За звёзды открываются скины", 3.0)

	await at(1)
	open_screen(MENUS + "RandomBattle.tscn")
	var battle := screen
	var specials: OptionButton = battle.get("special_option")
	var stars_box: SpinBox = battle.get("stars_box")
	var players_box: SpinBox = battle.get("players_box")
	await at(1, 0.22)
	mark(stars_box, 1.6)
	await move(stars_box, 0.5)
	stars_box.value = 26
	await at(1, 0.4)
	mark(players_box, 1.4)
	await move(players_box, 0.4)
	players_box.value = 6
	stars_box.value = 60
	await at(1, 0.55)
	mark(battle.get("difficulty_option") as Control, 1.2)
	mark(battle.get("size_option") as Control, 1.8)
	await at(1, 0.74)
	mark(specials, 2.5, "Особые звёзды")
	await move(specials, 0.5)
	specials.select(MapGen.Specials.MANY)
	battle.call("generate")

	await at(2)
	open_screen("res://scenes/menus/net/NetLobby.tscn")
	var lobby := screen
	# настоящий поиск в сети отключён: чужие адреса в видео не нужны
	(lobby.get("discovery") as Node).process_mode = Node.PROCESS_MODE_DISABLED
	caption("1. Запустите Expansion.Server.exe", 4.0)
	await at(2, 0.3)
	lobby.call("_on_server_found", "Домашний сервер", "192.168.1.10", 5080)
	await wait(0.2)
	caption("2. Сервер найден в локальной сети", 3.0)
	mark(find_button("Домашний сервер"), 1.5)
	await move(find_button("Домашний сервер"), 0.6)
	await at(2, 0.55)
	var address: LineEdit = lobby.get("address_edit")
	mark(address, 2.5, "или адрес вручную")
	await move(address, 0.5)
	address.text = "192.168.1.10"
	await at(2, 0.76)
	caption("3. Создайте комнату: люди и ИИ, до 6 участников", 4.0)

	await at(3)
	open_screen("res://scenes/mapgen/MapGen.tscn")
	var generator := screen
	caption("Генератор карт — MapGen.exe", 4.0)
	await at(3, 0.2)
	await tap("Новая карта")
	generator.call("on_new_pressed")
	await at(3, 0.65)
	mark(find_button("Сохранить"), 2.0)
	await move(find_button("Сохранить"), 0.6)

	await at(4)
	open_screen(MENUS + "MainMenu.tscn")
	await wait(0.4)
	mark(find_button("Как играть"), 4.0)
	await move(find_button("Как играть"), 0.8)
	duration = maxf(duration, paragraphs[4].y + 1.5)
