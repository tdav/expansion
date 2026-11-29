class_name Sim extends RefCounted
## Симуляция партии.
##
## step(dt) принимает реальное время и делает не больше MAX_STEPS_PER_CALL шагов по FIXED_DT;
## каждый шаг продвигает партию на FIXED_DT * game_speed игрового времени (elapsed — игровое).
## После game_over партия стоит и команды отклоняются.
## Вейпоинт: раз в Balance.WAYPOINT_BATCH игрового времени звезда шлёт по нему весь целый гарнизон
## (см. _send_waypoints).
##
## Команды apply_command:
##   {"t":"send","p":1,"src":[0,2],"dst":3,"pct":1.0}   -> cmd_send
##   {"t":"wp","p":1,"src":0,"dst":3}                   -> cmd_set_waypoint
##   {"t":"wpc","p":1,"src":0}                          -> cmd_clear_waypoint
##   {"t":"up","p":1,"s":2,"k":1}                       -> cmd_upgrade (k — StarState.Upgrade)
##   {"t":"sw","p":1,"s":2}                             -> cmd_switch_upgrade
## После JSON все числа в команде — float: приводить через int()/float().
## apply_command не проверяет, что отправитель — это игрок p: это дело сетевого слоя.
##
## Снимок: {"v":1,"t":elapsed,"stars":[StarState.to_dict()],"fleets":[FleetState.to_dict()],
##          "players":[PlayerState.to_dict()],"moves":{"1":n},"next_fleet_id":n,"anomalies":[Anomaly.to_dict()],
##          "clashes":[{"pos":[x,y],"owners":[a,b],"at":t}],"pulses":[{"star":id,"at":t}]}
## — clashes, pulses, поле игрока team и поля звёзд kind/pair/phase/switch_ready_at необязательны:
##   в старом снимке их нет
## — ключи moves строковые (JSON).
## apply_snapshot обновляет звёзды на месте (ссылки на StarState остаются) и не шлёт сигналы;
## звёзды берутся из уровня (незнакомые пропускаются), негодный снимок отбрасывается (false).
## Граф, game_speed и paused в снимок не входят.
##
## Команды (PlayerState.team): союзники — разные игроки с одинаковым ненулевым team. Их флоты не
## воюют, прилёт в союзную звезду — подкрепление её владельцу, транзит и варп идут и через союзные
## звёзды. Бонус кластера и апгрейды — только на своих. Побеждает команда, когда у другой нет ни
## звёзд, ни флотов; winner() и game_over отдают наименьший id игрока победившей команды.

signal star_captured(star_id: int, old_owner: int, new_owner: int)
signal fleet_launched(fleet_id: int)
## -1 = нет победителя (все проиграли); в командной партии — игрок победившей команды.
signal game_over(winner_id: int)

var stars: Array[StarState] = []
var fleets: Array[FleetState] = []
var players: Array[PlayerState] = []
var graph: StarGraph = StarGraph.new()
var anomalies: Array[Anomaly] = []
## Из уровня; в снимок не входят: владелец бонуса следует из owner звёзд.
var clusters: Array[Cluster] = []
var cluster_by_star: Dictionary = {}  # id звезды -> Cluster
var game_speed: float = 1.0
var paused: bool = false
var elapsed: float = 0.0
## Только для вида: игровое время, прошедшее у сетевого клиента после снимка. Правила его не читают.
var view_ahead: float = 0.0

var is_over: bool = false
var moves: Dictionary = {}  # id игрока -> число ходов
var next_fleet_id: int = 0
var accumulator: float = 0.0  # реальное время, ещё не отыгранное шагами
## Недавние встречи флотов для вспышки: {"pos": Vector2, "owners": [a, b], "at": elapsed}.
## Список, а не сигнал: сетевой клиент партию не считает и узнаёт о встрече только из снимка.
var recent_clashes: Array[Dictionary] = []
## Недавние импульсы пульсаров: {"star": id, "at": elapsed}; живут столько же, сколько встречи.
var recent_pulses: Array[Dictionary] = []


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
	for cluster: Cluster in level.clusters:
		sim.clusters.append(cluster)
		for id: int in cluster.stars:
			sim.cluster_by_star[id] = cluster
	sim._link_warps()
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
	# закрытый сейчас блокиратор вейпоинту не помеха: пересылка начнётся, когда он откроется
	if is_over or star == null or src == dst or path_for(player_id, src, dst, true).is_empty():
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


