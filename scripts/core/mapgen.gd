class_name MapGen
## Генератор карт (дизайн §6): Poisson-disk -> Relative Neighborhood Graph + часть рёбер Delaunay
## -> кластеры на больших картах -> максимально удалённые старты -> выравнивание размеров звёзд -> гарнизоны нейтралов.
## С командами (Params.teams) старты союзников соседствуют, команды разведены по сторонам, а честность
## меряется между командами суммарно: при равных командах ценность стартовых зон поровну, при неравных
## большая команда получает Balance.TEAM_SHARE_LARGER суммы, меньшая — остальное (на игрока — богаче).
## Один и тот же Params даёт один и тот же уровень.

enum Specials { NONE, FEW, MANY }

const SIZE_TITLES: Array[String] = ["Малая", "Средняя", "Большая", "Огромная"]
const SIZES: Array[Vector2i] = [Vector2i(1600, 900), Vector2i(1920, 1080), Vector2i(2560, 1440), Vector2i(4096, 2304)]
const SPECIAL_TITLES: Array[String] = ["Нет", "Мало", "Много"]
const SPECIAL_SHARE: Array[float] = [0.0, 0.1, 0.2]  # доля особых звёзд по Specials
const SPECIAL_MIN_STEPS := 2  # особая звезда не ближе стольких рёбер от любого старта
# Вес производства звезды в оценке честности, по StarState.Kind: обычная, пульсар, телепорт, ловушка, блокиратор
const KIND_WEIGHTS: Array[float] = [1.0, 0.5, 1.5, 0.75, 0.75]
const MIN_DISTANCE := 140.0
const MARGIN := 90          # отступ звёзд от края карты, px
const AREA_PER_STAR := 36000.0  # px² поля на звезду, при котором Poisson-disk ставит все
const START_TRIES := 32     # из скольких крайних звёзд пробуем начинать расстановку стартов
# Доли в ряду «путь до ближайшего входа кластера», на которых пробуются пояса стартов
const START_RINGS: Array[float] = [0.5, 0.6, 0.7, 0.8, 0.9, 1.0]
const CLUSTER_RING := 0.2   # радиус круга центров кластеров в долях меньшей стороны карты
const CLUSTER_TRIES := 20   # попыток найти место одному кластеру
const EDGE_CLEARANCE := 50.0  # добавочное ребро не проходит ближе этого к посторонней звезде
const FAIRNESS_TARGET := 0.1
const MAX_ATTEMPTS := 50
const START_SIZE := StarState.Size.L
const START_SHIPS := 30.0
const GARRISON_BASE := 5
const GARRISON_PER_STEP := 4
const GARRISON_MAX := 40
const SIZE_WEIGHTS: Array[float] = [0.35, 0.35, 0.2, 0.1]  # S, M, L, XL


class Params:
	@warning_ignore("shadowed_global_identifier")
	var seed: int = 0
	var star_count: int = 20
	var player_count: int = 2
	var map_size: Vector2i = Vector2i(1920, 1080)
	var lane_density: float = 0.5  # 0 = остов RNG, 1 = почти Delaunay
	var difficulty: PlayerState.Difficulty = PlayerState.Difficulty.NORMAL
	var human_players: int = 1
	var special_stars: int = Specials.NONE
	var cluster_count: int = -1  # -1 — по числу звёзд (Balance.cluster_count)
	var teams: PackedInt32Array = PackedInt32Array()  # команда игрока i+1; пусто — без команд
	var max_attempts: int = MAX_ATTEMPTS  # сколько раскладок перебрать в поисках честной; завоевание берёт мало


## Индекс наименьшего размера из SIZES, на который помещаются star_count звёзд.
static func size_for(star_count: int) -> int:
	for i: int in SIZES.size():
		var field := SIZES[i] - Vector2i.ONE * MARGIN * 2
		if field.x * field.y >= star_count * AREA_PER_STAR:
			return i
	return SIZES.size() - 1


