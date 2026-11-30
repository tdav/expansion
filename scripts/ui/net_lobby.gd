extends MenuScreen
## Экран «Сеть»: подключение (маячок или адрес) -> список комнат -> комната с картой и слотами.
## Всё сетевое состояние — в NetSession; экран только показывает его и вызывает действия.

const SLOT_TITLES: Array[String] = ["Человек", "ИИ: лёгкий", "ИИ: средний", "ИИ: сложный"]
const DIFFICULTY_TITLES: Array[String] = ["лёгкий", "средний", "сложный"]
const SERVER_TTL_MS := 3500
const MAX_SEED := 999999
## Панель комнаты компактнее остальных меню: одна настройка в строке, а высоты при масштабе 150 % мало.
const ROOM_PANEL_WIDTH := 500.0
const ROOM_FONT_SIZE := 18
const ROOM_FIELD_MARGIN := 3.0

var discovery := LanDiscovery.new()
var servers: Dictionary = {}  # "адрес:порт" -> {"name", "seen"}
var choices: Dictionary = {}  # id игрока -> -1 (человек) или сложность ИИ
var team_choices: Dictionary = {}  # id игрока -> команда; без записи — по умолчанию
var level_file: LevelData = null
var level: LevelData = null  # карта комнаты
var slots: Array[Dictionary] = []
## В браузере — адрес страницы «http(s)://хост[:порт]»: подключаемся к серверу, который раздал игру.
var page_address: String = ""

var connect_view: VBoxContainer
var rooms_view: VBoxContainer
var room_view: HBoxContainer
var name_edit := LineEdit.new()
var address_edit := LineEdit.new()
var server_list := VBoxContainer.new()
var beacon_label := Label.new()
var room_list := VBoxContainer.new()
var room_edit := LineEdit.new()
var preview := MapPreview.new()
var room_title := Label.new()
var map_grid := GridContainer.new()
var source_option := OptionButton.new()
var stars_box := SpinBox.new()
var players_box := SpinBox.new()
var seed_box := SpinBox.new()
var size_option := OptionButton.new()
var special_option := OptionButton.new()
var fog_option := OptionButton.new()
var speed_option: OptionButton = speed_choice()  # только у хоста: клиенты идут в его темпе
var team_option := OptionButton.new()
var file_button: Button
var file_dialog := FileDialog.new()
var slot_list := VBoxContainer.new()
var status_label := Label.new()
var connect_button: Button
var create_button: Button
var start_button: Button


func _init() -> void:
	super()
	title = "Сеть"


func build() -> void:
	_build_connect()
	_build_rooms()
	_build_room()
	status_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.theme_type_variation = &"MutedLabel"
	body.add_child(status_label)
	connect_button = button(footer, "Подключиться", connect_to_server, true)
	create_button = button(footer, "Создать комнату", func() -> void:
		NetSession.create_room(room_edit.text), true)
	start_button = button(footer, "Старт", start, true)

	# в браузере UDP нет, да и сервер известен — тот, с которого открыта страница
	add_child(discovery)
	if not web:
		discovery.server_found.connect(_on_server_found)
		if discovery.start_listening() != OK:
			beacon_label.text = "Поиск в сети недоступен (порт 47800 занят) — введите адрес вручную."
	var timer := Timer.new()
	timer.autostart = true
	timer.timeout.connect(_refresh_servers)
	add_child(timer)

	NetSession.connection_changed.connect(_show_view)
	NetSession.room_changed.connect(_on_room_changed)
	NetSession.lobby_received.connect(_on_lobby_received)
	NetSession.failed.connect(_set_status)
	NetSession.closed.connect(func(reason: String) -> void:
		_show_view()
		_set_status(reason))
	_show_view()
	# вернулись из партии: либо в свою комнату, либо к списку комнат, который успел устареть
	if not NetSession.room.is_empty():
		_on_room_changed()
	elif NetSession.is_online():
		NetSession.refresh_rooms()


## «Назад»: из комнаты — в список, из списка — к подключению, оттуда — в меню.
func back() -> void:
	_set_status("")
	if not NetSession.room.is_empty():
		NetSession.leave_room()
		NetSession.refresh_rooms()
	elif NetSession.is_online():
		NetSession.close()
		_show_view()
	else:
		NetSession.close()
		super()


