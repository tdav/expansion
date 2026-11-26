class_name Sim extends RefCounted
## Симуляция партии.
##
## step(dt) принимает реальное время и делает не больше MAX_STEPS_PER_CALL шагов по FIXED_DT;
## каждый шаг продвигает партию на FIXED_DT * game_speed игрового времени (elapsed — игровое).
## После game_over партия стоит и команды отклоняются.
##
## Команды apply_command:
##   {"t":"send","p":1,"src":[0,2],"dst":3,"pct":1.0}   -> cmd_send
##   {"t":"wp","p":1,"src":0,"dst":3}                   -> cmd_set_waypoint
##   {"t":"wpc","p":1,"src":0}                          -> cmd_clear_waypoint
##   {"t":"up","p":1,"s":2,"k":1}                       -> cmd_upgrade (k — StarState.Upgrade)
## После JSON все числа в команде — float: приводить через int()/float().
## apply_command не проверяет, что отправитель — это игрок p: это дело сетевого слоя.
##
## Снимок: {"v":1,"t":elapsed,"stars":[StarState.to_dict()],"fleets":[FleetState.to_dict()],
##          "players":[PlayerState.to_dict()],"moves":{"1":n},"next_fleet_id":n,"anomalies":[Anomaly.to_dict()],
##          "clashes":[{"pos":[x,y],"owners":[a,b],"at":t}]}  — необязательное: в старом снимке его нет
## — ключи moves строковые (JSON).
## apply_snapshot обновляет звёзды на месте (ссылки на StarState остаются) и не шлёт сигналы;
## звёзды берутся из уровня (незнакомые пропускаются), негодный снимок отбрасывается (false).
## Граф, game_speed и paused в снимок не входят.

signal star_captured(star_id: int, old_owner: int, new_owner: int)
signal fleet_launched(fleet_id: int)
signal game_over(winner_id: int)  # -1 = нет победителя (все проиграли)

var stars: Array[StarState] = []
var fleets: Array[FleetState] = []
var players: Array[PlayerState] = []
var graph: StarGraph = StarGraph.new()
var anomalies: Array[Anomaly] = []
var game_speed: float = 1.0
var paused: bool = false
var elapsed: float = 0.0

var is_over: bool = false
var moves: Dictionary = {}  # id игрока -> число ходов
var next_fleet_id: int = 0
var accumulator: float = 0.0  # реальное время, ещё не отыгранное шагами
## Недавние встречи флотов для вспышки: {"pos": Vector2, "owners": [a, b], "at": elapsed}.
## Список, а не сигнал: сетевой клиент партию не считает и узнаёт о встрече только из снимка.
var recent_clashes: Array[Dictionary] = []


## Копирует состояние уровня: партия не меняет LevelData.
static func from_level(level: LevelData) -> Sim:
	var sim := Sim.new()
	for star: StarState in level.stars:
		sim.stars.append(StarState.from_dict(star.to_dict()))
	for player: PlayerState in level.players:
		sim.players.append(PlayerState.from_dict(player.to_dict()))
	for lane: Vector2i in level.lanes:
		sim.graph.add_lane(lane.x, lane.y)
	sim.anomalies = Anomaly.from_level(level)
	return sim


func step(dt: float) -> void:
	if paused or is_over:
		return
	accumulator += maxf(dt, 0.0)
	var steps := 0
	# допуск, чтобы сумма долей FIXED_DT не теряла шаг из-за округления
	while accumulator >= Balance.FIXED_DT - 1e-9 and not is_over:
		if steps == Balance.MAX_STEPS_PER_CALL:
			accumulator = 0.0  # остаток огромного dt отбрасывается
			break
		accumulator -= Balance.FIXED_DT
		steps += 1
		_tick(Balance.FIXED_DT * game_speed)


