class_name LevelIO
## Чтение и запись уровня в JSON:
## {"id","name","size":[w,h],"seed",
##  "players":[{"id":1..6,"ai",["difficulty","aggression","color","remote","prod_bonus","team":0..2]}],
##  "stars":[{"id","pos":[x,y],"size":"S|M|L|XL","owner","ships",
##            ["upgrade":"none|shield|prod","upgrade_level":0..3,"waypoint_target","name",
##             "kind":"normal|pulsar|teleport|trap|blocker","pair":id,"phase":с]}],
##  "lanes":[[a,b]], "anomalies":[{...}], "challenges":{"time_s","max_moves"},
##  ["clusters":[{"id","stars":[id],"entries":[[a,b]]}]]}
## Кластеры не пересекаются; входы (1–2) — это все рёбра кластера наружу, варп наружу не ведёт.
## Телепорты — только взаимными парами (pair), без обычного ребра между собой; pair есть только у них.


## Возвращает {"ok": bool, "level": LevelData|null, "errors": PackedStringArray}.
static func parse(text: String) -> Dictionary:
	var errors := PackedStringArray()
	# Экземпляр JSON, а не parse_string: тот печатает ошибку в лог движка
	var json := JSON.new()
	if json.parse(text) != OK:
		errors.append("ошибка JSON в строке %d: %s" % [json.get_error_line(), json.get_error_message()])
		return {"ok": false, "level": null, "errors": errors}
	if not json.data is Dictionary:
		errors.append("корень уровня должен быть объектом")
		return {"ok": false, "level": null, "errors": errors}
	var data: Dictionary = json.data

	for key: String in ["id", "name"]:
		if not data.get(key, "") is String:
			errors.append("поле %s должно быть строкой" % key)
	if not is_int(data.get("seed", 0)):
		errors.append("поле seed должно быть целым числом")
	var level_size: Variant = data.get("size", [1920, 1080])
	if not is_point(level_size) or level_size[0] <= 0 or level_size[1] <= 0:
		errors.append("поле size должно быть парой положительных чисел [w, h]")

	var player_ids: Dictionary = {}
	var players: Variant = data.get("players")
	if not players is Array or (players as Array).is_empty():
		errors.append("в уровне нет ни одного игрока (players)")
	else:
		for p: Variant in players:
			if not p is Dictionary or not is_int(p.get("id")) or p["id"] < 1 or p["id"] > Balance.MAX_PLAYERS:
				errors.append("игрок %s: нужен объект с id от 1 до %d" % [str(p), Balance.MAX_PLAYERS])
				continue
			var pid := int(p["id"])
			if player_ids.has(pid):
				errors.append("повтор id игрока %d" % pid)
			player_ids[pid] = true
			for key: String in ["ai", "remote"]:
				if not p.get(key, false) is bool:
					errors.append("игрок %d: поле %s должно быть true/false" % [pid, key])
			for key: String in ["aggression", "prod_bonus"]:
				if not is_number(p.get(key, 0)):
					errors.append("игрок %d: поле %s должно быть числом" % [pid, key])
			var team: Variant = p.get("team", 0)
			if not is_int(team) or team < 0 or team > Balance.MAX_TEAMS:
				errors.append("игрок %d: team должно быть целым от 0 до %d" % [pid, Balance.MAX_TEAMS])
			var difficulty: Variant = p.get("difficulty", "normal")
			if not difficulty is String or not PlayerState.DIFFICULTY_NAMES.has(difficulty):
				errors.append("игрок %d: неизвестная сложность '%s'" % [pid, str(difficulty)])
			var color: Variant = p.get("color", "#ffffff")
			if not color is String or not Color.html_is_valid(color):
				errors.append("игрок %d: неверный цвет '%s'" % [pid, str(color)])

	var star_ids: Dictionary = {}
	var waypoints: Array[Vector2i] = []
	var teleports: Dictionary = {}  # id телепорта -> pair
	var paired: Array[Vector2i] = []  # (звезда, pair) там, где pair задан
	var stars: Variant = data.get("stars")
	if not stars is Array or (stars as Array).is_empty():
		errors.append("в уровне нет звёзд (stars)")
	elif (stars as Array).size() > Balance.MAX_STARS:
		errors.append("звёзд больше %d" % Balance.MAX_STARS)
	else:
		for s: Variant in stars:
			if not s is Dictionary or not is_int(s.get("id")) or s["id"] < 0:
				errors.append("звезда %s: нужен объект с целым id >= 0" % str(s))
				continue
			var sid := int(s["id"])
			if star_ids.has(sid):
				errors.append("повтор id звезды %d" % sid)
			star_ids[sid] = true
			if not is_point(s.get("pos")):
				errors.append("звезда %d: pos должно быть парой чисел [x, y]" % sid)
			var star_size: Variant = s.get("size")
			if not star_size is String or not StarState.SIZE_NAMES.has(star_size):
				errors.append("звезда %d: неизвестный размер '%s'" % [sid, str(star_size)])
			var owner: Variant = s.get("owner", 0)
			if not is_int(owner) or (int(owner) != 0 and not player_ids.has(int(owner))):
				errors.append("звезда %d: владелец %s не 0 и не id игрока" % [sid, str(owner)])
			var ships: Variant = s.get("ships", 0)
			if not is_number(ships) or ships < 0:
				errors.append("звезда %d: ships должно быть числом >= 0" % sid)
			var upgrade: Variant = s.get("upgrade", "none")
			if not upgrade is String or not StarState.UPGRADE_NAMES.has(upgrade):
				errors.append("звезда %d: неизвестный апгрейд '%s'" % [sid, str(upgrade)])
			var upgrade_level: Variant = s.get("upgrade_level", 0)
			if not is_int(upgrade_level) or upgrade_level < 0 or upgrade_level >= Balance.UPGRADE_COST.size():
				errors.append("звезда %d: неверный upgrade_level %s" % [sid, str(upgrade_level)])
			if not s.get("name", "") is String:
				errors.append("звезда %d: name должно быть строкой" % sid)
			var kind: Variant = s.get("kind", "normal")
			if not kind is String or not StarState.KIND_NAMES.has(kind):
				errors.append("звезда %d: неизвестный тип '%s'" % [sid, str(kind)])
			elif kind == "teleport":
				teleports[sid] = -1
			var pair: Variant = s.get("pair", -1)
			if not is_int(pair):
				errors.append("звезда %d: pair должен быть целым" % sid)
			elif int(pair) != -1:
				paired.append(Vector2i(sid, int(pair)))
			if not is_number(s.get("phase", 0)):
				errors.append("звезда %d: phase должно быть числом" % sid)
			if not is_number(s.get("switch_ready_at", 0)):
				errors.append("звезда %d: switch_ready_at должно быть числом" % sid)
			var target: Variant = s.get("waypoint_target", -1)
			if not is_int(target):
				errors.append("звезда %d: waypoint_target должен быть целым" % sid)
			elif int(target) != -1:
				waypoints.append(Vector2i(sid, int(target)))
	for waypoint: Vector2i in waypoints:
		if not star_ids.has(waypoint.y):
			errors.append("звезда %d: вейпоинт на несуществующую звезду %d" % [waypoint.x, waypoint.y])
	for entry: Vector2i in paired:
		if teleports.has(entry.x):
			teleports[entry.x] = entry.y
		else:
			errors.append("звезда %d: pair бывает только у телепорта" % entry.x)
	for sid: int in teleports:
		var other: int = teleports[sid]
		if other == sid or teleports.get(other, -1) != sid:
			errors.append("телепорт %d: нужна взаимная пара с другим телепортом (pair)" % sid)

	var lanes: Array[Vector2i] = []
	var raw_lanes: Variant = data.get("lanes", [])
	if not raw_lanes is Array:
		errors.append("поле lanes должно быть массивом")
	else:
		for l: Variant in raw_lanes:
			if not is_point(l) or not is_int(l[0]) or not is_int(l[1]):
				errors.append("ребро %s: нужна пара целых id" % str(l))
				continue
			var a := int(l[0])
			var b := int(l[1])
			var lane := Vector2i(mini(a, b), maxi(a, b))
			if not star_ids.has(a):
				errors.append("ребро [%d, %d]: нет звезды %d" % [a, b, a])
			if not star_ids.has(b):
				errors.append("ребро [%d, %d]: нет звезды %d" % [a, b, b])
			if a == b:
				errors.append("ребро [%d, %d]: петля" % [a, b])
			elif teleports.get(a, -1) == b:
				errors.append("ребро [%d, %d]: между телепортами пары обычного ребра не бывает" % [a, b])
			if lanes.has(lane):
				errors.append("повтор ребра [%d, %d]" % [a, b])
			lanes.append(lane)

	var clusters: Variant = data.get("clusters", [])
	if not clusters is Array:
		errors.append("поле clusters должно быть массивом")
	else:
		var cluster_ids: Dictionary = {}
		var clustered: Dictionary = {}  # id звезды -> занята кластером
		for c: Variant in clusters:
			if not c is Dictionary or not is_int(c.get("id")) or not c.get("stars") is Array \
					or (c["stars"] as Array).is_empty() or not (c["stars"] as Array).all(is_int) \
					or not c.get("entries") is Array or not (c["entries"] as Array).all(
						func(e: Variant) -> bool: return is_point(e) and is_int(e[0]) and is_int(e[1])):
				errors.append("кластер %s: нужен объект с id, stars (id звёзд) и entries (рёбра)" % str(c))
				continue
			var cid := int(c["id"])
			if cluster_ids.has(cid):
				errors.append("повтор id кластера %d" % cid)
			cluster_ids[cid] = true
			var inside := PackedInt32Array()
			for raw: Variant in c["stars"]:
				var sid := int(raw)
				if not star_ids.has(sid):
					errors.append("кластер %d: нет звезды %d" % [cid, sid])
				elif clustered.has(sid):
					errors.append("кластер %d: звезда %d уже в кластере" % [cid, sid])
				clustered[sid] = true
				inside.append(sid)
			var entries: Array[Vector2i] = []
			for e: Array in c["entries"]:
				entries.append(Vector2i(mini(int(e[0]), int(e[1])), maxi(int(e[0]), int(e[1]))))
			entries.sort()
			var outward := Cluster.boundary(inside, lanes)
			outward.sort()
			if entries.size() < 1 or entries.size() > 2:
				errors.append("кластер %d: входов должно быть 1 или 2" % cid)
			elif entries != outward:
				errors.append("кластер %d: входы должны быть всеми его рёбрами наружу (их %d)" % [cid, outward.size()])
			for sid: int in teleports:
				if inside.has(sid) and not inside.has(int(teleports[sid])):
					errors.append("кластер %d: варп телепорта %d ведёт наружу в обход входов" % [cid, sid])

	var anomalies: Variant = data.get("anomalies", [])
	if not anomalies is Array or not (anomalies as Array).all(func(item: Variant) -> bool: return item is Dictionary):
		errors.append("поле anomalies должно быть массивом объектов")
	var challenges: Variant = data.get("challenges", {})
	if not challenges is Dictionary or not (challenges as Dictionary).values().all(is_number):
		errors.append("поле challenges должно быть объектом с числами")

	if not errors.is_empty():
		return {"ok": false, "level": null, "errors": errors}

	var level := LevelData.new()
	level.id = data.get("id", "")
	level.name = data.get("name", "")
	level.size = Vector2i(int(level_size[0]), int(level_size[1]))
	level.seed = int(data.get("seed", 0))
	for p: Dictionary in players:
		level.players.append(PlayerState.from_dict(p))
	for s: Dictionary in stars:
		level.stars.append(StarState.from_dict(s))
	level.lanes = lanes
	for c: Dictionary in clusters:
		level.clusters.append(Cluster.from_dict(c))
	level.anomalies.assign(anomalies as Array)
	for key: String in challenges:
		level.challenges[key] = int(challenges[key])
	return {"ok": true, "level": level, "errors": errors}


