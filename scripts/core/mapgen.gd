class_name MapGen
## Генератор карт (дизайн §6): Poisson-disk -> Relative Neighborhood Graph + часть рёбер Delaunay
## -> максимально удалённые старты -> выравнивание размеров звёзд -> гарнизоны нейтралов.
## Один и тот же Params даёт один и тот же уровень.

const MIN_DISTANCE := 140.0
const MARGIN := 90          # отступ звёзд от края карты, px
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


## Звёзд может оказаться меньше star_count, если они не помещаются на карте.
static func generate(p: MapGen.Params) -> LevelData:
	var rng := RandomNumberGenerator.new()
	rng.seed = p.seed
	var best: LevelData = null
	var best_score := INF
	# Нечестную раскладку выбрасываем и берём следующую из того же потока случайных чисел
	for attempt: int in MAX_ATTEMPTS:
		var level := _attempt(p, rng)
		var score := fairness(level)
		if score < best_score:
			best = level
			best_score = score
		if score <= FAIRNESS_TARGET:
			break
	return best


## Относительная разница «ценности» у стартов: (макс - мин) / макс, 0..1.
## Ценность игрока — суммарное производство звёзд не дальше radius_steps рёбер от его звёзд.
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
				value += Balance.PROD[star.size]
		low = minf(low, value)
		high = maxf(high, value)
	return 1.0 if high <= 0.0 else (high - low) / high


static func _attempt(p: MapGen.Params, rng: RandomNumberGenerator) -> LevelData:
	var player_count := clampi(p.player_count, 2, 4)
	var level := LevelData.new()
	level.id = "random_%d" % p.seed
	level.name = "Случайная карта %d" % p.seed
	level.seed = p.seed
	level.size = p.map_size

	var points := _scatter(maxi(p.star_count, player_count), p.map_size, rng)
	level.lanes = _lanes(points, p.lane_density, rng)
	for i: int in points.size():
		var star := StarState.new()
		star.id = i
		star.pos = points[i]
		star.size = rng.rand_weighted(PackedFloat32Array(SIZE_WEIGHTS)) as StarState.Size
		level.stars.append(star)

	var starts := _pick_starts(points, level.lanes, mini(player_count, points.size()))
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

	var graph := _graph_of(level.lanes)
	_balance_sizes(level, graph, starts)

	var steps := _hops(graph, starts)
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
static func _lanes(points: PackedVector2Array, density: float, rng: RandomNumberGenerator) -> Array[Vector2i]:
	var lanes: Array[Vector2i] = []
	var n := points.size()
	# ponytail: O(n^3), при сотнях звёзд строить RNG из рёбер Delaunay
	for a: int in n:
		for b: int in range(a + 1, n):
			var length := points[a].distance_squared_to(points[b])
			var blocked := false
			for c: int in n:
				if c != a and c != b and maxf(points[a].distance_squared_to(points[c]), points[b].distance_squared_to(points[c])) < length:
					blocked = true
					break
			if not blocked:
				lanes.append(Vector2i(a, b))

	var triangles := Geometry2D.triangulate_delaunay(points)
	var seen: Dictionary = {}
	for i: int in range(0, triangles.size(), 3):
		for k: int in 3:
			var u := triangles[i + k]
			var v := triangles[i + (k + 1) % 3]
			var lane := Vector2i(mini(u, v), maxi(u, v))
			if seen.has(lane) or lanes.has(lane):
				continue
			seen[lane] = true
			var clear := true
			for c: int in n:
				if c != u and c != v and points[c].distance_to(Geometry2D.get_closest_point_to_segment(points[c], points[u], points[v])) < EDGE_CLEARANCE:
					clear = false
					break
			if clear and rng.randf() < density:
				lanes.append(lane)
	lanes.sort()
	return lanes


## Набор из count звёзд с наибольшим минимальным расстоянием по путям между любыми двумя.
static func _pick_starts(points: PackedVector2Array, lanes: Array[Vector2i], count: int) -> Array[int]:
	var n := points.size()
	var dist: Array[PackedFloat64Array] = []
	for a: int in n:
		var row := PackedFloat64Array()
		row.resize(n)
		row.fill(INF)
		row[a] = 0.0
		dist.append(row)
	for lane: Vector2i in lanes:
		var length := points[lane.x].distance_to(points[lane.y])
		dist[lane.x][lane.y] = length
		dist[lane.y][lane.x] = length
	# ponytail: Флойд-Уоршелл O(n^3), хватает до ~100 звёзд
	for k: int in n:
		for a: int in n:
			for b: int in n:
				if dist[a][k] + dist[k][b] < dist[a][b]:
					dist[a][b] = dist[a][k] + dist[k][b]

	var best: Array[int] = []
	var best_gap := -1.0
	for first: int in n:
		var chosen: Array[int] = [first]
		var gap := INF
		while chosen.size() < count:
			var next := -1
			var next_gap := -1.0
			for candidate: int in n:
				if chosen.has(candidate):
					continue
				var nearest := INF
				for start: int in chosen:
					nearest = minf(nearest, dist[candidate][start])
				if nearest > next_gap:
					next = candidate
					next_gap = nearest
			chosen.append(next)
			gap = minf(gap, next_gap)
		if gap > best_gap:
			best = chosen
			best_gap = gap
	return best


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
				value += Balance.PROD[level.stars[id].size]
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