func cmd_send(player_id: int, src_ids: PackedInt32Array, dst: int, pct: float) -> bool:
	if is_over or not (pct > 0.0 and pct <= 1.0):
		return false
	var sent := false
	var seen: Dictionary = {}
	for src: int in src_ids:
		var star := _own_star(player_id, src)
		if star == null or src == dst or seen.has(src):
			continue
		seen[src] = true
		var count := floori(star.ships * pct)
		var path := path_for(player_id, src, dst)
		if count < 1 or path.is_empty():
			continue
		_launch(star, count, path)
		sent = true
	if sent:
		moves[player_id] = moves_of(player_id) + 1
	return sent


func cmd_set_waypoint(player_id: int, src: int, dst: int) -> bool:
	var star := _own_star(player_id, src)
	if is_over or star == null or src == dst or path_for(player_id, src, dst).is_empty():
		return false
	star.waypoint_target = dst
	moves[player_id] = moves_of(player_id) + 1
	return true


func cmd_clear_waypoint(player_id: int, src: int) -> bool:
	var star := _own_star(player_id, src)
	if is_over or star == null or star.waypoint_target == -1:
		return false
	star.waypoint_target = -1
	return true


## Тип апгрейда у звезды один: поверх щита производство не ставится, и наоборот.
func cmd_upgrade(player_id: int, star_id: int, kind: StarState.Upgrade) -> bool:
	var star := _own_star(player_id, star_id)
	if is_over or star == null or kind == StarState.Upgrade.NONE:
		return false
	if star.upgrade != StarState.Upgrade.NONE and star.upgrade != kind:
		return false
	var level := star.upgrade_level + 1 if star.upgrade == kind else 1
	if level >= Balance.UPGRADE_COST.size() or star.ships < Balance.UPGRADE_COST[level]:
		return false
	star.ships -= Balance.UPGRADE_COST[level]
	star.upgrade = kind
	star.upgrade_level = level
	return true


## Команда приходит из сети: любое неверное поле — false без ошибок скрипта.
func apply_command(cmd: Dictionary) -> bool:
	var type: Variant = cmd.get("t")
	var player: Variant = cmd.get("p")
	if not type is String or not LevelIO.is_int(player):
		return false
	var src: Variant = cmd.get("src")
	var dst: Variant = cmd.get("dst")
	match type as String:
		"send":
			var pct: Variant = cmd.get("pct")
			if not src is Array or not (src as Array).all(LevelIO.is_int):
				return false
			if not LevelIO.is_int(dst) or not LevelIO.is_number(pct):
				return false
			return cmd_send(int(player), PackedInt32Array(src as Array), int(dst), float(pct))
		"wp":
			if not LevelIO.is_int(src) or not LevelIO.is_int(dst):
				return false
			return cmd_set_waypoint(int(player), int(src), int(dst))
		"wpc":
			if not LevelIO.is_int(src):
				return false
			return cmd_clear_waypoint(int(player), int(src))
		"up":
			var star_id: Variant = cmd.get("s")
			var kind: Variant = cmd.get("k")
			if not LevelIO.is_int(star_id) or not LevelIO.is_int(kind):
				return false
			if int(kind) < 0 or int(kind) >= StarState.UPGRADE_NAMES.size():
				return false
			return cmd_upgrade(int(player), int(star_id), int(kind) as StarState.Upgrade)
	return false


## Кратчайший путь через звёзды игрока; пустой, если пути (или звезды) нет.
func path_for(player_id: int, src: int, dst: int) -> PackedInt32Array:
	var positions: Dictionary = {}
	for star: StarState in stars:
		positions[star.id] = star.pos
	if not positions.has(src) or not positions.has(dst):
		return PackedInt32Array()
	return graph.shortest_path(src, dst, positions,
		func(id: int) -> bool: return star_by_id(id).owner == player_id)


## null, если звезды нет.
func star_by_id(id: int) -> StarState:
	for star: StarState in stars:
		if star.id == id:
			return star
	return null


func moves_of(player_id: int) -> int:
	return moves.get(player_id, 0)


## Есть звёзды или флоты.
func is_alive(player_id: int) -> bool:
	return stars.any(func(s: StarState) -> bool: return s.owner == player_id) \
		or fleets.any(func(f: FleetState) -> bool: return f.owner == player_id)


