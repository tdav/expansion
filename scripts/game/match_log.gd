class_name MatchLog extends RefCounted
## Запись партии для разбора разработчиком (tools/match_report.gd). Партию только читает.
##
## Файл — строки JSON, по одной записи, каждая сразу сбрасывается на диск: оборванная партия теряет
## самое большее последнюю строку. Поле "k" — вид записи, "t" — игровое время:
##   {"k":"head","v":1,"mode","speed","fog","difficulty","seed","local",
##    "players":[{"id","team","ai","difficulty","name"}],"level":<уровень LevelIO>}
##   {"k":"cmd","t","ok","c":<команда Sim>,"n":ушло кораблей (send),"to":владелец цели (send, wp)}
##   {"k":"snap","t","p":{"1":{"stars","on_stars","flying","prod","shield","prod_up","waypoints","full","idle"}}}
##     prod — производство в секунду всех звёзд игрока, включая полные; shield и prod_up — сумма уровней
##     апгрейдов; full — звёзд на пределе вместимости, idle — кораблей на них
##   {"k":"ev","t","e":"capture","star","old","new"} | {"e":"out","p"} | {"e":"end","winner","won"}

const VERSION := 1
const SLICE_PERIOD := 5.0  # с игрового времени

## Тесты подменяют каталог.
static var dir: String = "user://match_logs"

var sim: Sim
var path: String = ""
var file: FileAccess  # null — партия кончилась или файл не открылся
var next_slice: float = 0.0
var alive: Array[int] = []  # ещё не выбывшие игроки


## info: "mode" (строка), "local", "fog", "difficulty", "names" (id -> имя).
func _init(match_sim: Sim, level: LevelData, info: Dictionary) -> void:
	sim = match_sim
	DirAccess.make_dir_recursive_absolute(dir)
	var stem := "%s_%s" % [Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_"), info["mode"]]
	path = dir.path_join(stem + ".json")
	var number := 2
	while FileAccess.file_exists(path):
		path = dir.path_join("%s_%d.json" % [stem, number])
		number += 1
	file = FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		push_warning("Запись партии: не удалось открыть %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return
	var players: Array = []
	for player: PlayerState in sim.players:
		alive.append(player.id)
		players.append({"id": player.id, "team": player.team, "ai": player.is_ai,
				"difficulty": PlayerState.DIFFICULTY_NAMES[player.difficulty],
				"name": (info["names"] as Dictionary).get(player.id, "")})
	write({"k": "head", "v": VERSION, "mode": info["mode"], "speed": sim.game_speed, "fog": info["fog"],
			"difficulty": info["difficulty"], "seed": level.seed, "local": info["local"], "players": players,
			"level": JSON.parse_string(LevelIO.to_json(level))})
	tick()


## Отдаёт команду в sink и записывает её вместе с ответом; ответ sink возвращается как есть.
func apply(cmd: Dictionary, sink: Callable) -> Variant:
	# размер атаки и владельца цели берём до команды: после неё корабли уже ушли
	var count := 0
	var target := -1
	var dst: Variant = cmd.get("dst")
	var star := sim.star_by_id(int(dst)) if LevelIO.is_int(dst) else null
	if star != null:
		target = star.owner
	# команда может прийти из сети: сравнение числа со строкой — ошибка скрипта
	var type: Variant = cmd.get("t")
	if type is String and type == "send" and cmd.get("src") is Array and LevelIO.is_number(cmd.get("pct")):
		for id: Variant in cmd["src"]:
			var source := sim.star_by_id(int(id)) if LevelIO.is_int(id) else null
			if source != null and source.owner == cmd.get("p") and source != star:
				count += floori(source.ships * float(cmd["pct"]))
	var time := sim.elapsed
	var result: Variant = sink.call(cmd)
	var accepted: bool = result != false
	write({"k": "cmd", "t": time, "ok": accepted, "c": cmd, "n": count if accepted else 0, "to": target})
	return result


## Зовётся после каждого шага партии: выбывания и очередной срез.
func tick() -> void:
	if file == null:
		return
	var owners: Dictionary = {}
	for star: StarState in sim.stars:
		owners[star.owner] = true
	for fleet: FleetState in sim.fleets:
		owners[fleet.owner] = true
	for id: int in alive.duplicate():
		if not owners.has(id):
			alive.erase(id)
			write({"k": "ev", "t": sim.elapsed, "e": "out", "p": id})
	if sim.elapsed >= next_slice:
		next_slice = (floorf(sim.elapsed / SLICE_PERIOD) + 1.0) * SLICE_PERIOD
		slice()


func capture(star_id: int, old_owner: int, new_owner: int) -> void:
	write({"k": "ev", "t": sim.elapsed, "e": "capture", "star": star_id, "old": old_owner, "new": new_owner})


## Последний срез, итог и закрытие файла; дальше запись молчит.
func finish(winner_id: int, won: bool) -> void:
	if file == null:
		return
	next_slice = sim.elapsed  # итоговый срез вне расписания
	tick()
	write({"k": "ev", "t": sim.elapsed, "e": "end", "winner": winner_id, "won": won})
	file = null


func slice() -> void:
	var rows: Dictionary = {}
	for player: PlayerState in sim.players:
		var row := {"stars": 0, "on_stars": 0, "flying": 0, "prod": 0.0, "shield": 0, "prod_up": 0,
				"waypoints": 0, "full": 0, "idle": 0}
		for star: StarState in sim.stars:
			if star.owner != player.id:
				continue
			var ships := floori(star.ships)
			row["stars"] += 1
			row["on_stars"] += ships
			row["prod"] += Balance.production(star, player.prod_bonus * sim.cluster_mult(star))
			if star.upgrade == StarState.Upgrade.SHIELD:
				row["shield"] += star.upgrade_level
			elif star.upgrade == StarState.Upgrade.PROD:
				row["prod_up"] += star.upgrade_level
			if star.waypoint_target != -1:
				row["waypoints"] += 1
			if star.ships >= Balance.cap(star):
				row["full"] += 1
				row["idle"] += ships
		for fleet: FleetState in sim.fleets:
			if fleet.owner == player.id:
				row["flying"] += fleet.count
		rows[str(player.id)] = row
	write({"k": "snap", "t": sim.elapsed, "p": rows})


func write(record: Dictionary) -> void:
	if file == null:
		return
	file.store_line(JSON.stringify(record))
	file.flush()


## Записи файла по порядку; негодные строки (оборванный хвост) пропускаются.
static func read_file(file_path: String) -> Array[Dictionary]:
	var records: Array[Dictionary] = []
	# экземпляр JSON, а не parse_string: тот печатает ошибку в лог движка
	var json := JSON.new()
	for line: String in FileAccess.get_file_as_string(file_path).split("\n", false):
		if json.parse(line) == OK and json.data is Dictionary and (json.data as Dictionary).has("k"):
			records.append(json.data as Dictionary)
	return records
