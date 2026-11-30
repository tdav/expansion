extends GutTest
## Раскладка комнаты сетевой игры: одна настройка в строке, кнопки всегда на экране.

const LOBBY := preload("res://scenes/menus/net/NetLobby.tscn")
const TITLES: Array[String] = ["Карта", "Игроков", "Звёзд", "Размер", "Особые звёзды", "Номер карты", "Туман",
		"Команды", "Скорость"]

var room_before: Dictionary
var id_before: String


func before_each() -> void:
	room_before = NetSession.room
	id_before = NetSession.player_id
	NetSession.player_id = "h"
	NetSession.room = {"id": "r", "name": "Комната", "hostId": "h", "members": [{"id": "h", "name": "Хост"}]}


func after_each() -> void:
	NetSession.room = room_before
	NetSession.player_id = id_before


## Экран заданного логического размера: 1280×720 растягивается из 1600×900, при масштабе 150 % — из 1066×600.
func _lobby(size: Vector2i) -> Control:
	var viewport := SubViewport.new()
	viewport.size = size
	add_child_autofree(viewport)
	var lobby: Control = LOBBY.instantiate()
	viewport.add_child(lobby)
	return lobby


## Подписи видимых строк сетки настроек.
func _visible_titles(grid: GridContainer) -> Array[String]:
	var result: Array[String] = []
	for i: int in range(0, grid.get_child_count(), 2):
		var label := grid.get_child(i) as Label
		assert_eq((grid.get_child(i + 1) as Control).visible, label.visible, "подпись и поле: " + label.text)
		if label.visible:
			result.append(label.text)
	return result


func test_settings_are_one_per_row() -> void:
	var lobby := _lobby(Vector2i(1600, 900))
	await wait_process_frames(3)
	var grid: GridContainer = lobby.get("map_grid")
	assert_eq(grid.columns, 2)
	assert_eq(_visible_titles(grid), TITLES)
	assert_false(lobby.find_children("*", "Label", true, false).any(
			func(label: Label) -> bool: return label.text.containsn("seed")))
	var first := (grid.get_child(1) as Control).get_global_rect()
	for i: int in range(3, grid.get_child_count(), 2):
		var rect := (grid.get_child(i) as Control).get_global_rect()
		assert_eq(rect.position.x, first.position.x, "левый край: " + TITLES[i / 2])
		assert_eq(rect.size.x, first.size.x, "ширина: " + TITLES[i / 2])


func test_file_level_and_guest_hide_rows() -> void:
	var lobby := _lobby(Vector2i(1600, 900))
	var grid: GridContainer = lobby.get("map_grid")
	(lobby.get("source_option") as OptionButton).select(1)
	lobby.call("update_map")
	assert_eq(_visible_titles(grid), ["Карта", "Туман", "Команды", "Скорость"] as Array[String])
	assert_true((lobby.get("file_button") as Button).visible)
	NetSession.player_id = "g"
	lobby.call("_on_room_changed")
	assert_eq(_visible_titles(grid), ["Туман"] as Array[String])
	assert_false((lobby.get("file_button") as Button).visible)


func test_footer_stays_on_screen_with_six_players() -> void:
	for size: Vector2i in [Vector2i(1600, 900), Vector2i(1066, 600)]:
		var lobby := _lobby(size)
		(lobby.get("players_box") as SpinBox).value = 6
		(lobby.get("team_option") as OptionButton).select(1)
		lobby.call("update_map")
		await wait_process_frames(3)
		assert_eq((lobby.get("slot_list") as VBoxContainer).get_child_count(), 6)
		var screen := Rect2(Vector2.ZERO, Vector2(size))
		var footer: HBoxContainer = lobby.get("footer")
		var shown := footer.get_children().filter(func(node: Control) -> bool: return node.visible)
		assert_eq((shown.back() as Button), lobby.get("start_button"), "основная кнопка крайняя справа")
		for node: Control in shown + [lobby.get("status_label"), lobby.get("room_view")]:
			assert_true(screen.encloses(node.get_global_rect()), "%s на экране %s: %s" % [node.get_class(), size,
					node.get_global_rect()])
