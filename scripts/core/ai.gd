class_name AI extends RefCounted
## Утилитарный ИИ одного игрока (mydocs/tasks.md §B.4 с поправкой на граф маршрутов).
## Особые звёзды (дизайн special-stars, §«ИИ»): с пульсара уходит перед импульсом, телепорт-пару
## ценит выше, закрытый блокиратор пережидает; ловушки и варп учтены во времени пути.
## Кластеры: чем ближе к полному владению, тем ценнее его звёзды; на входах своего держит гарнизон.
## Команды: союзников не атакует, летает через их звёзды, подкрепляет их атакуемый фронт.
## Раз в тик: атака лучшей достижимой цели -> (Hard) атака с двух звёзд -> апгрейды ->
## подкрепление фронта из тыла. Состояние партии не меняет, кроме prod_bonus у Hard.

## tick — с игрового времени, margin — запас над защитой, reserve — доля лимита звезды.
const PARAMS := {
	PlayerState.Difficulty.EASY: {"tick": 2.0, "margin": 0.4, "reserve": 0.3, "upgrades": false, "sees_fleets": false, "pairs": false},
	PlayerState.Difficulty.NORMAL: {"tick": 1.0, "margin": 0.2, "reserve": 0.15, "upgrades": true, "sees_fleets": true, "pairs": false},
	PlayerState.Difficulty.HARD: {"tick": 0.5, "margin": 0.1, "reserve": 0.1, "upgrades": true, "sees_fleets": true, "pairs": true},
}
const HARD_PROD_BONUS := 1.1
const LEADER_MULT := 1.5
const MIN_REINFORCE := 5  # меньше не гоняем: мелкие флоты только засоряют карту
const JITTER := 0.1  # разброс оценки целей, чтобы одинаковые боты играли по-разному
const TELEPORT_VALUE := 1.5  # телепорт, второй конец которого свой или рядом
const CLUSTER_VALUE := 2.0  # прибавка к ценности звезды кластера, умножается на квадрат своей доли
const CLUSTER_GUARD := 0.4  # доля лимита, гарнизон на входе своего кластера
## Столько самых полных звёзд за тик ищут цель (и столько же тыловых шлют подкрепление).
# ponytail: на картах в сотни звёзд остальные ждут следующих тиков; иначе тик занимает сотни мс
const MAX_SOURCES := 24

var player_id: int
var difficulty: PlayerState.Difficulty
var aggression: float
var params: Dictionary
var rng := RandomNumberGenerator.new()
var timer: float


@warning_ignore("shadowed_global_identifier")
func _init(player: int, level: PlayerState.Difficulty, aggro: float, seed: int) -> void:
	player_id = player
	difficulty = level
	aggression = aggro
	params = PARAMS[level]
	rng.seed = seed
	timer = rng.randf() * float(params["tick"])  # боты не думают в один кадр