## Звёзд может оказаться меньше star_count, если они не помещаются на карте.
static func generate(p: MapGen.Params) -> LevelData:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.seed
	var best: LevelData = null
	var best_score := INF
	# Нечестную раскладку выбрасываем и берём следующую из того же потока случайных чисел
	for attempt: int in maxi(p.max_attempts, 1):
		var level := _attempt(p, rng)
		# Раскладка, где поместились не все особые звёзды, хуже любой полной
		var score := fairness(level)
		var normal := level.stars.filter(func(s: StarState) -> bool: return s.kind == StarState.Kind.NORMAL).size()
		if level.stars.size() - normal < roundi(level.stars.size() * SPECIAL_SHARE[p.special_stars]):
			score += 1.0
		# то же с кластерами: сколько просили, столько должно быть
		if level.clusters.size() < _wanted_clusters(p):
			score += 1.0
		if score < best_score:
			best = level
			best_score = score
		if score <= FAIRNESS_TARGET:
			break
	return best


## Относительная разница «ценности» у стартов: (макс - мин) / макс, 0..1.
## Ценность игрока (в командной партии — всей команды) — суммарное производство звёзд не дальше
## radius_steps рёбер от его звёзд, особые звёзды берутся с весом KIND_WEIGHTS; у команд разного
## размера она делится на целевую долю команды (_side_shares).
## С кластерами учитывается и разница путей от стартов до ближайшего входа: берётся худшее из двух.
static func fairness(level: LevelData, radius_steps: int = 2) -> float:
	if level.players.size() < 2:
		return 0.0
	var graph := _graph_of(level.lanes)
	var sides: Dictionary = {}  # команда или, без команд, сам игрок -> id её игроков
	for player: PlayerState in level.players:
		var key := player.team if player.team != 0 else -player.id
		if not sides.has(key):
			sides[key] = []
		(sides[key] as Array).append(player.id)
	var low := INF
	var high := 0.0
	var shares := _side_shares(sides.values().map(func(ids: Array) -> int: return ids.size()))
	for side: int in sides.size():
		var ids: Array = sides.values()[side]
		var owned: Array[int] = []
		for star: StarState in level.stars:
			if ids.has(star.owner):
				owned.append(star.id)
		var near := _hops(graph, owned)
		var value := 0.0
		for star: StarState in level.stars:
			if near.has(star.id) and near[star.id] <= radius_steps:
				value += Balance.PROD[star.size] * KIND_WEIGHTS[star.kind]
		value /= shares[side]
		low = minf(low, value)
		high = maxf(high, value)
	var spread := 1.0 if high <= 0.0 else (high - low) / high
	if level.clusters.is_empty():
		return spread

	var points := PackedVector2Array()
	var index: Dictionary = {}  # id звезды -> номер в points
	for i: int in level.stars.size():
		index[level.stars[i].id] = i
		points.append(level.stars[i].pos)
	var by_index := StarGraph.new()
	for lane: Vector2i in level.lanes:
		by_index.add_lane(index[lane.x], index[lane.y])
	var to_entry := PackedFloat64Array()
	to_entry.resize(points.size())
	to_entry.fill(INF)
	var rows: Dictionary = {}
	for cluster: Cluster in level.clusters:
		for entry: int in cluster.entry_stars():
			var row := _distances_from(index[entry], points, by_index, rows)
			for i: int in points.size():
				to_entry[i] = minf(to_entry[i], row[i])
	var near_gap := INF
	var far_gap := 0.0
	for ids: Array in sides.values():
		var own := INF
		for i: int in level.stars.size():
			if ids.has(level.stars[i].owner):
				own = minf(own, to_entry[i])
		near_gap = minf(near_gap, own)
		far_gap = maxf(far_gap, own)
	if far_gap > 0.0:
		spread = maxf(spread, (far_gap - near_gap) / far_gap)
	return spread


