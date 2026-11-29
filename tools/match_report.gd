extends SceneTree
## Разбор записи партии (MatchLog) по числам. Графика не нужна:
##   godot --headless --path . -s tools/match_report.gd -- <файл записи>
## Сторона — команда, а в партии без команд — игрок. «Фронт игрока» — звёзды локального игрока и
## соседние с ними по рёбрам на момент команды.

const TABLE_ROWS := 40  # не больше стольких строк в таблице срезов


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		printerr("использование: -- <файл записи партии>")
		quit(1)
		return
	var records := MatchLog.read_file(args[0])
	if records.is_empty() or records[0]["k"] != "head":
		printerr("не читается или нет шапки: ", args[0])
		quit(1)
		return
	print(build(records))
	quit(0)


static func build(records: Array[Dictionary]) -> String:
	var head: Dictionary = records[0]
	var local := int(head["local"])
	var level: Dictionary = head["level"]

	var names: Dictionary = {0: "нейтрал"}  # id игрока -> имя
	var sides: Dictionary = {}  # id игрока -> сторона
	var side_list: Array[String] = []
	for player: Dictionary in head["players"]:
		var id := int(player["id"])
		var team := int(player["team"])
		names[id] = str(player["name"]) if not str(player["name"]).is_empty() else "Игрок %d" % id
		sides[id] = "Команда %d" % team if team != 0 else str(names[id])
		if not side_list.has(sides[id]):
			side_list.append(sides[id])
	side_list.sort()

	var owners: Dictionary = {}  # id звезды -> владелец по ходу записи
	var star_names: Dictionary = {}
	for star: Dictionary in level["stars"]:
		owners[int(star["id"])] = int(star["owner"])
		var title := str(star.get("name", ""))
		star_names[int(star["id"])] = "№%d" % int(star["id"]) if title.is_empty() else "№%d %s" % [int(star["id"]), title]
	var near: Dictionary = {}  # id звезды -> соседи
	for lane: Array in level["lanes"]:
		for pair: Array in [[int(lane[0]), int(lane[1])], [int(lane[1]), int(lane[0])]]:
			if not near.has(pair[0]):
				near[pair[0]] = []
			(near[pair[0]] as Array).append(pair[1])

	var attacks: Dictionary = {}  # id -> счётчики команд
	var idle: Dictionary = {}  # id -> Vector3(простаивало, всего, сумма полных звёзд)
	for id: int in sides:
		attacks[id] = {"players": 0, "players_ships": 0, "neutral": 0, "neutral_ships": 0, "support": 0,
				"support_ships": 0, "waypoints": 0, "rejected": 0, "targets": {}, "front": 0, "front_ships": 0,
				"help": 0, "help_ships": 0}
		idle[id] = Vector3.ZERO
	var rows: Array[Dictionary] = []  # срезы по сторонам: {"t", сторона -> [звёзд, кораблей, производство]}
	var losses: PackedStringArray = []
	var taken: Dictionary = {}  # "кто у кого" -> сколько звёзд
	var outs: PackedStringArray = []
	var ending := ""

	for record: Dictionary in records:
		var time := clock(float(record.get("t", 0.0)))
		match record["k"]:
			"snap":
				var row: Dictionary = {"t": float(record["t"])}
				for side: String in side_list:
					row[side] = [0, 0, 0.0]
				for key: String in record["p"]:
					var id := key.to_int()
					var data: Dictionary = record["p"][key]
					var ships := int(data["on_stars"]) + int(data["flying"])
					var total: Array = row[sides[id]]
					total[0] += int(data["stars"])
					total[1] += ships
					total[2] += float(data["prod"])
					idle[id] += Vector3(float(data["idle"]), ships, float(data["full"]))
				rows.append(row)
			"cmd":
				var cmd: Dictionary = record["c"]
				var id := int(cmd.get("p", 0))
				if not attacks.has(id):
					continue
				var stat: Dictionary = attacks[id]
				if not record["ok"]:
					stat["rejected"] += 1
					continue
				if cmd.get("t") == "wp":
					stat["waypoints"] += 1
				if cmd.get("t") != "send":
					continue
				var target := int(record["to"])
				var ships := int(record["n"])
				var star := int(cmd["dst"])
				var kind := "players"
				if target == 0:
					kind = "neutral"
				elif sides.get(target) == sides[id]:
					kind = "support"
				stat[kind] += 1
				stat[kind + "_ships"] += ships
				if kind == "support":
					if target == local and id != local:
						stat["help"] += 1
						stat["help_ships"] += ships
					continue
				var targets: Dictionary = stat["targets"]
				targets[target] = (targets.get(target, Vector2i.ZERO) as Vector2i) + Vector2i(1, ships)
				if (near.get(star, []) as Array).any(func(n: int) -> bool: return owners[n] == local):
					stat["front"] += 1
					stat["front_ships"] += ships
			"ev":
				match record["e"]:
					"capture":
						var old := int(record["old"])
						var new := int(record["new"])
						owners[int(record["star"])] = new
						if old != 0:
							losses.append("  %6s  %s: %s → %s" % [time, star_names[int(record["star"])], names[old], names[new]])
							var key := "%s у %s" % [names[new], names[old]]
							taken[key] = int(taken.get(key, 0)) + 1
					"out":
						outs.append("  %6s  выбывает %s" % [time, names[int(record["p"])]])
					"end":
						var winner := int(record["winner"])
						ending = "Победил: %s (%s)" % ["никто" if winner == -1 else str(sides[winner]), time]

	var out: PackedStringArray = []
	out.append("Партия: режим %s, скорость %s×, туман %s, сложность ИИ %s, зерно %d, звёзд %d" % [head["mode"],
			str(head["speed"]), "есть" if head["fog"] else "нет", head["difficulty"], int(head["seed"]),
			(level["stars"] as Array).size()])
	for player: Dictionary in head["players"]:
		var id := int(player["id"])
		out.append("  %d %s — %s, %s%s" % [id, names[id], sides[id],
				"ИИ " + str(player["difficulty"]) if player["ai"] else "человек", " (локальный)" if id == local else ""])
	out.append(ending if not ending.is_empty() else "Партия оборвана: конец не записан (последний срез %s)" %
			("нет" if rows.is_empty() else clock(rows.back()["t"])))
	out.append_array(outs)

	out.append("\n== Срезы по сторонам (звёзд / кораблей / производство в секунду) ==")
	var line := "  время "
	for side: String in side_list:
		line += "| %-23s" % side
	out.append(line)
	var step := maxi(ceili(rows.size() / float(TABLE_ROWS)), 1)
	for i: int in rows.size():
		if i % step != 0 and i != rows.size() - 1:
			continue
		line = "  %6s" % clock(rows[i]["t"])
		for side: String in side_list:
			var total: Array = rows[i][side]
			line += "| %4d / %6d / %6.1f " % [total[0], total[1], total[2]]
		out.append(line)

	out.append("\n== Кто вышел вперёд ==")
	for metric: Array in [[1, "По кораблям"], [2, "По производству"]]:
		out.append("%s:" % metric[1])
		var leader := ""
		for row: Dictionary in rows:
			var best := ""
			var best_value := -1.0
			var second := -1.0
			for side: String in side_list:
				var value := float((row[side] as Array)[metric[0]])
				if value > best_value:
					second = best_value
					best_value = value
					best = side
				else:
					second = maxf(second, value)
			if best != leader and best_value > second:
				leader = best
				out.append("  %6s  впереди %s: %.1f против %.1f" % [clock(row["t"]), best, best_value, second])
		if leader.is_empty():
			out.append("  перевеса не было")

	out.append("\n== Простаивающие корабли (на звёздах на пределе вместимости, доля по всем срезам) ==")
	for id: int in sides:
		var sum: Vector3 = idle[id]
		out.append("  %-12s %5.1f %%   звёзд на пределе в среднем: %.1f" % [names[id],
				100.0 * sum.x / maxf(sum.y, 1.0), sum.z / maxf(rows.size(), 1.0)])

	out.append("\n== Атаки (принятые команды отправки; средний размер — кораблей в команде) ==")
	for id: int in sides:
		var stat: Dictionary = attacks[id]
		out.append("  %-12s по игрокам %d (ср. %.1f), по нейтралам %d (ср. %.1f), подкреплений %d (ср. %.1f), автопутей назначено %d, отклонено команд %d" % [
				names[id], stat["players"], average(stat, "players"), stat["neutral"], average(stat, "neutral"),
				stat["support"], average(stat, "support"), stat["waypoints"], stat["rejected"]])

	out.append("\n== Атаки союзников локального игрока (%s) ==" % names[local])
	var allies := sides.keys().filter(func(id: int) -> bool: return id != local and sides[id] == sides[local])
	if allies.is_empty():
		out.append("  союзников нет")
	for id: int in allies:
		var stat: Dictionary = attacks[id]
		var targets: PackedStringArray = []
		for target: int in stat["targets"]:
			var sum: Vector2i = stat["targets"][target]
			targets.append("%s — %d (кораблей %d)" % [names[target], sum.x, sum.y])
		out.append("  %s: цели: %s" % [names[id], "атак не было" if targets.is_empty() else "; ".join(targets)])
		out.append("    по фронту игрока: %d из %d атак (кораблей %d из %d); подкреплений игроку: %d (кораблей %d)" % [
				stat["front"], int(stat["players"]) + int(stat["neutral"]), stat["front_ships"],
				int(stat["players_ships"]) + int(stat["neutral_ships"]), stat["help"], stat["help_ships"]])

	out.append("\n== Потерянные звёзды (отнятые у игроков) ==")
	for key: String in taken:
		out.append("  %s: %d" % [key, taken[key]])
	out.append_array(losses)
	if losses.is_empty():
		out.append("  звёзды у игроков не отнимали")
	return "\n".join(out)


static func average(stat: Dictionary, kind: String) -> float:
	return float(stat[kind + "_ships"]) / maxf(float(stat[kind]), 1.0)


static func clock(seconds: float) -> String:
	var whole := floori(seconds + 0.05)
	return "%d:%02d" % [floori(whole / 60.0), whole % 60]