## Перевод апгрейда на другой тип: бесплатно, сразу, с потерей уровней (становится 1),
## не чаще раза в Balance.UPGRADE_SWITCH_COOLDOWN.
func cmd_switch_upgrade(player_id: int, star_id: int) -> bool:
	var star := _own_star(player_id, star_id)
	if is_over or star == null or star.upgrade == StarState.Upgrade.NONE or star.upgrade_level < 1:
		return false
	if Balance.switch_cooldown_left(star, elapsed) > 0.0:
		return false
	star.upgrade = StarState.Upgrade.PROD if star.upgrade == StarState.Upgrade.SHIELD else StarState.Upgrade.SHIELD
	star.upgrade_level = 1
	star.switch_ready_at = elapsed + Balance.UPGRADE_SWITCH_COOLDOWN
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
		"sw":
			var star_id: Variant = cmd.get("s")
			return LevelIO.is_int(star_id) and cmd_switch_upgrade(int(player), int(star_id))
	return false


## Самый быстрый путь через звёзды игрока и союзников (с учётом ловушек и варпа); пустой, если пути
## (или звезды) нет.
## Рёбра, закрытые сейчас блокираторами, непроходимы, если не ignore_blockers.
func path_for(player_id: int, src: int, dst: int, ignore_blockers: bool = false) -> PackedInt32Array:
	var positions: Dictionary = {}
	var by_id: Dictionary = {}
	for star: StarState in stars:
		positions[star.id] = star.pos
		by_id[star.id] = star
	if not positions.has(src) or not positions.has(dst):
		return PackedInt32Array()
	var open := func(a: int, b: int) -> bool:
		return Balance.blocker_open(by_id[a], elapsed) and Balance.blocker_open(by_id[b], elapsed)
	# вес ребра — время полёта в пикселях обычной скорости; без ловушек это длина, и лишний
	# вызов на каждое ребро не нужен (ИИ ищет пути постоянно)
	var weight := Callable()
	if stars.any(func(s: StarState) -> bool: return s.kind == StarState.Kind.TRAP):
		weight = func(a: int, b: int) -> float:
			return (positions[a] as Vector2).distance_to(positions[b]) / Balance.lane_speed_mult(by_id[a], by_id[b])
	return graph.shortest_path(src, dst, positions,
		func(id: int) -> bool: return friendly((by_id[id] as StarState).owner, player_id),
		Callable() if ignore_blockers else open, weight)


## Длины самых быстрых путей игрока от src до всех достижимых звёзд: id -> эффективные px
## (то же, что path_time(path_for(...)) * FLEET_SPEED, но одним обходом на источник — для ИИ).
## edges — кеш рёбер на время, пока не меняются владельцы звёзд и игровое время; сначала пустой,
## для другого игрока или другого ignore_blockers нужен свой.
func travel_lengths(player_id: int, src: int, ignore_blockers: bool, edges: Dictionary) -> Dictionary:
	var lengths: Dictionary = {src: 0.0}
	var queue: Array[int] = [src]
	var queued: Dictionary = {src: true}
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		queued.erase(current)
		var links: Array = edges.get(current, [])
		if links.is_empty():
			var from := star_by_id(current)
			var ids := PackedInt32Array()
			var costs := PackedFloat64Array()
			var through := PackedByteArray()  # 1 — через соседа можно лететь дальше
			for next: int in graph.neighbors(current):
				var to := star_by_id(next)
				if ignore_blockers or (Balance.blocker_open(from, elapsed) and Balance.blocker_open(to, elapsed)):
					ids.append(next)
					costs.append(from.pos.distance_to(to.pos) / Balance.lane_speed_mult(from, to))
					through.append(1 if friendly(to.owner, player_id) else 0)
			var warp: int = graph.warps.get(current, -1)
			# варп проходим, только если оба конца свои или союзные
			if warp != -1 and friendly(from.owner, player_id) and friendly(star_by_id(warp).owner, player_id):
				ids.append(warp)
				costs.append(0.0)
				through.append(1)
			links = [ids, costs, through]
			edges[current] = links
		var base: float = lengths[current]
		var targets: PackedInt32Array = links[0]
		var weights: PackedFloat64Array = links[1]
		var passable: PackedByteArray = links[2]
		for i: int in targets.size():
			var next := targets[i]
			var length := base + weights[i]
			if length < float(lengths.get(next, INF)):
				lengths[next] = length
				if passable[i] == 1 and not queued.has(next):
					queued[next] = true
					queue.append(next)
	return lengths


## Игровое время полёта по пути: с учётом ловушек; варп мгновенный.
func path_time(path: PackedInt32Array) -> float:
	var time := 0.0
	for i: int in range(1, path.size()):
		var a := star_by_id(path[i - 1])
		var b := star_by_id(path[i])
		time += _leg_length(a, b) / (Balance.FLEET_SPEED * Balance.lane_speed_mult(a, b))
	return time