static func _wanted_clusters(p: MapGen.Params) -> int:
	var count := clampi(p.star_count, 0, Balance.MAX_STARS)
	var wanted := Balance.cluster_count(count) if p.cluster_count < 0 else mini(p.cluster_count, Balance.CLUSTER_MAX)
	# вне кластеров должно остаться не меньше половины звёзд
	return mini(wanted, count / (2 * Balance.CLUSTER_SIZE_MIN))


static func _attempt(p: MapGen.Params, rng: RandomNumberGenerator) -> LevelData:
	var player_count := clampi(p.player_count, 2, Balance.MAX_PLAYERS)
	var level := LevelData.new()
	level.id = "random_%d" % p.seed
	level.name = "Случайная карта %d" % p.seed
	level.seed = p.seed
	level.size = p.map_size

	var points := _scatter(clampi(p.star_count, player_count, Balance.MAX_STARS), p.map_size, rng)
	level.lanes = _lanes(points, p.lane_density, rng)
	for i: int in points.size():
		var star := StarState.new()
		star.id = i
		star.pos = points[i]
		star.size = rng.rand_weighted(PackedFloat32Array(SIZE_WEIGHTS)) as StarState.Size
		level.stars.append(star)

	_place_clusters(level, points, _wanted_clusters(p), rng)
	var graph := _graph_of(level.lanes)
	var rows: Dictionary = {}  # id звезды -> расстояния по путям от неё; считаются по требованию
	var starts := _starts(level, points, graph, rows, mini(player_count, points.size()))
	var teamed := p.teams.size() == player_count and starts.size() == player_count
	if teamed:
		starts = _team_starts(points, starts, p.teams)
	for i: int in player_count:
		var player := PlayerState.new()
		player.id = i + 1
		player.color = Color(PlayerState.DEFAULT_COLORS[i])
		player.is_ai = i >= p.human_players
		if teamed:
			player.team = p.teams[i]
		player.difficulty = p.difficulty
		if player.is_ai and p.difficulty == PlayerState.Difficulty.HARD:
			player.prod_bonus = 1.1
		level.players.append(player)
		if i < starts.size():
			var start := level.stars[starts[i]]
			start.owner = player.id
			start.size = START_SIZE
			start.ships = START_SHIPS

	var steps := _hops(graph, starts)
	_place_specials(level, graph, steps, rows, starts, roundi(points.size() * SPECIAL_SHARE[p.special_stars]), rng)
	var groups: Dictionary = {}  # сторона -> её старты
	for i: int in starts.size():
		var key := p.teams[i] if teamed else -i - 1
		if not groups.has(key):
			groups[key] = []
		(groups[key] as Array).append(starts[i])
	_balance_sizes(level, graph, groups.values())

	for star: StarState in level.stars:
		if star.owner == 0:
			star.ships = float(mini(GARRISON_BASE + int(steps.get(star.id, 0)) * GARRISON_PER_STEP, GARRISON_MAX))
	return level


## Poisson-disk методом отбрасывания; координаты целые, чтобы JSON был ровным.
static func _scatter(count: int, map_size: Vector2i, rng: RandomNumberGenerator) -> PackedVector2Array:
	var points := PackedVector2Array()
	for i: int in count * 200:
		if points.size() >= count:
			break
		var candidate := Vector2(
			rng.randi_range(MARGIN, maxi(MARGIN, map_size.x - MARGIN)),
			rng.randi_range(MARGIN, maxi(MARGIN, map_size.y - MARGIN)))
		var free := true
		for point: Vector2 in points:
			if point.distance_to(candidate) < MIN_DISTANCE:
				free = false
				break
		if free:
			points.append(candidate)
	return points


