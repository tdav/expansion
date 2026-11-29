extends GutTest
## В headless звук не слышен: проверяем, какой поток назначен плееру пула.


func before_each() -> void:
	for player: AudioStreamPlayer in AudioService.sfx_players:
		player.stop()
		player.stream = null
	AudioService.last_played.clear()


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


func test_burst_of_same_sfx_takes_at_most_two_voices() -> void:
	for i: int in 20:
		AudioService.play_sfx(&"send")
	assert_between(_assigned_streams().size(), 1, AudioService.SAME_VOICES)


func test_sfx_plays_again_after_interval() -> void:
	AudioService.play_sfx(&"select")
	AudioService.sfx_players[0].stream = null
	AudioService.play_sfx(&"select")
	assert_eq(_assigned_streams().size(), 0, "внутри интервала — пропуск")
	# интервал прошёл: метка последнего запуска — на REPEAT_MSEC раньше
	AudioService.last_played[&"select"] -= AudioService.REPEAT_MSEC
	AudioService.play_sfx(&"select")
	assert_eq(_assigned_streams(), [AudioService.SFX[&"select"]] as Array[AudioStream])


func test_victory_is_not_muted_by_send_burst() -> void:
	for i: int in 20:
		AudioService.play_sfx(&"send")
	AudioService.play_sfx(&"victory")
	assert_has(_assigned_streams(), AudioService.SFX[&"victory"])
	# важный звук пробивается и через занятый пул
	for player: AudioStreamPlayer in AudioService.sfx_players:
		player.stream = AudioService.SFX[&"send"]
		player.play()
	if AudioService.sfx_players.all(func(p: AudioStreamPlayer) -> bool: return p.playing):
		AudioService.play_sfx(&"victory")
		assert_has(_assigned_streams(), AudioService.SFX[&"victory"])


func test_frequent_sfx_is_quieter_and_jittered() -> void:
	AudioService.play_sfx(&"send")
	var player: AudioStreamPlayer = AudioService.sfx_players.filter(
			func(p: AudioStreamPlayer) -> bool: return p.stream != null)[0]
	assert_lt(player.volume_db, -3.0)
	assert_between(player.pitch_scale, 0.95, 1.05)
	AudioService.play_sfx(&"victory")
	var loud: AudioStreamPlayer = AudioService.sfx_players.filter(
			func(p: AudioStreamPlayer) -> bool: return p.stream == AudioService.SFX[&"victory"])[0]
	assert_eq(loud.volume_db, 0.0)
	assert_eq(loud.pitch_scale, 1.0)