func connect_to_server() -> void:
	var player := name_edit.text.strip_edges()
	if player.is_empty():
		_set_status("Введите имя игрока.")
		return
	SettingsService.player_name = player
	SettingsService.last_server = address_edit.text.strip_edges()
	SettingsService.save()
	_set_status("Подключение…")
	NetSession.connect_server(address_edit.text, player)


func start() -> void:
	# партия меняет игроков уровня — отдаём копию, карта комнаты остаётся прежней
	var copy := LevelIO.parse(LevelIO.to_json(level))
	if copy["ok"]:
		NetSession.start_match(copy["level"] as LevelData, slots, fog_option.selected as Visibility.Mode,
				speed_option.selected)


## Карта по параметрам генератора или из файла; вызывается только у хоста.
func update_map() -> void:
	if not NetSession.is_host():
		return
	var from_file := source_option.selected == 1
	_show_fields()
	if from_file:
		level = level_file
	else:
		var params := MapGen.Params.new()
		params.seed = int(seed_box.value)
		params.star_count = int(stars_box.value)
		params.player_count = int(players_box.value)
		params.map_size = MapGen.SIZES[size_option.selected]
		params.special_stars = special_option.selected
		if team_option.selected == 1:
			for i: int in params.player_count:
				params.teams.append(team_of(i + 1, i, params.player_count))
		level = MapGen.generate(params)
	update_slots()


## Команда игрока по выбору хоста; 0, когда команды выключены.
func team_of(player_id: int, index: int, count: int) -> int:
	if team_option.selected != 1:
		return 0
	return int(team_choices.get(player_id, PlayerState.default_team(index, count)))


## Пересчитывает слоты, рисует их и рассылает комнате.
func update_slots() -> void:
	if not NetSession.is_host():
		return
	var members: Array = NetSession.room["members"]
	var lines: Array[String] = []
	var ready := false
	slots.clear()
	if level != null:
		var ids: Array[int] = []
		for player: PlayerState in level.players:
			ids.append(player.id)
		var host: Array = members.filter(func(m: Dictionary) -> bool: return m["id"] == NetSession.player_id)
		var guests: Array = members.filter(func(m: Dictionary) -> bool: return m["id"] != NetSession.player_id)
		var result := NetSession.assign_slots(ids, choices, host + guests)
		slots = result["slots"]
		ready = result["ready"]
		for i: int in slots.size():
			var slot := slots[i]
			slot["team"] = team_of(int(slot["p"]), i, slots.size())
			# карте из файла команды выбирают здесь же; у генератора они уже совпадают
			level.players[i].team = int(slot["team"])
			var who := "ждём игрока…"
			if int(slot["difficulty"]) >= 0:
				who = "ИИ, " + DIFFICULTY_TITLES[int(slot["difficulty"])]
			for member: Dictionary in members:
				if member["id"] == slot["member"]:
					slot["name"] = str(member["name"])
					who = str(member["name"]) + (" (хост)" if member["id"] == NetSession.player_id else "")
			var side := " · команда %d" % int(slot["team"]) if int(slot["team"]) != 0 else ""
			lines.append("Игрок %d: %s%s" % [int(slot["p"]), who, side])
	preview.level = level
	_show_slots(lines, true)
	var teams_ok := PlayerState.teams_valid(slots.map(func(s: Dictionary) -> int: return s["team"]))
	start_button.disabled = not ready or not teams_ok
	start_button.tooltip_text = ""
	if level == null:
		_set_status("Выберите файл уровня.")
	elif not teams_ok:
		start_button.tooltip_text = "В каждой команде должен быть хотя бы один игрок."
		_set_status(start_button.tooltip_text)
	elif not ready:
		var open := slots.any(func(s: Dictionary) -> bool: return int(s["difficulty"]) < 0 and (s["member"] as String).is_empty())
		_set_status("Ждём игроков — или отдайте свободный слот ИИ." if open \
				else "Не всем участникам хватает слотов: добавьте игроков или уберите ИИ.")
	else:
		_set_status("")
	NetSession.broadcast({"k": "lobby", "map": "" if level == null else LevelIO.to_json(level), "slots": lines})