## Остов — Relative Neighborhood Graph (связен всегда), сверху доля рёбер Delaunay по density.
## RNG — подграф триангуляции Delaunay, поэтому перебираются только её рёбра.
static func _lanes(points: PackedVector2Array, density: float, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var n := points.size()
	var triangles := Geometry2D.triangulate_delaunay(points)
	var seen: Dictionary = {}  # рёбра Delaunay в порядке обхода треугольников
	for i: int in range(0, triangles.size(), 3):
		for k: int in 3:
			var u := triangles[i + k]
			var v := triangles[i + (k + 1) % 3]
			seen[Vector2i(mini(u, v), maxi(u, v))] = true
	if seen.is_empty():  # две звезды или все на одной прямой: триангуляции нет
		for a: int in n:
			for b: int in range(a + 1, n):
				seen[Vector2i(a, b)] = true

	var lanes: Array[Vector2i] = []
	var extra: Array[Vector2i] = []
	for lane: Vector2i in seen:
		var from := points[lane.x]
		var to := points[lane.y]
		var length := from.distance_squared_to(to)
		var blocked := false
		for c: int in n:
			if c != lane.x and c != lane.y and maxf(from.distance_squared_to(points[c]), to.distance_squared_to(points[c])) < length:
				blocked = true
				break
		if blocked:
			extra.append(lane)
		else:
			lanes.append(lane)

	for lane: Vector2i in extra:
		var clear := true
		for c: int in n:
			if c != lane.x and c != lane.y and points[c].distance_to(
					Geometry2D.get_closest_point_to_segment(points[c], points[lane.x], points[lane.y])) < EDGE_CLEARANCE:
				clear = false
				break
		if clear and rng.randf() < density:
			lanes.append(lane)
	lanes.sort()
	return lanes


## Расстояния по путям (px) от source до всех звёзд; готовые строки берутся из rows.
## Очередь с повторной релаксацией: на разреженном графе это единицы проходов на звезду.
static func _distances_from(source: int, points: PackedVector2Array, graph: StarGraph, rows: Dictionary) -> PackedFloat64Array:
	if rows.has(source):
		return rows[source]
	var row := PackedFloat64Array()
	row.resize(points.size())
	row.fill(INF)
	row[source] = 0.0
	var queue: Array[int] = [source]
	var queued: Dictionary = {source: true}
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		queued.erase(current)
		for next: int in graph.neighbors(current):
			var length := row[current] + points[current].distance_to(points[next])
			if length < row[next]:
				row[next] = length
				if not queued.has(next):
					queued[next] = true
					queue.append(next)
	rows[source] = row
	return row


## Старты. Без кластеров — самые удалённые друг от друга. С кластерами — не внутри и не у входа
## и на равном (в пределах FAIRNESS_TARGET) пути до ближайшего входа: перебираются несколько
## таких «поясов» и берётся тот, где старты дальше всего друг от друга.
static func _starts(level: LevelData, points: PackedVector2Array, graph: StarGraph, rows: Dictionary,
		count: int) -> Array[int]:
	var every: Array = range(points.size())
	if level.clusters.is_empty():
		return _pick_starts(points, graph, rows, level.size, count, every)[0]

	var taken: Dictionary = {}  # звёзды кластеров и их соседи
	var to_entry := PackedFloat64Array()
	to_entry.resize(points.size())
	to_entry.fill(INF)
	for cluster: Cluster in level.clusters:
		for id: int in cluster.stars:
			taken[id] = true
			for next: int in graph.neighbors(id):
				taken[next] = true
		for entry: int in cluster.entry_stars():
			var row := _distances_from(entry, points, graph, rows)
			for i: int in points.size():
				to_entry[i] = minf(to_entry[i], row[i])
	var free: Array = every.filter(func(id: int) -> bool: return not taken.has(id))
	var reach: Array = free.map(func(id: int) -> float: return to_entry[id])
	reach.sort()
	var best: Array[int] = []
	var best_gap := -1.0
	for share: float in START_RINGS:
		var far: float = reach[int(share * (reach.size() - 1))]
		var ring: Array = free.filter(func(id: int) -> bool:
			return to_entry[id] <= far and to_entry[id] >= far * (1.0 - FAIRNESS_TARGET))
		if ring.size() < count:
			continue
		var found := _pick_starts(points, graph, rows, level.size, count, ring)
		if found[1] > best_gap:
			best = found[0]
			best_gap = found[1]
	if best.is_empty():
		best = _pick_starts(points, graph, rows, level.size, count, free)[0]
	return best


## [count звёзд из pool с наибольшим минимальным расстоянием по путям между любыми двумя, это расстояние].
## Первой пробуется каждая из START_TRIES самых дальних от центра карты: старты тяготеют к краям.
static func _pick_starts(points: PackedVector2Array, graph: StarGraph, rows: Dictionary, map_size: Vector2i,
		count: int, pool: Array) -> Array:
	var center := Vector2(map_size) / 2.0
	var firsts: Array = pool.duplicate()
	if pool.size() > START_TRIES:
		firsts.sort_custom(func(a: int, b: int) -> bool:
			return points[a].distance_squared_to(center) > points[b].distance_squared_to(center))
		firsts = firsts.slice(0, START_TRIES)
		firsts.sort()
	var best: Array[int] = []
	var best_gap := -1.0
	for first: int in firsts:
		var chosen: Array[int] = [first]
		var gap := INF
		# расстояние каждой звезды до ближайшего из уже выбранных стартов
		var nearest := _distances_from(first, points, graph, rows).duplicate()
		while chosen.size() < count:
			var next := -1
			var next_gap := -1.0
			for candidate: int in pool:
				if nearest[candidate] > next_gap and not chosen.has(candidate):
					next = candidate
					next_gap = nearest[candidate]
			chosen.append(next)
			gap = minf(gap, next_gap)
			if gap <= best_gap:
				break  # этот набор уже не лучше найденного
			var row := _distances_from(next, points, graph, rows)
			for i: int in points.size():
				nearest[i] = minf(nearest[i], row[i])
		if chosen.size() == count and gap > best_gap:
			best = chosen
			best_gap = gap
	return [best, best_gap]


## Раздаёт найденные старты игрокам так, чтобы союзники стояли кучнее всего (тогда команды
## оказываются по разные стороны): перебор всех разбиений, их не больше 2^MAX_PLAYERS.
static func _team_starts(points: PackedVector2Array, starts: Array[int], teams: PackedInt32Array) -> Array[int]:
	var count := starts.size()
	var size := Array(teams).count(1)
	var best_mask := 0
	var best := INF
	for mask: int in 1 << count:
		var inside := 0
		for i: int in count:
			inside += (mask >> i) & 1
		if inside != size:
			continue
		# разброс внутри команд: средняя пара каждой, чтобы большая команда не перевешивала
		var spread := 0.0
		for side: int in 2:
			var total := 0.0
			var pairs := 0
			for i: int in count:
				for j: int in range(i + 1, count):
					if ((mask >> i) & 1) == side and ((mask >> j) & 1) == side:
						total += points[starts[i]].distance_to(points[starts[j]])
						pairs += 1
			spread += total / maxi(pairs, 1)
		if spread < best:
			best = spread
			best_mask = mask
	var first: Array[int] = []
	var second: Array[int] = []
	for i: int in count:
		if (best_mask >> i) & 1:
			first.append(starts[i])
		else:
			second.append(starts[i])
	var result: Array[int] = []
	for team: int in teams:
		result.append(first.pop_back() if team == 1 else second.pop_back())
	return result


## Превращает count компактных групп точек в кластеры: внутри — плотные рёбра, наружу — 1–2 ребра,
## остальная карта остаётся связной. Не получилось — кластеров меньше.
static func _place_clusters(level: LevelData, points: PackedVector2Array, count: int, rng: RandomNumberGenerator) -> void:
	if count <= 0:
		return
	var n := points.size()
	var middle := Vector2(level.size) / 2.0
	var turn := rng.randf() * TAU
	var spread := 0.0 if count == 1 else minf(level.size.x, level.size.y) * CLUSTER_RING
	var used: Dictionary = {}  # id звезды -> уже в кластере
	for number: int in count:
		for attempt: int in CLUSTER_TRIES:
			# цели — по кругу около центра: так кластеры примерно равноудалены от краёв, где старты
			var angle := turn + TAU * number / count
			var stretch := Vector2(float(level.size.x) / level.size.y, 1.0)
			var target := middle + Vector2.from_angle(angle) * spread * stretch \
					+ Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) * MIN_DISTANCE * (attempt / 4.0)
			var order: Array = range(n)
			order = order.filter(func(id: int) -> bool: return not used.has(id))
			order.sort_custom(func(a: int, b: int) -> bool:
				return points[a].distance_squared_to(target) < points[b].distance_squared_to(target))
			if order.is_empty():
				break
			var seed_point: Vector2 = points[order[0]]
			order.sort_custom(func(a: int, b: int) -> bool:
				return points[a].distance_squared_to(seed_point) < points[b].distance_squared_to(seed_point))
			var size := rng.randi_range(Balance.CLUSTER_SIZE_MIN, Balance.CLUSTER_SIZE_MAX)
			if order.size() < size:
				break
			var inside := PackedInt32Array(order.slice(0, size))
			inside.sort()
			var cluster := _carve_cluster(level, points, inside, used, rng)
			if cluster != null:
				cluster.id = level.clusters.size()
				level.clusters.append(cluster)
				for id: int in inside:
					used[id] = true
				break