## Время для таймеров на экране: между снимками у клиента оно идёт плавно.
func view_time() -> float:
	return elapsed + view_ahead


## false, пока хотя бы один из концов — закрытый блокиратор.
func lane_open(a: int, b: int) -> bool:
	return Balance.blocker_open(star_by_id(a), elapsed) and Balance.blocker_open(star_by_id(b), elapsed)


## null, если звезды нет.
func star_by_id(id: int) -> StarState:
	# обычно id совпадает с номером в списке (так нумерует генератор): без обхода всех звёзд
	if id >= 0 and id < stars.size() and stars[id].id == id:
		return stars[id]
	for star: StarState in stars:
		if star.id == id:
			return star
	return null


## Игрок, владеющий всеми звёздами кластера; 0, если такого нет.
func cluster_owner(cluster: Cluster) -> int:
	var found := 0
	for id: int in cluster.stars:
		var star := star_by_id(id)
		if star.owner == 0 or (found != 0 and star.owner != found):
			return 0
		found = star.owner
	return found


## Множитель производства звезды от кластера: бонус действует, пока владелец держит его целиком.
func cluster_mult(star: StarState) -> float:
	var cluster: Cluster = cluster_by_star.get(star.id)
	if cluster == null or cluster_owner(cluster) == 0:
		return 1.0
	return 1.0 + Balance.CLUSTER_PROD_BONUS


func moves_of(player_id: int) -> int:
	return moves.get(player_id, 0)


## 0 — без команды (и для нейтрала).
func team_of(player_id: int) -> int:
	for player: PlayerState in players:
		if player.id == player_id:
			return player.team
	return 0


## Разные игроки одной команды.
func are_allies(a: int, b: int) -> bool:
	if a == b:
		return false
	var team := team_of(a)
	return team != 0 and team == team_of(b)


## Свой или союзник. Без команд — то же, что a == b.
func friendly(a: int, b: int) -> bool:
	return a == b or are_allies(a, b)


func has_teams() -> bool:
	return players.any(func(p: PlayerState) -> bool: return p.team != 0)


## Есть звёзды или флоты у игрока или у любого его союзника.
func side_alive(player_id: int) -> bool:
	return is_alive(player_id) or players.any(
			func(p: PlayerState) -> bool: return are_allies(p.id, player_id) and is_alive(p.id))


## Есть звёзды или флоты.
func is_alive(player_id: int) -> bool:
	return stars.any(func(s: StarState) -> bool: return s.owner == player_id) \
		or fleets.any(func(f: FleetState) -> bool: return f.owner == player_id)


## id победителя (единственный владелец звёзд); -1, пока партия идёт.
## В командной партии учитываются и флоты, а id — наименьший среди игроков победившей команды.
func winner() -> int:
	if has_teams():
		var owners: Array = stars.map(func(s: StarState) -> int: return s.owner)
		owners.append_array(fleets.map(func(f: FleetState) -> int: return f.owner))
		var side := -1
		for owner: int in owners:
			if owner == 0:
				continue
			if side != -1 and not friendly(side, owner):
				return -1
			side = owner
		for player: PlayerState in players:
			if side != -1 and friendly(player.id, side):
				side = mini(side, player.id)
		return side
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
		"pulses": recent_pulses.map(func(p: Dictionary) -> Dictionary: return p.duplicate()),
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
				and (s["players"] as Array).all(
					func(d: Dictionary) -> bool: return whole.call(d.get("team", 0))) \
			and rows.call(s.get("anomalies", []), {"pos": point, "lane": point, "spawn_at": number,
				"duration": number, "amount": whole, "taken_by": whole}) \
				and rows.call(s.get("clashes", []), {"pos": point, "owners": pair, "at": number}) \
			and rows.call(s.get("pulses", []), {"star": whole, "at": number}) \
			and (s["stars"] as Array).all(func(d: Dictionary) -> bool:
				var kind: Variant = d.get("kind", "normal")
				return kind is String and StarState.KIND_NAMES.has(kind) \
						and whole.call(d.get("pair", -1)) and number.call(d.get("phase", 0)) \
						and number.call(d.get("switch_ready_at", 0)))):
		return false
	elapsed = float(s["t"])
	for d: Dictionary in s["stars"]:
		var fresh := StarState.from_dict(d)
		var star := star_by_id(fresh.id)
		if star == null:
			continue
		for key: String in ["pos", "size", "owner", "ships", "upgrade", "upgrade_level", "waypoint_target", "name",
				"switch_ready_at"]:
			star.set(key, fresh.get(key))
		for key: String in ["kind", "pair", "phase"]:
			if d.has(key):
				star.set(key, fresh.get(key))
	_link_warps()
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
	recent_pulses.clear()
	for d: Dictionary in s.get("pulses", []):
		recent_pulses.append({"star": int(d["star"]), "at": float(d["at"])})
	is_over = false
	accumulator = 0.0
	return true


