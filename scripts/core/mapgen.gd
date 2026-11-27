class_name MapGen
## Генератор карт (дизайн §6): Poisson-disk -> Relative Neighborhood Graph + часть рёбер Delaunay
## -> максимально удалённые старты -> выравнивание размеров звёзд -> гарнизоны нейтралов.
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
	for attempt: int in MAX_ATTEMPTS:
		var level := _attempt(p, rng)
		# Раскладка, где поместились не все особые звёзды, хуже любой полной
		var score := fairness(level)
		var normal := level.stars.filter(func(s: StarState) -> bool: return s.kind == StarState.Kind.NORMAL).size()
		if level.stars.size() - normal < roundi(level.stars.size() * SPECIAL_SHARE[p.special_stars]):
			score += 1.0
		if score < best_score:
			best = level
			best_score = score
		if score <= FAIRNESS_TARGET:
			break
	return best


## Относительная разница «ценности» у стартов: (макс - мин) / макс, 0..1.
## Ценность игрока — суммарное производство звёзд не дальше radius_steps рёбер от его звёзд,
## особые звёзды берутся с весом KIND_WEIGHTS.
static func fairness(level: LevelData, radius_steps: int = 2) -> float:
	if level.players.size() < 2:
		return 0.0
	var graph := _graph_of(level.lanes)
	var low := INF
	var high := 0.0
	for player: PlayerState in level.players:
		var owned: Array[int] = []
		for star: StarState in level.stars:
			if star.owner == player.id:
				owned.append(star.id)
		var near := _hops(graph, owned)
		var value := 0.0
		for star: StarState in level.stars:
			if near.has(star.id) and near[star.id] <= radius_steps:
				value += Balance.PROD[star.size] * KIND_WEIGHTS[star.kind]
		low = minf(low, value)
		high = maxf(high, value)
	return 1.0 if high <= 0.0 else (high - low) / high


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

	var graph := _graph_of(level.lanes)
	var rows: Dictionary = {}  # id звезды -> расстояния по путям от неё; считаются по требованию
	var starts := _pick_starts(points, graph, rows, p.map_size, mini(player_count, points.size()))
	for i: int in player_count:
		var player := PlayerState.new()
		player.id = i + 1
		player.color = Color(PlayerState.DEFAULT_COLORS[i])
		player.is_ai = i >= p.human_players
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
	_balance_sizes(level, graph, starts)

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


## Набор из count звёзд с наибольшим минимальным расстоянием по путям между любыми двумя.
## Первой пробуется каждая из START_TRIES самых дальних от центра карты: старты тяготеют к краям.
static func _pick_starts(points: PackedVector2Array, graph: StarGraph, rows: Dictionary, map_size: Vector2i,
		count: int) -> Array[int]:
	var n := points.size()
	var center := Vector2(map_size) / 2.0
	var firsts: Array = range(n)
	if n > START_TRIES:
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
			for candidate: int in n:
				if nearest[candidate] > next_gap and not chosen.has(candidate):
					next = candidate
					next_gap = nearest[candidate]
			chosen.append(next)
			gap = minf(gap, next_gap)
			if gap <= best_gap:
				break  # этот набор уже не лучше найденного
			var row := _distances_from(next, points, graph, rows)
			for i: int in n:
				nearest[i] = minf(nearest[i], row[i])
		if chosen.size() == count and gap > best_gap:
			best = chosen
			best_gap = gap
	return best


## Делает до count нейтралов особыми. Телепорты — одной парой: концы тяготеют к разным стартам
## самой удалённой по пути пары и не соединены обычным ребром. При count == 0 rng не тратится.
static func _place_specials(level: LevelData, graph: StarGraph, steps: Dictionary, rows: Dictionary,
		starts: Array[int], count: int, rng: RandomNumberGenerator) -> void:
	if count <= 0:
		return
	var free: Array[int] = []
	for star: StarState in level.stars:
		if int(steps.get(star.id, 0)) >= SPECIAL_MIN_STEPS:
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


## Подтягивает самый бедный старт к самому богатому, меняя размеры нейтралов, не общих для них.
static func _balance_sizes(level: LevelData, graph: StarGraph, starts: Array[int]) -> void:
	var zones: Array[Dictionary] = []
	for start: int in starts:
		var hops := _hops(graph, [start])
		var zone: Dictionary = {}
		for id: int in hops:
			if hops[id] <= 2:
				zone[id] = true
		zones.append(zone)

	for iteration: int in level.stars.size() * 3:
		var values := PackedFloat64Array()
		for zone: Dictionary in zones:
			var value := 0.0
			for id: int in zone:
				value += Balance.PROD[level.stars[id].size] * KIND_WEIGHTS[level.stars[id].kind]
			values.append(value)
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