## Перестраивает level.lanes вокруг группы inside; null и без изменений, если так не выходит.
static func _carve_cluster(level: LevelData, points: PackedVector2Array, inside: PackedInt32Array,
		used: Dictionary, rng: RandomNumberGenerator) -> Cluster:
	# вход в соседний кластер или кластер впритык не годится
	for lane: Vector2i in level.lanes:
		if (inside.has(lane.x) and used.has(lane.y)) or (inside.has(lane.y) and used.has(lane.x)):
			return null
	var outward := Cluster.boundary(inside, level.lanes)
	if outward.is_empty():
		return null
	outward.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return points[a.x].distance_squared_to(points[a.y]) < points[b.x].distance_squared_to(points[b.y]))
	var entries: Array[Vector2i] = [outward[0]]
	if rng.randf() < 0.5:
		# второй вход — с другой стороны: самый дальний от первого, из другой звезды кластера
		var first_inner := outward[0].x if inside.has(outward[0].x) else outward[0].y
		var best := Vector2i(-1, -1)
		var best_gap := 0.0
		for lane: Vector2i in outward:
			var gap := points[lane.x].lerp(points[lane.y], 0.5).distance_to(
					points[outward[0].x].lerp(points[outward[0].y], 0.5))
			if lane.x != first_inner and lane.y != first_inner and gap > best_gap:
				best = lane
				best_gap = gap
		if best.x != -1:
			entries.append(best)

	# чужое ребро, проходящее сквозь кластер, выглядело бы лишним входом
	var through := func(lane: Vector2i) -> bool:
		for id: int in inside:
			if points[id].distance_to(Geometry2D.get_closest_point_to_segment(
					points[id], points[lane.x], points[lane.y])) < EDGE_CLEARANCE:
				return true
		return false
	var lanes: Array[Vector2i] = []
	for lane: Vector2i in level.lanes:
		var ends := int(inside.has(lane.x)) + int(inside.has(lane.y))
		if (ends == 0 and not through.call(lane)) or (ends == 1 and entries.has(lane)):
			lanes.append(lane)

	# внутри — все рёбра триангуляции самой группы: плотные связи, остов связен всегда
	var local := PackedVector2Array()
	for id: int in inside:
		local.append(points[id])
	var dense: Array[Vector2i] = _lanes(local, 1.0, rng)
	for lane: Vector2i in dense:
		lanes.append(Vector2i(inside[lane.x], inside[lane.y]))

	# остальную карту, разорванную удалёнными рёбрами, сшиваем кратчайшими рёбрами мимо кластеров
	var outside := PackedInt32Array()
	var around := PackedVector2Array()
	for id: int in points.size():
		if not inside.has(id) and not used.has(id):
			outside.append(id)
			around.append(points[id])
	var group: Dictionary = {}  # id -> номер связной части (объединение множеств)
	for id: int in outside:
		group[id] = id
	var find := func(id: int) -> int:
		while group[id] != id:
			group[id] = group[group[id]]
			id = group[id]
		return id
	for lane: Vector2i in lanes:
		if group.has(lane.x) and group.has(lane.y):
			group[find.call(lane.x)] = find.call(lane.y)
	var triangles := Geometry2D.triangulate_delaunay(around)
	var bridges: Array[Vector2i] = []
	for i: int in range(0, triangles.size(), 3):
		for k: int in 3:
			var u := outside[triangles[i + k]]
			var v := outside[triangles[i + (k + 1) % 3]]
			bridges.append(Vector2i(mini(u, v), maxi(u, v)))
	bridges.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return points[a.x].distance_squared_to(points[a.y]) < points[b.x].distance_squared_to(points[b.y]))
	var parts := {}
	for id: int in outside:
		parts[find.call(id)] = true
	var left := parts.size()
	for lane: Vector2i in bridges:
		if left <= 1:
			break
		if find.call(lane.x) == find.call(lane.y) or through.call(lane):
			continue
		var blocked := false
		for other: Cluster in level.clusters:
			for id: int in other.stars:
				if points[id].distance_to(Geometry2D.get_closest_point_to_segment(
						points[id], points[lane.x], points[lane.y])) < EDGE_CLEARANCE:
					blocked = true
		if blocked:
			continue
		group[find.call(lane.x)] = find.call(lane.y)
		lanes.append(lane)
		left -= 1
	if left > 1:
		return null
	# прежние кластеры должны остаться связаны с картой своими входами
	for other: Cluster in level.clusters:
		for lane: Vector2i in other.entries:
			if not lanes.has(lane):
				return null

	lanes.sort()
	level.lanes = lanes
	var cluster := Cluster.new()
	cluster.stars = inside
	cluster.entries = Cluster.boundary(inside, lanes)
	return cluster