## id победителя (единственный владелец звёзд); -1, пока партия идёт.
func winner() -> int:
	var found := -1
	for star: StarState in stars:
		if star.owner == 0:
			continue
		if found != -1 and found != star.owner:
			return -1
		found = star.owner
	return found


func to_snapshot() -> Dictionary:
	var moves_out: Dictionary = {}
	for id: int in moves:
		moves_out[str(id)] = moves[id]
	return {
		"v": 1,
		"t": elapsed,
		"stars": stars.map(func(s: StarState) -> Dictionary: return s.to_dict()),
		"fleets": fleets.map(func(f: FleetState) -> Dictionary: return f.to_dict()),
		"players": players.map(func(p: PlayerState) -> Dictionary: return p.to_dict()),
		"moves": moves_out,
		"next_fleet_id": next_fleet_id,
		"anomalies": anomalies.map(func(a: Anomaly) -> Dictionary: return a.to_dict()),
		"clashes": recent_clashes.map(func(c: Dictionary) -> Dictionary:
			return {"pos": [c["pos"].x, c["pos"].y], "owners": c["owners"].duplicate(), "at": c["at"]}),
	}


## Снимок приходит из сети: сначала проверяются все поля, и только потом меняется состояние.
## false — снимок отброшен целиком. Незнакомые звёзды не добавляются, флоты ходят только по знакомым.
func apply_snapshot(s: Dictionary) -> bool:
	var number := LevelIO.is_number
	var whole := LevelIO.is_int
	var text := func(v: Variant) -> bool: return v is String
	var flag := func(v: Variant) -> bool: return v is bool
	var point := LevelIO.is_point
	# список словарей, в каждом из которых все поля проходят свою проверку
	var rows := func(list: Variant, fields: Dictionary) -> bool:
		return list is Array and (list as Array).all(func(d: Variant) -> bool:
			return d is Dictionary and fields.keys().all(func(key: String) -> bool:
				return (fields[key] as Callable).call((d as Dictionary).get(key))))
	var known: Array = stars.map(func(star: StarState) -> int: return star.id)
	var route := func(v: Variant) -> bool:
		return v is Array and (v as Array).size() > 1 \
				and (v as Array).all(func(id: Variant) -> bool: return whole.call(id) and known.has(int(id)))
	var level_index := func(v: Variant) -> bool:
		return whole.call(v) and int(v) >= 0 and int(v) < Balance.UPGRADE_COST.size()
	var html := func(v: Variant) -> bool: return v is String and Color.html_is_valid(v as String)
	var pair := func(v: Variant) -> bool: return v is Array and (v as Array).size() == 2 and (v as Array).all(whole)
	var version: Variant = s.get("v")
	var moved: Variant = s.get("moves")
	if not (whole.call(version) and int(version) == 1 and number.call(s.get("t")) \
			and whole.call(s.get("next_fleet_id", 0)) \
			and moved is Dictionary and (moved as Dictionary).keys().all(text) \
			and (moved as Dictionary).values().all(whole) \
			and rows.call(s.get("stars"), {"id": whole, "pos": point, "size": text, "owner": whole,
				"ships": number, "upgrade": text, "upgrade_level": level_index, "waypoint_target": whole,
				"name": text}) \
			and rows.call(s.get("fleets"), {"id": whole, "owner": whole, "count": whole, "path": route,
				"leg": whole, "progress": number}) \
			and (s["fleets"] as Array).all(func(d: Dictionary) -> bool:
				return int(d["leg"]) >= 0 and int(d["leg"]) < (d["path"] as Array).size() - 1) \
			and rows.call(s.get("players"), {"id": whole, "color": html, "ai": flag, "difficulty": text,
				"aggression": number, "remote": flag, "prod_bonus": number}) \
			and rows.call(s.get("anomalies", []), {"pos": point, "lane": point, "spawn_at": number,
				"duration": number, "amount": whole, "taken_by": whole}) 				and rows.call(s.get("clashes", []), {"pos": point, "owners": pair, "at": number})):
		return false
	elapsed = float(s["t"])
	for d: Dictionary in s["stars"]:
		var fresh := StarState.from_dict(d)
		var star := star_by_id(fresh.id)
		if star == null:
			continue
		for key: String in ["pos", "size", "owner", "ships", "upgrade", "upgrade_level", "waypoint_target", "name"]:
			star.set(key, fresh.get(key))
	fleets.clear()
	for d: Dictionary in s["fleets"]:
		fleets.append(FleetState.from_dict(d))
	players.clear()
	for d: Dictionary in s["players"]:
		players.append(PlayerState.from_dict(d))
	moves.clear()
	for key: String in s["moves"]:
		moves[key.to_int()] = int(s["moves"][key])
	next_fleet_id = int(s.get("next_fleet_id", 0))
	anomalies.clear()
	for d: Dictionary in s.get("anomalies", []):
		anomalies.append(Anomaly.from_dict(d))
	recent_clashes.clear()
	for d: Dictionary in s.get("clashes", []):
		recent_clashes.append({"pos": Vector2(float(d["pos"][0]), float(d["pos"][1])),
				"owners": [int(d["owners"][0]), int(d["owners"][1])], "at": float(d["at"])})
	is_over = false
	accumulator = 0.0
	return true


