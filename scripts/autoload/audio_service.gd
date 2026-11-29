extends Node
## Звук (автолоад AudioService): пул SFX, музыка с кроссфейдом, реакция на события.

const SFX: Dictionary[StringName, AudioStream] = {
	&"select": preload("res://assets/sfx/select.wav"),
	&"send": preload("res://assets/sfx/send.wav"),
	&"capture": preload("res://assets/sfx/capture.wav"),
	&"lose": preload("res://assets/sfx/lose.wav"),
	&"deny": preload("res://assets/sfx/deny.wav"),
	&"victory": preload("res://assets/sfx/victory.wav"),
	&"defeat": preload("res://assets/sfx/defeat.wav"),
	&"click": preload("res://assets/sfx/click.wav"),
}
const MUSIC: Dictionary[StringName, AudioStreamOggVorbis] = {
	&"menu": preload("res://assets/music/menu.ogg"),
	&"battle": preload("res://assets/music/battle.ogg"),
	&"finale": preload("res://assets/music/finale.ogg"),
}
const CROSSFADE_SEC: float = 1.5
const SFX_VOICES: int = 8
const EXIT_DRAIN_MSEC: int = 100  # время аудиопотоку отпустить остановленные потоки при выходе
## Один и тот же звук не чаще раза в интервал и не больше чем в двух голосах: частые отправки
## иначе сливались в сплошной шум. Лишние запуски пропускаются, играющие не перебиваются.
const REPEAT_MSEC: int = 150
const SAME_VOICES: int = 2
## Редкие и важные звуки — без ограничений, при занятом пуле перебивают старейший голос.
const UNLIMITED: Array[StringName] = [&"victory", &"defeat", &"lose"]
## Частые звуки тише остальных, дБ.
const VOLUME_DB: Dictionary[StringName, float] = {&"send": -7.0, &"select": -5.0, &"click": -3.0}
## Частые звуки — со случайной высотой ±5 %, чтобы серия не звучала пулемётом.
const PITCH_JITTER: Dictionary[StringName, float] = {&"send": 0.05, &"select": 0.05}

var sfx_players: Array[AudioStreamPlayer] = []
var next_voice: int = 0
## Имя звука -> Time.get_ticks_msec() последнего запуска.
var last_played: Dictionary[StringName, int] = {}
## Плеер текущего трека; второй доигрывает затухание предыдущего.
var music_player: AudioStreamPlayer
var idle_music_player: AudioStreamPlayer
var fade: Tween


func _ready() -> void:
	# Клики в меню паузы и музыка должны звучать и при остановленном дереве.
	process_mode = Node.PROCESS_MODE_ALWAYS
	for i: int in SFX_VOICES + 2:
		var player := AudioStreamPlayer.new()
		player.bus = &"SFX" if i < SFX_VOICES else &"Music"
		add_child(player)
		if i < SFX_VOICES:
			sfx_players.append(player)
		elif music_player == null:
			music_player = player
		else:
			idle_music_player = player
	for track: AudioStreamOggVorbis in MUSIC.values():
		track.loop = true

	Events.star_captured.connect(_on_star_captured)
	Events.fleet_sent.connect(_on_fleet_sent)
	Events.game_over.connect(_on_game_over)
	Events.ui_click.connect(play_sfx.bind(&"click"))
	Events.deny.connect(play_sfx.bind(&"deny"))


## Выход из игры: без остановки играющие потоки остаются занятыми («resources still in use»).
func _exit_tree() -> void:
	if fade != null:
		fade.kill()
	for player: AudioStreamPlayer in sfx_players + [music_player, idle_music_player]:
		player.stop()
		player.stream = null
	OS.delay_msec(EXIT_DRAIN_MSEC)


## Имена: "select","send","capture","lose","deny","victory","defeat","click"
@warning_ignore("shadowed_variable_base_class")
func play_sfx(name: StringName) -> void:
	if not SFX.has(name):
		push_warning("AudioService: неизвестный звук '%s'" % name)
		return
	var stream: AudioStream = SFX[name]
	var now := Time.get_ticks_msec()
	var unlimited := UNLIMITED.has(name)
	if not unlimited:
		if last_played.has(name) and now - last_played[name] < REPEAT_MSEC:
			return
		var same := sfx_players.filter(func(p: AudioStreamPlayer) -> bool: return p.playing and p.stream == stream)
		if same.size() >= SAME_VOICES:
			return
	# Свободный голос; если заняты все — перебивают по кругу только важные звуки.
	var player: AudioStreamPlayer = null
	for candidate: AudioStreamPlayer in sfx_players:
		if not candidate.playing:
			player = candidate
			break
	if player == null:
		if not unlimited:
			return
		player = sfx_players[next_voice]
		next_voice = (next_voice + 1) % SFX_VOICES
	last_played[name] = now
	player.stream = stream
	player.volume_db = VOLUME_DB.get(name, 0.0)
	var jitter: float = PITCH_JITTER.get(name, 0.0)
	player.pitch_scale = 1.0 + randf_range(-jitter, jitter)
	player.play()


## Имена: "menu","battle","finale". Повторный вызов с текущим треком не перезапускает его.
@warning_ignore("shadowed_variable_base_class")
func play_music(name: StringName) -> void:
	if not MUSIC.has(name):
		push_warning("AudioService: неизвестный трек '%s'" % name)
		return
	if music_player.playing and music_player.stream == MUSIC[name]:
		return
	if fade != null:
		fade.kill()
	var old_player: AudioStreamPlayer = music_player
	music_player = idle_music_player
	idle_music_player = old_player

	music_player.stream = MUSIC[name]
	music_player.volume_linear = 0.0
	music_player.play()
	fade = create_tween().set_parallel()
	fade.tween_property(music_player, "volume_linear", 1.0, CROSSFADE_SEC)
	fade.tween_property(old_player, "volume_linear", 0.0, CROSSFADE_SEC)
	fade.chain().tween_callback(old_player.stop)


## Шины: &"Master", &"Music", &"SFX".
func set_bus_volume_db(bus: StringName, db: float) -> void:
	var index: int = AudioServer.get_bus_index(bus)
	if index < 0:
		push_warning("AudioService: неизвестная шина '%s'" % bus)
		return
	AudioServer.set_bus_volume_db(index, db)


func _on_star_captured(_star_id: int, old_owner: int, new_owner: int) -> void:
	var local := _local_player_id()
	if new_owner == local:
		play_sfx(&"capture")
	elif old_owner == local:
		play_sfx(&"lose")


func _on_fleet_sent(player_id: int, _count: int) -> void:
	if player_id == _local_player_id():
		play_sfx(&"send")


func _on_game_over(winner_id: int) -> void:
	play_sfx(&"victory" if winner_id == _local_player_id() else &"defeat")


## За кого играют в идущей партии: в сети это не обязательно игрок из настроек.
func _local_player_id() -> int:
	var game := get_tree().current_scene as Game
	return game.local_player_id if game != null else SettingsService.local_player_id