## Делает до count нейтралов особыми. Телепорты — одной парой: концы тяготеют к разным стартам
## самой удалённой по пути пары и не соединены обычным ребром. При count == 0 rng не тратится.
static func _place_specials(level: LevelData, graph: StarGraph, steps: Dictionary, rows: Dictionary,
		starts: Array[int], count: int, rng: RandomNumberGenerator) -> void:
	if count <= 0:
		return
	var free: Array[int] = []
	var clustered: Dictionary = {}  # в кластерах особых звёзд нет: телепорт увёл бы в обход входов
	for cluster: Cluster in level.clusters:
		for id: int in cluster.stars:
			clustered[id] = true
	for star: StarState in level.stars:
		if int(steps.get(star.id, 0)) >= SPECIAL_MIN_STEPS and not clustered.has(star.id):
			free.insert(rng.randi_range(0, free.size()), star.id)  # перемешивание своим rng

	var points := PackedVector2Array(level.stars.map(func(s: StarState) -> Vector2: return s.pos))
	var first := starts[0]
	var second := starts[0]
	var widest := 0.0
	for a: int in starts:
		var row := _distances_from(a, points, graph, rows)
		for b: int in starts:
			if row[b] > widest:
				widest = row[b]
				first = a
				second = b
	var from_first := _distances_from(first, points, graph, rows)
	var from_second := _distances_from(second, points, graph, rows)

	var kinds: Array[StarState.Kind] = [StarState.Kind.PULSAR, StarState.Kind.TRAP, StarState.Kind.BLOCKER, StarState.Kind.TELEPORT]
	var left := count
	while left > 0 and not free.is_empty():
		if left < 2:
			kinds.erase(StarState.Kind.TELEPORT)
		var kind := kinds[rng.randi_range(0, kinds.size() - 1)]
		if kind == StarState.Kind.TELEPORT:
			kinds.erase(kind)  # пара одна на карту; не нашлась — берём другие типы
			var ends: Array[int] = []
			for a: int in free:
				if from_first[a] >= from_second[a]:
					continue
				for b: int in free:
					if from_second[b] < from_first[b] and not graph.has_lane(a, b):
						ends = [a, b]
						break
				if not ends.is_empty():
					break
			if ends.is_empty():
				continue
			for i: int in 2:
				level.stars[ends[i]].kind = kind
				level.stars[ends[i]].pair = ends[1 - i]
				free.erase(ends[i])
			left -= 2
			continue
		var star := level.stars[free.pop_back()]
		star.kind = kind
		if kind == StarState.Kind.PULSAR:
			star.phase = snappedf(rng.randf() * Balance.PULSAR_PERIOD, 0.1)
		elif kind == StarState.Kind.BLOCKER:
			star.phase = snappedf(rng.randf() * (Balance.BLOCKER_OPEN + Balance.BLOCKER_CLOSED), 0.1)
		left -= 1


