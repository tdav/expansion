extends GutTest
## В headless звук не слышен: проверяем, какой поток назначен плееру пула.


func before_each() -> void:
	for player: AudioStreamPlayer in AudioService.sfx_players:
		player.stop()
		player.stream = null


func after_all() -> void:
	before_each()
	# Аудиосервер отпускает остановленные потоки не сразу.
	await wait_seconds(0.1)


func _assigned_streams()-> Array[AudioStream]:
	var result: Array[AudioStream] = []
	for player: AudioStreamPlayer in AudioService.sfx_players:
		if player.stream != null:
			result.append(player.stream)
	return result


func test_every_sfx_name_has_stream() -> void:
	for sfx: StringName in [&"select", &"send", &"capture", &"lose", &"deny", &"victory", &"defeat", &"click"]:
		before_each()
		AudioService.play_sfx(sfx)
		assert_eq(_assigned_streams(), [AudioService.SFX.get(sfx)] as Array[AudioStream], sfx)


func test_unknown_sfx_name_is_ignored_without_error() -> void:
	AudioService.play_sfx(&"no_such_sound")
	assert_push_warning("no_such_sound")
	assert_eq(_assigned_streams().size(), 0)


func test_bus_layout_has_music_and_sfx() -> void:
	for bus: StringName in [&"Music", &"SFX"]:
		var index: int = AudioServer.get_bus_index(bus)
		assert_gt(index, 0, bus)
		if index > 0:
			assert_eq(AudioServer.get_bus_send(index), &"Master", bus)


func test_capture_by_local_player_plays_capture() -> void:
	Events.star_captured.emit(0, 2, SettingsService.local_player_id)
	assert_eq(_assigned_streams(), [AudioService.SFX[&"capture"]] as Array[AudioStream])


func test_capture_from_local_player_plays_lose() -> void:
	Events.star_captured.emit(0, SettingsService.local_player_id, 2)
	assert_eq(_assigned_streams(), [AudioService.SFX[&"lose"]] as Array[AudioStream])


## В сети локальный игрок — тот, за кого играет партия, а не настройка (там всегда 1).
func test_network_player_hears_own_events() -> void:
	var game: Game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	get_tree().root.add_child(game)
	var level: LevelData = LevelIO.load_file("res://data/levels/test/duel.json")["level"]
	game.setup(level, SceneRouter.Mode.NETWORK, {"net_role": "client", "local_player_id": 2})
	var previous := get_tree().current_scene
	get_tree().current_scene = game
	before_each()
	Events.star_captured.emit(0, 1, 2)
	assert_eq(_assigned_streams(), [AudioService.SFX[&"capture"]] as Array[AudioStream])
	before_each()
	game.finish(2)
	assert_eq(_assigned_streams(), [AudioService.SFX[&"victory"]] as Array[AudioStream])
	get_tree().current_scene = previous
	game.free()