func _build_connect() -> void:
	connect_view = _centered(body, 640.0)
	var grid := _grid(connect_view)
	name_edit.text = SettingsService.player_name
	name_edit.max_length = 24
	field(grid, "Имя игрока", name_edit)
	address_edit.text = SettingsService.last_server
	address_edit.placeholder_text = "192.168.1.10, 192.168.1.10:5080 или https://адрес"
	address_edit.text_submitted.connect(connect_to_server.unbind(1))
	field(grid, "Адрес сервера", address_edit)
	var heading := Label.new()
	heading.text = "Серверы в локальной сети:"
	connect_view.add_child(heading)
	connect_view.add_child(server_list)
	beacon_label.text = "Ищем…"
	beacon_label.theme_type_variation = &"MutedLabel"
	beacon_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	connect_view.add_child(beacon_label)
	if web:
		if page_address.is_empty():
			page_address = str(JavaScriptBridge.eval("location.protocol + '//' + location.host"))
		address_edit.text = page_address
		address_edit.editable = false
		for node: Control in [heading, server_list, beacon_label]:
			node.visible = false


func _build_rooms() -> void:
	rooms_view = _centered(body, 640.0)
	var grid := _grid(rooms_view)
	room_edit.placeholder_text = "Название новой комнаты"
	room_edit.max_length = 48
	field(grid, "Комната", room_edit)
	var heading := Label.new()
	heading.text = "Открытые комнаты:"
	rooms_view.add_child(heading)
	rooms_view.add_child(room_list)
	button(rooms_view, "Обновить список", NetSession.refresh_rooms)


func _build_room() -> void:
	room_view = HBoxContainer.new()
	room_view.size_flags_vertical = Control.SIZE_EXPAND_FILL
	room_view.add_theme_constant_override("separation", 24)
	body.add_child(room_view)
	preview.mouse_filter = Control.MOUSE_FILTER_IGNORE
	preview.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	room_view.add_child(preview)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = ROOM_PANEL_WIDTH
	var compact := UiTheme.build()
	compact.default_font_size = ROOM_FONT_SIZE
	for type: String in ["Button", "LineEdit"]:
		for style_name: String in compact.get_stylebox_list(type):
			var style := compact.get_stylebox(style_name, type)
			style.content_margin_top = ROOM_FIELD_MARGIN
			style.content_margin_bottom = ROOM_FIELD_MARGIN
	panel.theme = compact
	room_view.add_child(panel)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	panel.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 6)
	scroll.add_child(column)
	column.add_child(room_title)

	map_grid.columns = 2  # «подпись | поле»; не хватает высоты — прокручивается вся панель
	map_grid.add_theme_constant_override("h_separation", 16)
	map_grid.add_theme_constant_override("v_separation", 4)
	column.add_child(map_grid)
	source_option.add_item("Генератор")
	# в браузере диалог видит только виртуальную файловую систему страницы — файлов уровней там нет
	if not web:
		source_option.add_item("Файл уровня")
	source_option.item_selected.connect(update_map.unbind(1))
	field(map_grid, "Карта", source_option)
	players_box.value_changed.connect(func(value: float) -> void:
		stars_box.set_value_no_signal(Balance.DEFAULT_STARS[int(value)])
		size_option.select(Balance.DEFAULT_MAP_SIZE[int(value)]))
	# звёздам, которым тесно на выбранной карте, подбирается карта побольше
	stars_box.value_changed.connect(func(value: float) -> void:
		size_option.select(maxi(Balance.DEFAULT_MAP_SIZE[int(players_box.value)], MapGen.size_for(int(value)))))
	# [поле, подпись, минимум, максимум, значение]
	for spec: Array in [[players_box, "Игроков", 2, Balance.MAX_PLAYERS, 2], [stars_box, "Звёзд", 8, Balance.MAX_STARS, 20]]:
		var box: SpinBox = spec[0]
		box.min_value = spec[2]
		box.max_value = spec[3]
		box.value = spec[4]
		box.value_changed.connect(update_map.unbind(1))
		field(map_grid, spec[1], box)
	for item: String in MapGen.SIZE_TITLES:
		size_option.add_item(item)
	size_option.select(1)
	size_option.item_selected.connect(update_map.unbind(1))
	field(map_grid, "Размер", size_option)
	for item: String in MapGen.SPECIAL_TITLES:
		special_option.add_item(item)
	special_option.item_selected.connect(update_map.unbind(1))
	field(map_grid, "Особые звёзды", special_option)
	seed_box.max_value = MAX_SEED
	seed_box.value = randi() % (MAX_SEED + 1)
	seed_box.value_changed.connect(update_map.unbind(1))
	# подсказку показывает тот элемент, над которым курсор, — это вложенное поле ввода
	seed_box.tooltip_text = "Одинаковый номер и настройки дают одинаковую карту"
	seed_box.get_line_edit().tooltip_text = seed_box.tooltip_text
	field(map_grid, "Номер карты", seed_box)
	for item: String in Visibility.TITLES:
		fog_option.add_item(item)
	field(map_grid, "Туман", fog_option)
	for item: String in PlayerState.TEAM_MODE_TITLES:
		team_option.add_item(item)
	team_option.item_selected.connect(update_map.unbind(1))
	field(map_grid, "Команды", team_option)
	field(map_grid, "Скорость", speed_option)

	file_button = button(column, "Выбрать файл…", func() -> void: file_dialog.popup_centered(Vector2i(900, 600)))
	file_button.custom_minimum_size.y = 0.0
	file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	file_dialog.filters = PackedStringArray(["*.json ; Уровень"])
	file_dialog.title = "Файл уровня"
	file_dialog.file_selected.connect(func(path: String) -> void:
		var result := LevelIO.load_file(path)
		if result["ok"] and (result["level"] as LevelData).players.size() >= 2:
			level_file = result["level"]
			# уровень с командами приносит их с собой
			if level_file.players.any(func(p: PlayerState) -> bool: return p.team != 0):
				team_option.select(1)
				for player: PlayerState in level_file.players:
					team_choices[player.id] = maxi(player.team, 1)
			update_map()
		else:
			var errors: PackedStringArray = result["errors"]
			_set_status("Уровень не подходит: " + ("нужно минимум два игрока" if errors.is_empty() else errors[0])))
	add_child(file_dialog)
	column.add_child(slot_list)


