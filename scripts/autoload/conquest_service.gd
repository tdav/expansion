extends Node
## Партия «Завоевания» (автолоад ConquestService): держит Galaxy, файл сохранения, запуск и итог боя.
##
## Контракт для W16–W17 (расширять можно, менять нельзя):
##   const MENU_SCENE, SETUP_SCENE, GALAXY_SCENE, RESULT_SCENE
##   var path = "user://conquest.json" (тесты подменяют), galaxy: Galaxy (null — партии нет),
##   var last_battle = {} или {"attacker": int, "target": int, "captured": bool} — для анимации на экране галактики
##   has_save(), load_data() (негодный файл → galaxy = null), save() (через path + ".tmp" и rename),
##   new_galaxy(seed, member_count, teams, difficulty, special_stars, fog, speed = GAME_SPEED_DEFAULT) — создаёт и сохраняет,
##   delete_save() — файл удалён, galaxy = null,
##   start_battle(target_id) — begin_attack → save → enter_battle,
##   enter_battle() — по pending: MapGen.generate → SceneRouter.goto_game(level, Mode.CONQUEST, options),
##   player_attacks() — участник 1 на стороне нападающего в pending,
##   finish_battle(player_side_won) — resolve → last_battle → save; при конце партии файл удаляется, galaxy остаётся.
## Игрок боя с id i + 1 — участник галактики battle_members()[i]; человек (id 1) всегда первый.
## options боя: {"fog": galaxy.fog, "local_player_id": 1, "names": {"<id игрока боя>": "ИИ <id участника>"},
##   "speed": Balance.GAME_SPEEDS[galaxy.speed]} — скорость одна на все бои партии.

const MENU_SCENE := "res://scenes/menus/Conquest.tscn"
const SETUP_SCENE := "res://scenes/menus/ConquestSetup.tscn"
const GALAXY_SCENE := "res://scenes/menus/ConquestGalaxy.tscn"
const RESULT_SCENE := "res://scenes/menus/ConquestResult.tscn"

var path: String = "user://conquest.json"
var galaxy: Galaxy
var last_battle: Dictionary = {}


func _ready() -> void:
	load_data()


## Есть партия, которую можно продолжить: файл на месте и прочитан без ошибок.
func has_save() -> bool:
	return galaxy != null and FileAccess.file_exists(path)


func load_data() -> void:
	galaxy = null
	last_battle = {}
	if not FileAccess.file_exists(path):
		return
	# JSON.parse, а не parse_string: битый файл — обычный случай, без ERROR в логе
	var json := JSON.new()
	if json.parse(FileAccess.get_file_as_string(path)) == OK and json.data is Dictionary:
		galaxy = Galaxy.from_dict(json.data)
	if galaxy == null:
		push_warning("ConquestService: сохранение %s негодно, партии нет" % path)


## Запись через временный файл: обрыв посреди записи не портит прежнее сохранение.
func save() -> void:
	if galaxy == null:
		return
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		push_error("ConquestService: не удалось записать %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return
	file.store_string(JSON.stringify(galaxy.to_dict()))
	file.close()
	var error := DirAccess.rename_absolute(path + ".tmp", path)
	if error != OK:
		push_error("ConquestService: не удалось заменить %s: %s" % [path, error_string(error)])


@warning_ignore("shadowed_global_identifier")
func new_galaxy(seed: int, member_count: int, teams: PackedInt32Array,
		difficulty: PlayerState.Difficulty, special_stars: int, fog: int,
		speed: int = Balance.GAME_SPEED_DEFAULT) -> void:
	galaxy = Galaxy.create(seed, member_count, teams, difficulty, special_stars, fog, speed)
	last_battle = {}
	save()


func delete_save() -> void:
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	galaxy = null
	last_battle = {}


## Бой участника galaxy.turn за target_id. pending пишется в файл до смены сцены: сбой посреди боя
## не теряет ход, «Продолжить» поднимет тот же бой.
func start_battle(target_id: int) -> void:
	if galaxy == null or not galaxy.begin_attack(target_id):
		push_error("ConquestService: нельзя начать бой за созвездие %d" % target_id)
		return
	save()
	enter_battle()


func enter_battle() -> void:
	if galaxy == null or galaxy.pending.is_empty():
		push_error("ConquestService: нет начатого боя")
		return
	var level := MapGen.generate(galaxy.battle_params())
	var names: Dictionary = {}
	var fighters := galaxy.battle_members()
	for i: int in fighters.size():
		if fighters[i] != 1:
			names[str(i + 1)] = "ИИ %d" % fighters[i]
	SceneRouter.goto_game(level, SceneRouter.Mode.CONQUEST, {"fog": galaxy.fog, "local_player_id": 1, "names": names,
			"speed": Balance.GAME_SPEEDS[galaxy.speed]})


func player_attacks() -> bool:
	return galaxy != null and galaxy.friendly(1, int(galaxy.pending.get("attacker", 0)))


## player_side_won — победила сторона игрока (Sim.game_over: победитель на стороне игрока).
## Сдача — false. Итог пишется в файл сразу: повторного боя после закрытия окна нет.
func finish_battle(player_side_won: bool) -> void:
	if galaxy == null or galaxy.pending.is_empty():
		push_error("ConquestService: итог без начатого боя")
		return
	var captured := player_side_won == player_attacks()
	last_battle = {"attacker": int(galaxy.pending.attacker), "target": int(galaxy.pending.target), "captured": captured}
	galaxy.resolve(captured)
	if galaxy.outcome() == Galaxy.Outcome.RUNNING:
		save()
	elif FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
