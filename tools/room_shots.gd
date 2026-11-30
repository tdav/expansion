extends Node
## Скриншоты комнаты сетевой игры без сервера (нужен рендер): хост на 2 и 6 игроков (без команд и с ними),
## файл уровня и гость в трёх разрешениях и при крайних масштабах интерфейса.
##   godot --path . -s tools/run_node.gd -- res://tools/room_shots.gd <каталог>

const SIZES: Array[Vector2i] = [Vector2i(1280, 720), Vector2i(1600, 900), Vector2i(1920, 1080)]


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var dir := ProjectSettings.globalize_path(args[1] if args.size() > 1 else "res://docs/shots/room")
	DirAccess.make_dir_recursive_absolute(dir)
	# настройки меняются только в памяти: файл игрока не трогаем
	SettingsService.fullscreen = false
	for scale: float in [SettingsService.UI_SCALE_MIN, SettingsService.UI_SCALE_MAX]:
		SettingsService.ui_scale = scale
		SettingsService.apply()
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_BORDERLESS, true)
		for window: Vector2i in SIZES:
			DisplayServer.window_set_size(window)
			DisplayServer.window_set_position(Vector2i.ZERO)
			for kind: String in ["host2", "host6", "host6_teams", "file", "guest2", "guest6"]:
				var lobby := _room(kind)
				for i: int in 20:
					await get_tree().process_frame
				await RenderingServer.frame_post_draw
				var name := "%s_%d_%d.png" % [kind, window.y, roundi(scale * 100.0)]
				get_viewport().get_texture().get_image().save_png(dir + "/" + name)
				print("сохранён ", name)
				lobby.queue_free()
				await get_tree().process_frame
	NetSession.room = {}
	NetSession.last_lobby = {}
	get_tree().quit()


func _room(kind: String) -> Control:
	var count := 6 if kind.contains("6") else 2
	var guest := kind.begins_with("guest")
	NetSession.player_id = "m1" if guest else "m0"
	NetSession.room = {"id": "r", "name": "Вечерний бой", "hostId": "m0", "members": [
			{"id": "m0", "name": "Хост"}, {"id": "m1", "name": "Гость"}]}
	NetSession.last_lobby = {}
	if guest:
		var params := MapGen.Params.new()
		params.seed = 11
		params.player_count = count
		params.star_count = Balance.DEFAULT_STARS[count]
		var lines: Array[String] = ["Игрок 1: Хост (хост)", "Игрок 2: Гость"]
		for i: int in range(3, count + 1):
			lines.append("Игрок %d: ИИ, средний" % i)
		NetSession.last_lobby = {"map": LevelIO.to_json(MapGen.generate(params)), "slots": lines}
	var lobby: Control = (load("res://scenes/menus/net/NetLobby.tscn") as PackedScene).instantiate()
	add_child(lobby)
	if not guest:
		(lobby.get("players_box") as SpinBox).value = count
		(lobby.get("seed_box") as SpinBox).value = 11
		(lobby.get("team_option") as OptionButton).select(1 if kind == "host6_teams" else 0)
		var choices: Dictionary = {}
		for i: int in range(3, count + 1):
			choices[i] = PlayerState.Difficulty.NORMAL
		lobby.set("choices", choices)
		if kind == "file":
			lobby.set("level_file", LevelIO.load_file("res://data/levels/test/duel.json").get("level"))
			(lobby.get("source_option") as OptionButton).select(1)
		lobby.call("update_map")
	return lobby