func _tick(dt: float) -> void:
	var before := elapsed
	elapsed += dt
	for star: StarState in stars:
		_produce(star, dt)
	# границы пачек — кратные WAYPOINT_BATCH от начала партии: одинаковы у всех участников сети и
	# после снимка (в нём есть t), своих полей пачке не нужно
	if floorf(before / Balance.WAYPOINT_BATCH) != floorf(elapsed / Balance.WAYPOINT_BATCH):
		_send_waypoints()
	_move_fleets(dt)
	for star: StarState in stars:
		if star.kind == StarState.Kind.PULSAR and floorf((before + star.phase) / Balance.PULSAR_PERIOD) \
				!= floorf((elapsed + star.phase) / Balance.PULSAR_PERIOD):
			_pulse(star)
	recent_pulses = recent_pulses.filter(
			func(p: Dictionary) -> bool: return elapsed - float(p["at"]) <= Balance.CLASH_FX_TIME)
	recent_clashes = recent_clashes.filter(
			func(c: Dictionary) -> bool: return elapsed - float(c["at"]) <= Balance.CLASH_FX_TIME)
	var winner_id := winner()
	var nobody := fleets.is_empty() and stars.all(func(s: StarState) -> bool: return s.owner == 0)
	if winner_id != -1 or nobody:
		is_over = true
		game_over.emit(winner_id)


## Полная звезда не производит. Звезда с вейпоинтом пустеет каждую пачку и до предела не доходит.
func _produce(star: StarState, dt: float) -> void:
	var cap := Balance.cap(star)
	if star.owner == 0 or star.ships >= cap:
		return
	var bonus := 1.0
	for player: PlayerState in players:
		if player.id == star.owner:
			bonus = player.prod_bonus
	bonus *= cluster_mult(star)
	star.ships = minf(star.ships + Balance.production(star, bonus) * dt, cap)


## Пачка вейпоинтов: каждая звезда с вейпоинтом шлёт все целые корабли гарнизона (произведённые,
## прилетевшие, в том числе союзные, и стоявшие раньше) одним флотом; дробь остаётся.
## Петля по целям вейпоинтов (А→Б→…→А через свои и союзные звёзды) не шлёт — корабли копятся;
## звезда перед петлёй шлёт. Нет пути (блокиратор, потерян транзит) — корабли остаются.
func _send_waypoints() -> void:
	for star: StarState in stars:
		var count := floori(star.ships)
		if star.waypoint_target == -1 or star.owner == 0 or count < 1:
			continue
		var seen: Dictionary = {star.id: true}
		var next := star_by_id(star.waypoint_target)
		while next != null and next.waypoint_target != -1 and friendly(next.owner, star.owner) \
				and not seen.has(next.id):
			seen[next.id] = true
			next = star_by_id(next.waypoint_target)
		if next == star:
			continue
		var path := path_for(star.owner, star.id, star.waypoint_target)
		if path.size() > 1:
			_launch(star, count, path)


## Порядок важен: сначала летят все, потом встречи в пути и только затем прибытия.
func _move_fleets(dt: float) -> void:
	for fleet: FleetState in fleets:
		var before := fleet.progress
		var from := star_by_id(fleet.path[fleet.leg])
		var to := star_by_id(fleet.path[fleet.leg + 1])
		fleet.progress += Balance.FLEET_SPEED * Balance.lane_speed_mult(from, to) * dt
		Anomaly.pass_fleet(anomalies, fleet, from, to, before, fleet.progress, elapsed)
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
			var after := star_by_id(fleet.path[fleet.leg + 1])
			# остаток шага пройден уже со скоростью нового ребра
			fleet.progress = (fleet.progress - _leg_length(from, via)) \
					* Balance.lane_speed_mult(via, after) / Balance.lane_speed_mult(from, via)
			Anomaly.pass_fleet(anomalies, fleet, via, after, 0.0, fleet.progress, elapsed)
			moved = true
	# копия: обработчики сигналов могут запускать новые флоты во время обхода
	for fleet: FleetState in fleets.duplicate():
		var from := star_by_id(fleet.path[fleet.leg])
		var next := star_by_id(fleet.path[fleet.leg + 1])
		# звезда могла стать своей только что, от прибытия соседа: транзит будет в следующем тике
		if fleet.progress < _leg_length(from, next) or _can_transit(fleet):
			continue
		fleets.erase(fleet)
		# партнёра захватили, пока флот входил в варп: атаковать через варп нельзя, флот остаётся
		if graph.warps.get(from.id, -1) == next.id and not friendly(next.owner, fleet.owner):
			next = from
		var old_owner := next.owner
		Battle.arrive(next, fleet.owner, fleet.count, are_allies(next.owner, fleet.owner))
		if next.owner != old_owner:
			star_captured.emit(next.id, old_owner, next.owner)