## Какой из трёх видов и какие кнопки внизу сейчас нужны.
func _show_view() -> void:
	var in_room := not NetSession.room.is_empty()
	var online := NetSession.is_online()
	(connect_view.get_parent().get_parent() as Control).visible = not online
	(rooms_view.get_parent().get_parent() as Control).visible = online and not in_room
	room_view.visible = in_room
	connect_button.visible = not online
	create_button.visible = online and not in_room
	start_button.visible = in_room and NetSession.is_host()
	if online and not in_room:
		_clear(room_list)
		for info: Dictionary in NetSession.rooms:
			button(room_list, "Войти: %s (%d/%d)" % [info["name"], (info["members"] as Array).size(), Balance.MAX_PLAYERS],
					NetSession.join_room.bind(str(info["id"])))
		if NetSession.rooms.is_empty():
			var empty := Label.new()
			empty.text = "Комнат пока нет — создайте свою."
			empty.theme_type_variation = &"MutedLabel"
			room_list.add_child(empty)
		if status_label.text == "Подключение…":
			_set_status("")


func _on_room_changed() -> void:
	_show_view()
	if NetSession.room.is_empty():
		level = null
		preview.level = null
		# хост закрыл комнату, пока мы в ней сидели
		if not NetSession.lost_reason.is_empty():
			_set_status(NetSession.lost_reason)
			NetSession.refresh_rooms()
		return
	var host := NetSession.is_host()
	room_title.text = "Комната «%s»" % NetSession.room["name"]
	_show_fields()
	if host:
		if level == null:
			update_map()
		else:
			update_slots()
	elif NetSession.last_lobby.is_empty():
		_show_slots([], false)
		_set_status("Ждём хоста…")
	else:
		_on_lobby_received(NetSession.last_lobby)