static func load_file(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		var message := "не удалось открыть %s: %s" % [path, error_string(FileAccess.get_open_error())]
		return {"ok": false, "level": null, "errors": PackedStringArray([message])}
	return parse(file.get_as_text())


static func to_json(level: LevelData) -> String:
	var data := {
		"id": level.id,
		"name": level.name,
		"size": [level.size.x, level.size.y],
		"seed": level.seed,
		"players": level.players.map(func(p: PlayerState) -> Dictionary: return p.to_dict()),
		"stars": level.stars.map(func(s: StarState) -> Dictionary: return s.to_dict()),
		"lanes": level.lanes.map(func(l: Vector2i) -> Array: return [l.x, l.y]),
		"anomalies": level.anomalies,
		"challenges": level.challenges,
	}
	# без кластеров поля нет: старые уровни сохраняются как раньше
	if not level.clusters.is_empty():
		data["clusters"] = level.clusters.map(func(c: Cluster) -> Dictionary: return c.to_dict())
	return JSON.stringify(data, "\t")


static func save_file(level: LevelData, path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(to_json(level))
	return file.get_error()


static func is_number(value: Variant) -> bool:
	return value is float or value is int


static func is_int(value: Variant) -> bool:
	return is_number(value) and float(value) == floorf(float(value))


static func is_point(value: Variant) -> bool:
	return value is Array and value.size() == 2 and is_number(value[0]) and is_number(value[1])