func _tick(dt: float) -> void:
	elapsed += dt
	for star: StarState in stars:
		_produce(star, dt)
	_move_fleets(dt)
	recent_clashes = recent_clashes.filter(
			func(c: Dictionary) -> bool: return elapsed - float(c["at"]) <= Balance.CLASH_FX_TIME)
	var winner_id := winner()
	var nobody := fleets.is_empty() and stars.all(func(s: StarState) -> bool: return s.owner == 0)
	if winner_id != -1 or nobody:
		is_over = true
		game_over.emit(winner_id)


## Вейпоинт пересылает каждый целый произведённый корабль: накопленное и дробь остаются на звезде.
## Полная звезда не производит, значит и не пересылает (§B.3).
func _produce(star: StarState, dt: float) -> void:
	var cap := Balance.cap(star)
	if star.owner == 0 or star.ships >= cap:
		return
	var bonus := 1.0
	for player: PlayerState in players:
		if player.id == star.owner:
			bonus = player.prod_bonus
	var before := floori(star.ships)
	star.ships = minf(star.ships + Balance.production(star, bonus) * dt, cap)
	var fresh := floori(star.ships) - before
	if star.waypoint_target == -1 or fresh < 1:
		return
	var path := path_for(star.owner, star.id, star.waypoint_target)
	if path.size() > 1:
		_launch(star, fresh, path)


## Порядок важен: сначала летят все, потом встречи в пути и только затем прибытия.
func _move_fleets(dt: float) -> void:
	for fleet: FleetState in fleets:
		var before := fleet.progress
		fleet.progress += Balance.FLEET_SPEED * dt
		Anomaly.pass_fleet(anomalies, fleet, star_by_id(fleet.path[fleet.leg]),
				star_by_id(fleet.path[fleet.leg + 1]), before, fleet.progress, elapsed)
	# встречи проверяются и до пересадки (на старом ребре), и после неё (на новом)
	var moved := true
	while moved:
		_clash()
		moved = false
		for fleet: FleetState in fleets:
			if not _can_transit(fleet):
				continue
			var from := star_by_id(fleet.path[fleet.leg])
			var via := star_by_id(fleet.path[fleet.leg + 1])
			fleet.leg += 1
			fleet.progress -= from.pos.distance_to(via.pos)
			Anomaly.pass_fleet(anomalies, fleet, via, star_by_id(fleet.path[fleet.leg + 1]),
					0.0, fleet.progress, elapsed)
			moved = true
	# копия: обработчики сигналов могут запускать новые флоты во время обхода
	for fleet: FleetState in fleets.duplicate():
		var from := star_by_id(fleet.path[fleet.leg])
		var next := star_by_id(fleet.path[fleet.leg + 1])
		# звезда могла стать своей только что, от прибытия соседа: транзит будет в следующем тике
		if fleet.progress < from.pos.distance_to(next.pos) or _can_transit(fleet):
			continue
		fleets.erase(fleet)
		var old_owner := next.owner
		Battle.arrive(next, fleet.owner, fleet.count)
		if next.owner != old_owner:
			star_captured.emit(next.id, old_owner, next.owner)