## Гость видит из настроек только туман; параметры генератора скрыты и у карты из файла.
func _show_fields() -> void:
	var host := NetSession.is_host()
	var from_file := source_option.selected == 1
	var generator: Array[Control] = [players_box, stars_box, size_option, special_option, seed_box]
	for control: Control in generator + [source_option, team_option, speed_option]:
		control.visible = host and not (from_file and generator.has(control))
		# подпись строки стоит в сетке прямо перед своим полем
		(map_grid.get_child(control.get_index() - 1) as Control).visible = control.visible
	file_button.visible = host and from_file


## Клиент: показывает карту и слоты, присланные хостом.
func _on_lobby_received(data: Dictionary) -> void:
	if NetSession.room.is_empty() or NetSession.is_host():
		return
	var parsed := LevelIO.parse(str(data.get("map", "")))
	preview.level = parsed["level"]
	var lines: Array[String] = []
	for line: Variant in data.get("slots", []):
		lines.append(str(line))
	_show_slots(lines, false)
	_set_status("Партия уже идёт — дождитесь следующей." if data.get("busy") == true else "Ждём, пока хост начнёт партию.")


func _show_slots(lines: Array[String], editable: bool) -> void:
	_clear(slot_list)
	for i: int in lines.size():
		var row := HBoxContainer.new()
		var label := Label.new()
		label.text = lines[i]
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.add_theme_color_override("font_color", level.players[i].color if editable else UiTheme.TEXT)
		row.add_child(label)
		if editable and int(slots[i]["team"]) != 0:
			# в строке хоста команду видно по списку, подпись « · команда N» не нужна
			label.text = lines[i].get_slice(" · команда ", 0)
			var seat := int(slots[i]["p"])
			var team_pick := OptionButton.new()
			for team: int in range(1, Balance.MAX_TEAMS + 1):
				team_pick.add_item("К%d" % team)
			team_pick.select(int(slots[i]["team"]) - 1)
			team_pick.item_selected.connect(func(index: int) -> void:
				team_choices[seat] = index + 1
				# старты зависят от команд — карта строится заново, уже после выхода из обработчика
				update_map.call_deferred())
			row.add_child(team_pick)
		# первый слот — всегда хост
		if editable and i > 0:
			var player := int(slots[i]["p"])
			var option := OptionButton.new()
			for item: String in SLOT_TITLES:
				option.add_item(item)
			option.select(int(slots[i]["difficulty"]) + 1)
			option.item_selected.connect(func(index: int) -> void:
				choices[player] = index - 1
				# перестройка удаляет этот же список — после выхода из обработчика
				update_slots.call_deferred())
			row.add_child(option)
		slot_list.add_child(row)


func _on_server_found(server_name: String, address: String, port: int) -> void:
	var key := "%s:%d" % [address, port]
	var fresh := not servers.has(key)
	servers[key] = {"name": server_name, "seen": Time.get_ticks_msec()}
	if fresh:
		_refresh_servers()


func _refresh_servers() -> void:
	var changed := false
	for key: String in servers.keys():
		if Time.get_ticks_msec() - int(servers[key]["seen"]) > SERVER_TTL_MS:
			servers.erase(key)
			changed = true
	if not changed and server_list.get_child_count() == servers.size():
		return
	_clear(server_list)
	for key: String in servers:
		button(server_list, "%s — %s" % [servers[key]["name"], key], func() -> void:
			address_edit.text = key
			connect_to_server())
	if not servers.is_empty():
		beacon_label.text = ""


func _set_status(text: String) -> void:
	status_label.text = text


## Панель по центру с прокруткой; видимость переключается у её родителя-прокрутки.
func _centered(parent: Node, width: float) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	parent.add_child(scroll)
	var panel := PanelContainer.new()
	panel.custom_minimum_size.x = width
	panel.size_flags_horizontal = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	panel.size_flags_vertical = Control.SIZE_EXPAND | Control.SIZE_SHRINK_CENTER
	scroll.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	panel.add_child(column)
	return column


func _grid(parent: Node) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 16)
	grid.add_theme_constant_override("v_separation", 12)
	parent.add_child(grid)
	return grid


func _clear(node: Node) -> void:
	for child: Node in node.get_children():
		node.remove_child(child)
		child.queue_free()
