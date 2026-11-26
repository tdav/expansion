extends Node
## Прогресс кампании (автолоад SaveService), файл user://save.json:
## {"version":1,"levels":{id:{"stars","best_time","best_moves"}},"skipped":[id]}
## Звёзды за уровень: 1 — победа, +1 — время ≤ time_s, +1 — ходы ≤ max_moves (цели нет — звезды нет).
## Токен пропуска даётся за каждый уровень с 3★ и открывает следующий закрытый уровень.

const VERSION := 1
const CAMPAIGN_DIR := "res://data/levels/campaign"

## Тесты подменяют путь и вызывают load_data().
var path: String = "user://save.json"
## id уровней кампании по порядку (порядок — по именам файлов).
var campaign_ids: PackedStringArray = PackedStringArray()
var levels: Dictionary = {}
var skipped: Array = []


func _ready() -> void:
	for level: LevelData in campaign_levels():
		campaign_ids.append(level.id)
	load_data()


## Уровни кампании по порядку имён файлов; битые файлы пропускаются с предупреждением.
func campaign_levels() -> Array[LevelData]:
	var result: Array[LevelData] = []
	if not DirAccess.dir_exists_absolute(CAMPAIGN_DIR):
		return result
	var files := DirAccess.get_files_at(CAMPAIGN_DIR)
	files.sort()
	for file: String in files:
		if file.get_extension() != "json":
			continue
		var loaded := LevelIO.load_file(CAMPAIGN_DIR.path_join(file))
		if loaded["ok"]:
			result.append(loaded["level"])
		else:
			push_warning("SaveService: уровень %s не загружен: %s" % [file, loaded["errors"]])
	return result


## Читает файл. Нет файла — чистый прогресс; битый или от новой версии — копия в .bak и сброс.
func load_data() -> void:
	levels = {}
	skipped = []
	if not FileAccess.file_exists(path):
		return
	# Экземпляр JSON, а не parse_string: тот печатает ошибку в лог движка
	var json := JSON.new()
	var valid := json.parse(FileAccess.get_file_as_string(path)) == OK and json.data is Dictionary
	var data: Dictionary = json.data if valid else {}
	var version: Variant = data.get("version", 0)
	var stored: Variant = data.get("levels", {})
	var stored_skips: Variant = data.get("skipped", [])
	valid = valid and (version is float or version is int) and version <= VERSION \
			and stored is Dictionary and stored_skips is Array \
			and (stored as Dictionary).values().all(func(entry: Variant) -> bool:
				return entry is Dictionary and ["stars", "best_time", "best_moves"].all(
						func(key: String) -> bool: return entry.get(key) is float))
	if not valid:
		push_warning("SaveService: сохранение %s повреждено, копия в .bak" % path)
		DirAccess.copy_absolute(path, path + ".bak")
		save()
		return
	for id: String in stored:
		var entry: Dictionary = stored[id]
		levels[id] = {"stars": clampi(int(entry["stars"]), 0, 3), "best_time": float(entry["best_time"]),
				"best_moves": int(entry["best_moves"])}
	skipped = stored_skips
	# Сохранение без поля version (до версии 1) переписываем в текущем формате.
	if int(version) < VERSION:
		save()


## Запись через временный файл: обрыв посреди записи не портит прежнее сохранение.
func save() -> void:
	var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
	if file == null:
		push_error("SaveService: не удалось записать %s: %s" % [path, error_string(FileAccess.get_open_error())])
		return
	file.store_string(JSON.stringify({"version": VERSION, "levels": levels, "skipped": skipped}, "\t"))
	file.close()
	var error := DirAccess.rename_absolute(path + ".tmp", path)
	if error != OK:
		push_error("SaveService: не удалось заменить %s: %s" % [path, error_string(error)])


## {"stars":0..3,"best_time":float,"best_moves":int}; непройденный уровень — нули.
func level_result(level_id: String) -> Dictionary:
	return (levels.get(level_id, {"stars": 0, "best_time": 0.0, "best_moves": 0}) as Dictionary).duplicate()


## Возвращает звёзды этой попытки (0..3); в сохранении остаются лучшие показатели.
func record_result(level_id: String, won: bool, time_s: float, moves: int, challenges: Dictionary) -> int:
	if not won:
		return 0
	var stars := 1
	if challenges.has("time_s") and time_s <= float(challenges["time_s"]):
		stars += 1
	if challenges.has("max_moves") and moves <= int(challenges["max_moves"]):
		stars += 1
	var best := level_result(level_id)
	var first: bool = best["stars"] == 0
	levels[level_id] = {
		"stars": maxi(stars, best["stars"]),
		"best_time": time_s if first else minf(time_s, best["best_time"]),
		"best_moves": moves if first else mini(moves, best["best_moves"]),
	}
	save()
	return stars


func total_stars() -> int:
	var total := 0
	for entry: Dictionary in levels.values():
		total += int(entry["stars"])
	return total


func skips() -> int:
	var earned := 0
	for entry: Dictionary in levels.values():
		if entry["stars"] == 3:
			earned += 1
	return maxi(earned - skipped.size(), 0)


## Тратит токен и открывает level_id — только если это следующий за открытым закрытый уровень.
func use_skip(level_id: String) -> bool:
	var index := campaign_ids.find(level_id)
	if skips() == 0 or index < 1 or is_unlocked(level_id) or not is_unlocked(campaign_ids[index - 1]):
		return false
	skipped.append(level_id)
	save()
	return true


## Открыт первый уровень, уровень после пройденного и открытый пропуском.
func is_unlocked(level_id: String) -> bool:
	var index := campaign_ids.find(level_id)
	if index < 0:
		return false
	return index == 0 or skipped.has(level_id) or level_result(campaign_ids[index - 1])["stars"] > 0


func unlocked_skins() -> Array[StringName]:
	var result: Array[StringName] = []
	for id: StringName in Skins.ALL:
		if total_stars() >= Skins.required_stars(id):
			result.append(id)
	return result


func reset_progress() -> void:
	levels = {}
	skipped = []
	save()