## Подтягивает самую бедную сторону к самой богатой, меняя размеры нейтралов, не общих для них.
## groups — старты каждой стороны (без команд — по одному). Ценность зоны делится на долю стороны.
static func _balance_sizes(level: LevelData, graph: StarGraph, groups: Array) -> void:
	var shares := _side_shares(groups.map(func(group: Array) -> int: return group.size()))
	var zones: Array[Dictionary] = []
	for group: Array in groups:
		var sources: Array[int] = []
		sources.assign(group)
		var hops := _hops(graph, sources)
		var zone: Dictionary = {}
		for id: int in hops:
			if hops[id] <= 2:
				zone[id] = true
		zones.append(zone)

	for iteration: int in level.stars.size() * 3:
		var values := PackedFloat64Array()
		for side: int in zones.size():
			var value := 0.0
			for id: int in zones[side]:
				value += Balance.PROD[level.stars[id].size] * KIND_WEIGHTS[level.stars[id].kind]
			values.append(value / shares[side])
		var poor := 0
		var rich := 0
		for i: int in values.size():
			if values[i] < values[poor]:
				poor = i
			if values[i] > values[rich]:
				rich = i
		if values[rich] - values[poor] <= values[rich] * FAIRNESS_TARGET:
			return
		var changed := false
		for id: int in zones[poor]:
			var star := level.stars[id]
			if star.owner == 0 and not zones[rich].has(id) and star.size < StarState.Size.XL:
				star.size = (star.size + 1) as StarState.Size
				changed = true
				break
		if changed:
			continue
		for id: int in zones[rich]:
			var star := level.stars[id]
			if star.owner == 0 and not zones[poor].has(id) and star.size > StarState.Size.S:
				star.size = (star.size - 1) as StarState.Size
				changed = true
				break
		if not changed:
			return