## Долетел до звезды, за которой есть ещё ребро. Транзит только через свою звезду;
## чужая (в том числе захваченная в пути) — бой.
func _can_transit(fleet: FleetState) -> bool:
	if fleet.leg + 2 >= fleet.path.size():
		return false
	var next := star_by_id(fleet.path[fleet.leg + 1])
	return next.owner == fleet.owner 			and fleet.progress >= star_by_id(fleet.path[fleet.leg]).pos.distance_to(next.pos)


## Встречные флоты разных игроков на одном ребре бьются 1:1; щиты в пути не действуют.
func _clash() -> void:
	var by_lane: Dictionary = {}  # Vector2i(a < b) -> Array флотов на ребре
	for fleet: FleetState in fleets:
		var a := fleet.path[fleet.leg]
		var b := fleet.path[fleet.leg + 1]
		var lane := Vector2i(mini(a, b), maxi(a, b))
		if not by_lane.has(lane):
			by_lane[lane] = []
		(by_lane[lane] as Array).append(fleet)
	var meetings: Array[Dictionary] = []
	for lane: Vector2i in by_lane:
		var list: Array = by_lane[lane]
		if list.size() < 2:
			continue
		var length := star_by_id(lane.x).pos.distance_to(star_by_id(lane.y).pos)
		for i: int in list.size():
			var one: FleetState = list[i]
			for j: int in range(i + 1, list.size()):
				var two: FleetState = list[j]
				var excess := one.progress + two.progress - length
				# разное начало на общем ребре — встречный курс
				if excess >= 0.0 and one.owner != two.owner and one.path[one.leg] != two.path[two.leg]:
					meetings.append({"one": one, "two": two, "excess": excess})
	# чем больше перехлёст, тем раньше встретились; id — чтобы порядок равных был одинаковым
	meetings.sort_custom(func(x: Dictionary, y: Dictionary) -> bool:
		if x["excess"] != y["excess"]:
			return x["excess"] > y["excess"]
		var first := Vector2i((x["one"] as FleetState).id, (x["two"] as FleetState).id)
		return first < Vector2i((y["one"] as FleetState).id, (y["two"] as FleetState).id))
	for meeting: Dictionary in meetings:
		var one: FleetState = meeting["one"]
		var two: FleetState = meeting["two"]
		var lost := mini(one.count, two.count)
		if lost <= 0:
			continue  # один из пары уже погиб в более ранней встрече
		one.count -= lost
		two.count -= lost
		var from := star_by_id(one.path[one.leg]).pos
		var to := star_by_id(one.path[one.leg + 1]).pos
		var along := clampf(one.progress / maxf(from.distance_to(to), 1.0), 0.0, 1.0)
		recent_clashes.append({"pos": from.lerp(to, along), "owners": [one.owner, two.owner], "at": elapsed})
		for fleet: FleetState in [one, two]:
			if fleet.count == 0:
				fleets.erase(fleet)


## null, если звезды нет, она чужая или команда идёт от нейтрала.
func _own_star(player_id: int, star_id: int) -> StarState:
	var star := star_by_id(star_id)
	return star if star != null and player_id > 0 and star.owner == player_id else null


func _launch(star: StarState, count: int, path: PackedInt32Array) -> void:
	star.ships -= count
	var fleet := FleetState.new()
	fleet.id = next_fleet_id
	next_fleet_id += 1
	fleet.owner = star.owner
	fleet.count = count
	fleet.path = path
	fleets.append(fleet)
	fleet_launched.emit(fleet.id)
