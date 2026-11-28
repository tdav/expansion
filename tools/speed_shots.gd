extends Node
## Скриншоты выбора скорости (W18-A): четыре экрана с полем «Скорость» и HUD боя с подписью.
## Запуск с рендером (не headless), кадры — в docs/shots/speed/:
##   godot --path . -s tools/run_node.gd -- res://tools/speed_shots.gd
## Настройки игрока не меняются: выбор на экранах не трогаем.

const FRAMES := 4
const DUEL := "res://data/levels/test/duel.json"


## Лобби отправляло бы карту серверу — здесь сервера нет.
class QuietClient:
	extends SignalRClient

	func send(_target: String, _args: Array) -> void:
		pass


func _ready() -> void:
	var dir := ProjectSettings.globalize_path("res://docs/shots/speed")
	if DisplayServer.get_name() == "headless":
		printerr("скриншот невозможен в headless-режиме")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute(dir)
	for shot: Array in [["random_battle", "res://scenes/menus/RandomBattle.tscn"],
			["level_select", "res://scenes/menus/LevelSelect.tscn"],
			["conquest_setup", "res://scenes/menus/ConquestSetup.tscn"]]:
		await _shot(dir.path_join(shot[0] + ".png"), (load(shot[1]) as PackedScene).instantiate())

	var spy := QuietClient.new()
	var real_client := NetSession.client
	NetSession.client = spy
	NetSession.player_id = "h"
	NetSession.room = {"id": "r", "name": "Вечерняя", "hostId": "h",
			"members": [{"id": "h", "name": "Хост"}, {"id": "g", "name": "Гость"}]}
	var lobby: Node = (load("res://scenes/menus/net/NetLobby.tscn") as PackedScene).instantiate()
	await _shot(dir.path_join("net_lobby_host.png"), lobby, func() -> void: lobby.call("update_map"))
	NetSession.room = {}
	NetSession.player_id = ""
	NetSession.client = real_client
	spy.free()

	var game: Game = (load(SceneRouter.GAME_SCENE) as PackedScene).instantiate()
	get_tree().root.add_child(game)
	game.setup(LevelIO.load_file(DUEL)["level"], SceneRouter.Mode.RANDOM,
			{"speed": Balance.GAME_SPEEDS[Balance.GAME_SPEED_DEFAULT]})
	await _shot(dir.path_join("battle_hud.png"), null)
	game.free()
	get_tree().quit(0)


func _shot(out: String, scene: Node, before: Callable = Callable()) -> void:
	if scene != null:
		get_tree().root.add_child(scene)
	if before.is_valid():
		before.call()
	for i: int in FRAMES:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	var err := get_tree().root.get_texture().get_image().save_png(out)
	if err != OK:
		printerr("не удалось сохранить %s: %s" % [out, error_string(err)])
	else:
		print("скриншот сохранён: ", out)
	if scene != null:
		scene.free()