## Долетел до звезды, за которой есть ещё ребро. Транзит только через свою или союзную звезду;
## чужая (в том числе захваченная в пути) — бой. Перед ребром, закрытым блокиратором, и перед
## варпом в чужой телепорт флот дальше не идёт и вливается в гарнизон (у союзника — в его).
func _can_transit(fleet: FleetState) -> bool:
	if fleet.leg + 2 >= fleet.path.size():
		return false
	var from := star_by_id(fleet.path[fleet.leg])
	var next := star_by_id(fleet.path[fleet.leg + 1])
	if not friendly(next.owner, fleet.owner) or fleet.progress < _leg_length(from, next):
		return false
	var after := star_by_id(fleet.path[fleet.leg + 2])
	if graph.warps.get(next.id, -1) == after.id:
		return friendly(after.owner, fleet.owner)
	return lane_open(next.id, after.id)


## Длина участка пути; варп между телепортами пары — 0.
func _leg_length(a: StarState, b: StarState) -> float:
	return 0.0 if graph.warps.get(a.id, -1) == b.id else a.pos.distance_to(b.pos)


## graph.warps по звёздам — после загрузки уровня и снимка.
func _link_warps() -> void:
	graph.warps.clear()
	for star: StarState in stars:
		var other := star_by_id(star.pair)
		if star.kind == StarState.Kind.TELEPORT and other != null and other != star \
				and other.kind == StarState.Kind.TELEPORT and other.pair == star.id:
			graph.warps[star.id] = other.id


## Импульс бьёт всех: гарнизон пульсара и флоты на его рёбрах не дальше PULSAR_RADIUS.
## Потеря флотов считается от суммы кораблей владельца под импульсом: дробление на мелкие флоты не спасает.
func _pulse(star: StarState) -> void:
	star.ships -= floorf(star.ships * Balance.PULSAR_LOSS)
	var hit: Dictionary = {}  # владелец -> Array его флотов под импульсом
	for fleet: FleetState in fleets:
		var a := star_by_id(fleet.path[fleet.leg])
		var b := star_by_id(fleet.path[fleet.leg + 1])
		var length := _leg_length(a, b)
		if (a != star and b != star) or length <= 0.0:
			continue
		var at := a.pos.lerp(b.pos, clampf(fleet.progress / length, 0.0, 1.0))
		if at.distance_to(star.pos) > Balance.PULSAR_RADIUS:
			continue
		if not hit.has(fleet.owner):
			hit[fleet.owner] = []
		(hit[fleet.owner] as Array).append(fleet)
	for owner: int in hit:
		var list: Array = hit[owner]
		var total := 0
		for fleet: FleetState in list:
			total += fleet.count
		# по одному кораблю с самого крупного флота, при равенстве — с меньшим id
		# ponytail: O(потери * флоты) раз в период; сортировка по уровням — если импульс станет заметен в профиле
		for i: int in floori(total * Balance.PULSAR_LOSS):
			var biggest: FleetState = list[0]
			for fleet: FleetState in list:
				if fleet.count > biggest.count or (fleet.count == biggest.count and fleet.id < biggest.id):
					biggest = fleet
			biggest.count -= 1
		for fleet: FleetState in list:
			if fleet.count <= 0:
				fleets.erase(fleet)
	recent_pulses.append({"star": star.id, "at": elapsed})


## Встречные флоты противников на одном ребре бьются 1:1; щиты в пути не действуют.
func _clash() -> void:
	var by_lane: Dictionary = {}  # Vector2i(a < b) -> Array флотов на ребре
	for fleet: FleetState in fleets:
		var a := fleet.path[fleet.leg]
		var b := fleet.path[fleet.leg + 1]
		if graph.warps.get(a, -1) == b:
			continue  # варп мгновенный: встретиться в нём нельзя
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
				if excess >= 0.0 and not friendly(one.owner, two.owner) and one.path[one.leg] != two.path[two.leg]:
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