## dt — игровое время. Команды надо применять по порядку: они рассчитаны друг за другом.
func think(sim: Sim, dt: float) -> Array[Dictionary]:
	var commands: Array[Dictionary] = []
	var bonuses: Dictionary = {}
	for player: PlayerState in sim.players:
		if player.id == player_id and difficulty == PlayerState.Difficulty.HARD:
			player.prod_bonus = HARD_PROD_BONUS
		bonuses[player.id] = player.prod_bonus
	var tick: float = params["tick"]
	timer += dt
	if timer < tick or sim.is_over:
		return commands
	timer = fmod(timer, tick)
	# с до импульса, когда излишек уводят с пульсара: выйти из радиуса даже по ребру ловушки плюс тик раздумий
	var escape := Balance.PULSAR_RADIUS / (Balance.FLEET_SPEED * Balance.TRAP_SPEED_MULT) + tick

	var by_id: Dictionary = {}
	var strength: Dictionary = {}  # id врага -> корабли на звёздах
	for star: StarState in sim.stars:
		by_id[star.id] = star
		if star.owner != 0 and not sim.friendly(star.owner, player_id):
			strength[star.owner] = float(strength.get(star.owner, 0.0)) + star.ships
	var leader := 0
	for id: int in strength:
		if leader == 0 or strength[id] > strength[leader]:
			leader = id

	var mine_in: Dictionary = {}  # id звезды -> мои корабли в пути (и подкрепления союзников своим)
	var enemy_in: Dictionary = {}  # к моей звезде — атака, к чужой — подкрепление владельца
	if params["sees_fleets"]:
		for fleet: FleetState in sim.fleets:
			var dst := fleet.path[fleet.path.size() - 1]
			var owner: int = (by_id[dst] as StarState).owner
			if fleet.owner == player_id:
				mine_in[dst] = int(mine_in.get(dst, 0)) + fleet.count
			elif sim.are_allies(fleet.owner, player_id):
				# чужую цель союзник берёт себе — на его удар не рассчитываем
				if sim.friendly(owner, player_id):
					mine_in[dst] = int(mine_in.get(dst, 0)) + fleet.count
			elif sim.friendly(owner, player_id) or sim.friendly(owner, fleet.owner):
				enemy_in[dst] = int(enemy_in.get(dst, 0)) + fleet.count

	var own: Array[StarState] = []
	var fronts: Array[StarState] = []
	var targets: Dictionary = {}  # нейтралы и противники рядом с моими и союзными: остальные недостижимы
	var allied_fronts: Array[StarState] = []
	var available: Dictionary = {}  # сколько кораблей звезда может отдать сверх резерва
	var ships: Dictionary = {}  # корабли звезды с учётом уже отданных команд
	var guarded: Dictionary = {}  # входы кластеров, которые держу целиком
	var wanted: Dictionary = {}  # id звезды кластера -> множитель ценности
	for cluster: Cluster in sim.clusters:
		var mine := 0
		for id: int in cluster.stars:
			if (by_id[id] as StarState).owner == player_id:
				mine += 1
		if mine == cluster.stars.size():
			for id: int in cluster.entry_stars():
				guarded[id] = true
		var share := float(mine) / cluster.stars.size()
		for id: int in cluster.stars:
			wanted[id] = 1.0 + CLUSTER_VALUE * share * share
	for star: StarState in sim.stars:
		if not sim.friendly(star.owner, player_id):
			continue
		var is_front := false
		for next: int in sim.graph.neighbors(star.id):
			if not sim.friendly((by_id[next] as StarState).owner, player_id):
				targets[next] = by_id[next]
				is_front = true
		if star.owner != player_id:
			if is_front:
				allied_fronts.append(star)
				ships[star.id] = star.ships
			continue
		own.append(star)
		if is_front:
			fronts.append(star)
		var threat := maxf(float(enemy_in.get(star.id, 0)) / Balance.shield_mult(star) - float(mine_in.get(star.id, 0)), 0.0)
		# на пульсаре запас не держим: импульс всё равно его срежет
		var reserve := 0.0 if star.kind == StarState.Kind.PULSAR else float(params["reserve"]) * Balance.cap(star)
		if guarded.has(star.id):
			reserve = maxf(reserve, CLUSTER_GUARD * Balance.cap(star))
			# неполный гарнизон пополняют из тыла, даже если снаружи пока все свои
			if star.ships < reserve and not fronts.has(star):
				fronts.append(star)
		available[star.id] = maxi(floori(star.ships - reserve - threat), 0)
		ships[star.id] = star.ships
	own.sort_custom(func(a: StarState, b: StarState) -> bool: return available[a.id] > available[b.id])

	var noise: Dictionary = {}
	for id: int in targets:
		noise[id] = 1.0 + rng.randf() * JITTER

	# пути считаются одним обходом на источник; владельцы звёзд внутри тика не меняются
	var active := own.slice(0, MAX_SOURCES)
	var reached: Dictionary = {}  # id источника -> длины путей с учётом блокираторов
	var edges: Dictionary = {}
	var ignored: Dictionary = {}  # то же без блокираторов: нужно только тем, кому закрыт путь
	var ignored_edges: Dictionary = {}

	# 1. Атака одной звездой: лучшая по ценности цель, на которую хватает кораблей
	for source: StarState in active:
		var best: StarState = null
		var best_score := 0.0
		var best_closed := false
		for id: int in targets:
			var target: StarState = targets[id]
			# сначала дешёвая оценка без времени полёта (варп бывает короче прямой), потом путь по графу
			# «уже летит достаточно» (< 1) здесь не судим: за время полёта гарнизон вырастет
			var need := _need(target, 0.0, bonuses, mine_in, enemy_in, sim)
			if need > available[source.id]:
				continue
			if not reached.has(source.id):
				reached[source.id] = sim.travel_lengths(player_id, source.id, false, edges)
			var length: float = (reached[source.id] as Dictionary).get(id, INF)
			var closed := length == INF
			if closed:
				if not ignored.has(source.id):
					ignored[source.id] = sim.travel_lengths(player_id, source.id, true, ignored_edges)
				length = (ignored[source.id] as Dictionary).get(id, INF)
			if length == INF:
				continue
			need = _need(target, length, bonuses, mine_in, enemy_in, sim)
			if need < 1 or need > available[source.id]:
				continue
			var value: float = Balance.PROD[target.size] / (target.ships * Balance.shield_mult(target) + 10.0)
			var twin: StarState = by_id.get(target.pair)
			if twin != null and (sim.friendly(twin.owner, player_id) or targets.has(twin.id)):
				value *= TELEPORT_VALUE
			value *= float(wanted.get(id, 1.0))
			var score: float = value / (length + 100.0) * float(noise[id])
			if target.owner != 0:
				score *= 0.5 + aggression
				if target.owner == leader:
					score *= LEADER_MULT
			if score > best_score:
				best = target
				best_score = score
				best_closed = closed
		if best == null:
			continue
		if not best_closed:
			_send(commands, source.id, best.id, available[source.id], ships, available, mine_in)
		elif Balance.pulsar_time_to_pulse(source, sim.elapsed) >= escape:
			# лучшая цель за закрытым блокиратором: копим и ждём, а не размениваемся на другую
			# ponytail: три и более блокиратора подряд могут не открываться одновременно никогда;
			# понадобится срок ожидания, если такие карты появятся
			available[source.id] = 0

	# 2. Цель, непосильную одной звезде, берут вместе: у Hard — две самые сильные,
	# у всех — полные звёзды (они не производят, и без общего удара партия замирает)
	for id: int in targets:
		var target: StarState = targets[id]
		var reach: Array[int] = []  # по убыванию запаса
		var full: Array[int] = []
		var lengths: Dictionary = {}
		for source: StarState in active:
			if available[source.id] < 1:
				continue
			if not reached.has(source.id):
				reached[source.id] = sim.travel_lengths(player_id, source.id, false, edges)
			var length: float = (reached[source.id] as Dictionary).get(id, INF)
			if length == INF:
				continue
			reach.append(source.id)
			lengths[source.id] = length
			if source.ships >= Balance.cap(source):
				full.append(source.id)
		var squads: Array[Array] = [full]
		if params["pairs"]:
			squads.push_front(reach.slice(0, 2))
		for squad: Array in squads:
			if squad.size() < 2:
				continue
			var total := 0
			var longest := 0.0
			for source_id: int in squad:
				total += int(available[source_id])
				longest = maxf(longest, lengths[source_id])
			var need := _need(target, longest, bonuses, mine_in, enemy_in, sim)
			if need >= 1 and need <= total:
				for source_id: int in squad:
					_send(commands, source_id, id, available[source_id], ships, available, mine_in)
				break

	# 3. Апгрейды: тыл — производство, фронт под угрозой — щит
	if params["upgrades"]:
		var front_ids: Dictionary = {}
		for star: StarState in fronts:
			front_ids[star.id] = true
		for star: StarState in own:
			var kind := StarState.Upgrade.PROD
			if fronts.has(star):
				var threatened := enemy_in.has(star.id)
				for next: int in sim.graph.neighbors(star.id):
					var other: StarState = by_id[next]
					if other.owner != 0 and not sim.friendly(other.owner, player_id) and other.ships > ships[star.id]:
						threatened = true
				if not threatened:
					continue
				kind = StarState.Upgrade.SHIELD
			if star.upgrade != StarState.Upgrade.NONE and star.upgrade != kind:
				# переводим только 1-й уровень (вложенное не теряется): щит — в глубоком тылу,
				# производство — на звезде, к которой уже летят
				var deep := not front_ids.has(star.id) and not Array(sim.graph.neighbors(star.id)).any(
						func(id: int) -> bool: return front_ids.has(id))
				var wanted_here := deep if kind == StarState.Upgrade.PROD else enemy_in.has(star.id)
				if star.upgrade_level == 1 and wanted_here \
						and Balance.switch_cooldown_left(star, sim.elapsed) <= 0.0:
					commands.append({"t": "sw", "p": player_id, "s": star.id})
				continue
			var level := star.upgrade_level + 1 if star.upgrade == kind else 1
			if level >= Balance.UPGRADE_COST.size() or available[star.id] < Balance.UPGRADE_COST[level]:
				continue
			commands.append({"t": "up", "p": player_id, "s": star.id, "k": int(kind)})
			ships[star.id] -= Balance.UPGRADE_COST[level]
			available[star.id] -= Balance.UPGRADE_COST[level]

	# 4. Тыл шлёт излишек на ближний и самый слабый фронт; с пульсара перед импульсом уходят
	# куда угодно к своим. Сами пульсары подкреплений не получают.
	# Атакуемый фронт союзника — такой же адресат; без своего фронта помогают любому союзному.
	var posts := fronts.duplicate()
	for star: StarState in allied_fronts:
		if fronts.is_empty() or enemy_in.has(star.id):
			posts.append(star)
	var helpers := 0
	for source: StarState in own:
		var fleeing := Balance.pulsar_time_to_pulse(source, sim.elapsed) < escape
		if (fronts.has(source) and not fleeing) or available[source.id] < MIN_REINFORCE:
			continue
		helpers += 1
		if helpers > MAX_SOURCES and not fleeing:
			continue
		if not reached.has(source.id):
			reached[source.id] = sim.travel_lengths(player_id, source.id, false, edges)
		var around: Dictionary = reached[source.id]
		var best := -1
		var best_score := 0.0
		for place: StarState in (own if fleeing else posts):
			if place == source or place.kind == StarState.Kind.PULSAR:
				continue
			if not around.has(place.id):
				continue
			var score := 1.0 / ((float(around[place.id]) + 100.0)
					* (float(ships[place.id]) + float(mine_in.get(place.id, 0)) + 10.0))
			if score > best_score:
				best = place.id
				best_score = score
		if best != -1:
			_send(commands, source.id, best, available[source.id], ships, available, mine_in)
	return commands