## Целевая доля каждой стороны по числу её игроков. Стороны разного размера (только команды, их не
## больше двух): большая — Balance.TEAM_SHARE_LARGER, меньшая — остальное. Равные — 1.0: деление ничего
## не меняет, и генерация прежняя бит в бит.
static func _side_shares(sizes: Array) -> PackedFloat64Array:
	var shares := PackedFloat64Array()
	var most: int = sizes.max()
	for size: int in sizes:
		if sizes.min() == most:
			shares.append(1.0)
		else:
			shares.append(Balance.TEAM_SHARE_LARGER if size == most else 1.0 - Balance.TEAM_SHARE_LARGER)
	return shares


static func _graph_of(lanes: Array[Vector2i]) -> StarGraph:
	var graph := StarGraph.new()
	for lane: Vector2i in lanes:
		graph.add_lane(lane.x, lane.y)
	return graph


## Поиск в ширину сразу от всех sources: id -> число рёбер до ближайшего из них.
static func _hops(graph: StarGraph, sources: Array[int]) -> Dictionary:
	var steps: Dictionary = {}
	var queue: Array[int] = []
	for id: int in sources:
		steps[id] = 0
		queue.append(id)
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for next: int in graph.neighbors(current):
			if not steps.has(next):
				steps[next] = int(steps[current]) + 1
				queue.append(next)
	return steps