## Сколько кораблей слать, чтобы взять звезду, пролетев distance px (с ловушками — эффективных);
## < 1 — уже летит достаточно.
func _need(target: StarState, distance: float, bonuses: Dictionary, mine_in: Dictionary, enemy_in: Dictionary,
		sim: Sim) -> int:
	var bonus: float = bonuses.get(target.owner, 1.0) * sim.cluster_mult(target)
	var produced := Balance.production(target, bonus) * distance / Balance.FLEET_SPEED
	var defenders := maxf(target.ships, minf(target.ships + produced, Balance.cap(target))) + float(enemy_in.get(target.id, 0))
	var wanted := floori(defenders * Balance.shield_mult(target) * (1.0 + float(params["margin"]))) + 1
	return wanted - int(mine_in.get(target.id, 0))


## pct подобран так, чтобы floori(ships * pct) в Sim дал ровно count.
func _send(commands: Array[Dictionary], src: int, dst: int, count: int, ships: Dictionary, available: Dictionary, mine_in: Dictionary) -> void:
	var pct := minf((count + 0.5) / float(ships[src]), 1.0)
	commands.append({"t": "send", "p": player_id, "src": [src], "dst": dst, "pct": pct})
	ships[src] -= count
	available[src] -= count
	mine_in[dst] = int(mine_in.get(dst, 0)) + count
