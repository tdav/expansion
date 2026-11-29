class_name Galaxy extends RefCounted
## Галактика режима «Завоевание» (дизайн docs/superpowers/specs/2026-11-28-conquest-design.md):
## созвездия на холсте, линии между соседями, участники, очередь хода и текущий бой.
## Чистое ядро без Node: его держит ConquestService, потом может держать сервер.
## Один и тот же seed и настройки дают одну и ту же галактику (to_dict побайтно).
##
## Контракт для W16–W17 (расширять можно, менять нельзя):
##   enum Outcome { RUNNING, WON, LOST }; const VERSION := 1
##   class Constellation: id (1..N), pos (холст, целые px), seed, stars (100..200), name, owner (0 — нейтральное)
##   class Member: id (1 — человек), is_ai, team (0 — без команд),
##     attacks, wins, losses — сыгранные атаки участника и их исходы (W22): победа — созвездие захвачено
##   var seed, difficulty, special_stars (MapGen.Specials), fog (Visibility.Mode), map_size (холст),
##   speed (индекс Balance.GAME_SPEEDS — скорость всех боёв партии; W18)
##   var members, constellations (индекс = id - 1), links (пары id, x < y), round = 1, turn = 1 (id чей ход),
##   var battles = 0, pending = {} или {"attacker": int, "target": int, "seed": int}
##   static create(seed, member_count, teams, difficulty, special_stars, fog, speed = GAME_SPEED_DEFAULT) -> Galaxy
##   neighbors(id), owned_by(member_id), friendly(a, b), side_has_land(member_id), targets(member_id),
##   ai_target(member_id) -> -1 без целей, begin_attack(target_id) -> bool (за участника turn),
##   battle_members(), battle_teams() (1 — нападение, 2 — защита), battle_params() -> MapGen.Params,
##   resolve(attacker_side_won), pass_turn(), outcome() (для участника 1), to_dict(), static from_dict(data) -> null, если негодно
##
## Формат to_dict (version 1): {"version", "seed": строка (int64 без потерь в JSON), "difficulty", "special_stars", "fog",
##   "map_size": [w, h], "members": [{"id", "ai", "team"}], "constellations": [{"id", "pos": [x, y], "seed", "stars",
##   "name", "owner"}], "links": [[a, b]], "round", "turn", "battles", "pending", "speed"}.
##   "speed" необязательное (сохранения до W18 его не знают): нет поля — Balance.GAME_SPEED_DEFAULT.
##   У участника необязательные "attacks", "wins", "losses" (сохранения до W22): нет поля — 0.

enum Outcome { RUNNING, WON, LOST }

const VERSION := 1
const SPACING := 60.0         # px: минимальное расстояние между созвездиями
const AREA_PER_POINT := 3.0   # площадь эллипса на созвездие в SPACING²: так Poisson-disk ставит все с запасом
const ASPECT := 16.0 / 9.0    # пропорции холста
const MARGIN := 80            # px от края холста до эллипса галактики
const MAX_DEGREE := 6
const EXTRA_LINKS := 0.3      # доля добавочных рёбер Delaunay сверх остова (петли на карте)
const EXTRA_MAX_LENGTH := 2.0  # добавочное ребро не длиннее стольких SPACING
const CLEARANCE := 0.45       # добавочное ребро не ближе стольких SPACING к соседней точке
const NAME_TRIES := 20
const NAME_HEADS: Array[String] = ["Ал", "Бе", "Ве", "Га", "Да", "Ер", "Зо", "Ил", "Ка", "Ло", "Ми", "Не",
		"Ор", "Пе", "Ра", "Си", "Ту", "Фе", "Хо", "Це", "Ча", "Эн", "Юр", "Яс"]
const NAME_MIDDLES: Array[String] = ["ра", "ли", "на", "ве", "то", "ми", "са", "ко", "де", "ри", "ла", "но",
		"те", "ви", "ба", "го"]
const NAME_TAILS: Array[String] = ["н", "р", "с", "л", "й", "м", "та", "на", "ра", "ис", "ос", "ей", "ар", "ум"]


class Constellation:
	var id: int
	var pos: Vector2
	@warning_ignore("shadowed_global_identifier")
	var seed: int
	var stars: int
	var name: String
	var owner: int = 0


class Member:
	var id: int
	var is_ai: bool
	var team: int = 0
	var attacks: int = 0
	var wins: int = 0
	var losses: int = 0


@warning_ignore("shadowed_global_identifier")
var seed: int
var difficulty: PlayerState.Difficulty
var special_stars: int
var fog: int
var map_size: Vector2
var speed: int = Balance.GAME_SPEED_DEFAULT
var members: Array[Member] = []
var constellations: Array[Constellation] = []
var links: Array[Vector2i] = []
@warning_ignore("shadowed_global_identifier")
var round: int = 1
var turn: int = 1
var battles: int = 0
var pending: Dictionary = {}

var adjacency: Array[PackedInt32Array] = []  # соседи по id - 1; строится из links, не сохраняется


@warning_ignore_start("shadowed_global_identifier", "shadowed_variable")
static func create(seed: int, member_count: int, teams: PackedInt32Array,
		difficulty: PlayerState.Difficulty, special_stars: int, fog: int,
		speed: int = Balance.GAME_SPEED_DEFAULT) -> Galaxy:
	var galaxy := Galaxy.new()
	galaxy.speed = speed
	galaxy.seed = seed
	galaxy.difficulty = difficulty
	galaxy.special_stars = special_stars
	galaxy.fog = fog
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var count := Balance.CONQUEST_CONSTELLATIONS

	# Poisson-disk в эллипсе: сетка со стороной SPACING/√2 держит не больше одной точки в клетке
	var area := count * SPACING * SPACING * AREA_PER_POINT / (PI / 4.0)
	var width := roundi(sqrt(area * ASPECT))
	var height := roundi(width / ASPECT)
	galaxy.map_size = Vector2(width + MARGIN * 2, height + MARGIN * 2)
	var center := galaxy.map_size / 2.0
	var radii := Vector2(width, height) / 2.0
	var cell := SPACING / sqrt(2.0)
	var cols := ceili(galaxy.map_size.x / cell)
	var rows := ceili(galaxy.map_size.y / cell)
	var grid := PackedInt32Array()
	grid.resize(cols * rows)
	grid.fill(-1)
	var points := PackedVector2Array()
	for attempt: int in count * 1000:
		if points.size() >= count:
			break
		var candidate := Vector2(rng.randi_range(MARGIN, MARGIN + width), rng.randi_range(MARGIN, MARGIN + height))
		if ((candidate - center) / radii).length_squared() > 1.0:
			continue
		var gx := int(candidate.x / cell)
		var gy := int(candidate.y / cell)
		var free := true
		for y: int in range(maxi(gy - 2, 0), mini(gy + 3, rows)):
			for x: int in range(maxi(gx - 2, 0), mini(gx + 3, cols)):
				var other := grid[y * cols + x]
				if other >= 0 and points[other].distance_to(candidate) < SPACING:
					free = false
					break
			if not free:
				break
		if free:
			grid[gy * cols + gx] = points.size()
			points.append(candidate)
	if points.size() < count:
		push_error("Galaxy: поместилось %d созвездий из %d" % [points.size(), count])
	var n := points.size()

	# Рёбра Delaunay не пересекаются; запоминаем для каждого вершины противолежащих треугольников
	var triangles := Geometry2D.triangulate_delaunay(points)
	var opposite: Dictionary = {}  # Vector2i(a, b) -> PackedInt32Array вершин напротив
	for i: int in range(0, triangles.size(), 3):
		for k: int in 3:
			var u := triangles[i + k]
			var v := triangles[i + (k + 1) % 3]
			var key := Vector2i(mini(u, v), maxi(u, v))
			var across: PackedInt32Array = opposite.get(key, PackedInt32Array())
			across.append(triangles[i + (k + 2) % 3])
			opposite[key] = across
	var edges: Array[Vector2i] = []
	edges.assign(opposite.keys())
	edges.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		var la := points[a.x].distance_squared_to(points[a.y])
		var lb := points[b.x].distance_squared_to(points[b.y])
		return la < lb or (la == lb and a < b))
	var near: Array[PackedInt32Array] = []  # соседи по Delaunay
	near.resize(n)
	for edge: Vector2i in edges:
		# Packed-массивы — значения: правим копию и кладём обратно
		var from := near[edge.x]
		from.append(edge.y)
		near[edge.x] = from
		var to := near[edge.y]
		to.append(edge.x)
		near[edge.y] = to

	# Остов — минимальное дерево (Краскал): связен, степень в плоскости не больше 6
	var parent: Array = range(n)  # Array, а не Packed: лямбда захватывает ссылку, а не копию
	var find := func(id: int) -> int:
		while int(parent[id]) != id:
			parent[id] = parent[parent[id]]
			id = parent[id]
		return id
	var degree := PackedInt32Array()
	degree.resize(n)
	var linked: Dictionary = {}  # Vector2i(a, b) по индексам -> true
	for edge: Vector2i in edges:
		var a: int = find.call(edge.x)
		var b: int = find.call(edge.y)
		if a != b:
			parent[a] = b
			linked[edge] = true
			degree[edge.x] += 1
			degree[edge.y] += 1
	# Листья дерева получают второго соседа — кратчайшее свободное ребро Delaunay
	for i: int in n:
		if degree[i] >= 2:
			continue
		var best := -1
		for j: int in near[i]:
			if degree[j] < MAX_DEGREE and not linked.has(Vector2i(mini(i, j), maxi(i, j))) \
					and (best == -1 or points[i].distance_squared_to(points[j]) < points[i].distance_squared_to(points[best])):
				best = j
		if best != -1:
			linked[Vector2i(mini(i, best), maxi(i, best))] = true
			degree[i] += 1
			degree[best] += 1
	# Петли: часть коротких рёбер Delaunay, не проходящих впритык к соседней точке
	for edge: Vector2i in edges:
		if points[edge.x].distance_to(points[edge.y]) > SPACING * EXTRA_MAX_LENGTH:
			break
		if linked.has(edge) or degree[edge.x] >= MAX_DEGREE or degree[edge.y] >= MAX_DEGREE:
			continue
		var clear := true
		for c: int in opposite[edge]:
			if points[c].distance_to(Geometry2D.get_closest_point_to_segment(points[c], points[edge.x], points[edge.y])) \
					< SPACING * CLEARANCE:
				clear = false
		if clear and rng.randf() < EXTRA_LINKS:
			linked[edge] = true
			degree[edge.x] += 1
			degree[edge.y] += 1
	for edge: Vector2i in linked:
		galaxy.links.append(edge + Vector2i.ONE)
	galaxy.links.sort()

	var names: Dictionary = {}
	for i: int in n:
		var c := Constellation.new()
		c.id = i + 1
		c.pos = points[i]
		c.seed = rng.randi()
		c.stars = rng.randi_range(Balance.CONQUEST_STARS_MIN, Balance.CONQUEST_STARS_MAX)
		for attempt: int in NAME_TRIES:
			c.name = NAME_HEADS[rng.randi_range(0, NAME_HEADS.size() - 1)]
			if rng.randf() < 0.5:
				c.name += NAME_MIDDLES[rng.randi_range(0, NAME_MIDDLES.size() - 1)]
			c.name += NAME_TAILS[rng.randi_range(0, NAME_TAILS.size() - 1)]
			if not names.has(c.name):
				break
		if names.has(c.name):
			c.name += " %d" % c.id
		names[c.name] = true
		galaxy.constellations.append(c)
	galaxy._index_links()

	var total := clampi(member_count, 2, Balance.MAX_PLAYERS)
	var teamed := teams.size() == total
	for i: int in total:
		var member := Member.new()
		member.id = i + 1
		member.is_ai = i > 0
		member.team = clampi(teams[i], 0, Balance.MAX_TEAMS) if teamed else 0
		galaxy.members.append(member)

	# Старты максимально разнесены по числу линий: первый — самый дальний от случайной точки,
	# каждый следующий — самый дальний от уже выбранных
	var starts: Array[int] = []
	var nearest := galaxy._hops(rng.randi_range(1, n))
	while starts.size() < total:
		var next := -1
		for id: int in range(1, n + 1):
			if not starts.has(id) and (next == -1 or nearest[id - 1] > nearest[next - 1]):
				next = id
		if starts.is_empty():
			nearest.fill(n)
		starts.append(next)
		var row := galaxy._hops(next)
		for i: int in n:
			nearest[i] = mini(nearest[i], row[i])
	for i: int in total:
		galaxy.constellations[starts[i] - 1].owner = i + 1
	return galaxy
@warning_ignore_restore("shadowed_global_identifier", "shadowed_variable")


func neighbors(constellation_id: int) -> PackedInt32Array:
	if constellation_id < 1 or constellation_id > adjacency.size():
		return PackedInt32Array()
	return adjacency[constellation_id - 1]


func owned_by(member_id: int) -> PackedInt32Array:
	var result := PackedInt32Array()
	for c: Constellation in constellations:
		if c.owner == member_id:
			result.append(c.id)
	return result


## Тот же участник или союзник по команде; нейтральное (0) ни с кем.
func friendly(a: int, b: int) -> bool:
	if a <= 0 or b <= 0 or a > members.size() or b > members.size():
		return false
	if a == b:
		return true
	var team := members[a - 1].team
	return team != 0 and team == members[b - 1].team


## У участника или его союзника есть хоть одно созвездие.
func side_has_land(member_id: int) -> bool:
	for c: Constellation in constellations:
		if friendly(c.owner, member_id):
			return true
	return false


## Соседи своих и союзных созвездий, кроме своих и союзных; по возрастанию id.
func targets(member_id: int) -> PackedInt32Array:
	var found: Dictionary = {}
	for c: Constellation in constellations:
		if friendly(c.owner, member_id):
			for next: int in adjacency[c.id - 1]:
				if not friendly(constellations[next - 1].owner, member_id):
					found[next] = true
	var result := PackedInt32Array(found.keys())
	result.sort()
	return result


## Вражеские цели впереди нейтральных; среди равных — по hash(seed, раунд, id), без состояния RNG.
func ai_target(member_id: int) -> int:
	var all := targets(member_id)
	var enemy := PackedInt32Array()
	for id: int in all:
		if constellations[id - 1].owner != 0:
			enemy.append(id)
	var pool := enemy if not enemy.is_empty() else all
	if pool.is_empty():
		return -1
	return pool[posmod(hash([seed, round, member_id]), pool.size())]


## Начинает бой участника turn за target_id; false и без изменений, если цель недопустима или бой уже идёт.
func begin_attack(target_id: int) -> bool:
	if not pending.is_empty() or not targets(turn).has(target_id):
		return false
	pending = {"attacker": turn, "target": target_id, "seed": hash([constellations[target_id - 1].seed, round])}
	return true


## Участники боя: все, у чьей стороны есть созвездия; по возрастанию id (человек первый).
func battle_members() -> PackedInt32Array:
	var result := PackedInt32Array()
	for member: Member in members:
		if side_has_land(member.id):
			result.append(member.id)
	return result


## 1 — сторона нападающего, 2 — защита; в порядке battle_members. Двухсторонний бой и без команд.
func battle_teams() -> PackedInt32Array:
	var attacker := int(pending.get("attacker", 0))
	var result := PackedInt32Array()
	for id: int in battle_members():
		result.append(1 if friendly(id, attacker) else 2)
	return result


## Параметры MapGen для боя из pending. Игрок боя i + 1 — участник battle_members()[i].
func battle_params() -> MapGen.Params:
	var p := MapGen.Params.new()
	p.seed = int(pending.get("seed", 0))
	var target := int(pending.get("target", 0))
	p.star_count = constellations[target - 1].stars if target >= 1 and target <= constellations.size() \
			else Balance.CONQUEST_STARS_MIN
	p.teams = battle_teams()
	p.player_count = p.teams.size()
	p.human_players = 1
	p.difficulty = difficulty
	p.special_stars = special_stars
	p.map_size = MapGen.SIZES[MapGen.size_for(p.star_count)]
	p.max_attempts = Balance.CONQUEST_MAP_ATTEMPTS
	return p


## Итог боя из pending: победа стороны нападающего — созвездие тому, кто ходил. Ход — следующему.
func resolve(attacker_side_won: bool) -> void:
	if pending.is_empty():
		return
	var attacker := members[int(pending.attacker) - 1]
	attacker.attacks += 1
	if attacker_side_won:
		constellations[int(pending.target) - 1].owner = attacker.id
		attacker.wins += 1
	else:
		attacker.losses += 1
	battles += 1
	pending = {}
	_next_turn()


## Ход без боя (целей нет).
func pass_turn() -> void:
	_next_turn()


## С точки зрения участника 1: WON — у противников нет созвездий (нейтральные не в счёт), LOST — у его стороны.
func outcome() -> Outcome:
	if not side_has_land(1):
		return Outcome.LOST
	for c: Constellation in constellations:
		if c.owner != 0 and not friendly(c.owner, 1):
			return Outcome.RUNNING
	return Outcome.WON


func to_dict() -> Dictionary:
	var member_list: Array = []
	for member: Member in members:
		member_list.append({"id": member.id, "ai": member.is_ai, "team": member.team,
				"attacks": member.attacks, "wins": member.wins, "losses": member.losses})
	var constellation_list: Array = []
	for c: Constellation in constellations:
		constellation_list.append({"id": c.id, "pos": [roundi(c.pos.x), roundi(c.pos.y)], "seed": c.seed,
				"stars": c.stars, "name": c.name, "owner": c.owner})
	var link_list: Array = []
	for link: Vector2i in links:
		link_list.append([link.x, link.y])
	return {
		"version": VERSION,
		"seed": str(seed),
		"difficulty": difficulty,
		"special_stars": special_stars,
		"fog": fog,
		"map_size": [roundi(map_size.x), roundi(map_size.y)],
		"members": member_list,
		"constellations": constellation_list,
		"links": link_list,
		"round": round,
		"turn": turn,
		"battles": battles,
		"pending": pending.duplicate(),
		"speed": speed,
	}


## Данные из to_dict (в том числе после JSON, где числа — float). null, если хоть что-то негодно.
static func from_dict(data: Dictionary) -> Galaxy:
	var in_range := func(value: Variant, low: int, high: int) -> bool:
		return LevelIO.is_int(value) and int(value) >= low and int(value) <= high
	if not in_range.call(data.get("version"), VERSION, VERSION):
		return null
	var seed_text: Variant = data.get("seed")
	if not seed_text is String or not (seed_text as String).is_valid_int():
		return null
	if not in_range.call(data.get("difficulty"), 0, PlayerState.Difficulty.size() - 1) \
			or not in_range.call(data.get("special_stars"), 0, MapGen.Specials.size() - 1) \
			or not in_range.call(data.get("fog"), 0, Visibility.Mode.size() - 1) \
			or not LevelIO.is_point(data.get("map_size")) \
			or (data.has("speed") and not in_range.call(data.get("speed"), 0, Balance.GAME_SPEEDS.size() - 1)):
		return null
	var galaxy := Galaxy.new()
	galaxy.seed = (seed_text as String).to_int()
	galaxy.difficulty = int(data.difficulty) as PlayerState.Difficulty
	galaxy.special_stars = int(data.special_stars)
	galaxy.fog = int(data.fog)
	galaxy.speed = int(data.get("speed", Balance.GAME_SPEED_DEFAULT))
	galaxy.map_size = Vector2(float(data.map_size[0]), float(data.map_size[1]))

	var member_list: Variant = data.get("members")
	if not member_list is Array or (member_list as Array).size() < 2 or (member_list as Array).size() > Balance.MAX_PLAYERS:
		return null
	for i: int in (member_list as Array).size():
		var entry: Variant = member_list[i]
		if not entry is Dictionary or not in_range.call(entry.get("id"), i + 1, i + 1) \
				or not entry.get("ai") is bool or not in_range.call(entry.get("team"), 0, Balance.MAX_TEAMS):
			return null
		var member := Member.new()
		member.id = i + 1
		member.is_ai = entry.ai
		member.team = int(entry.team)
		for key: String in ["attacks", "wins", "losses"]:
			var value: Variant = entry.get(key, 0)
			if not in_range.call(value, 0, 1 << 30):
				return null
			member.set(key, int(value))
		galaxy.members.append(member)
	var member_count := galaxy.members.size()

	var constellation_list: Variant = data.get("constellations")
	if not constellation_list is Array or (constellation_list as Array).is_empty():
		return null
	var count := (constellation_list as Array).size()
	for i: int in count:
		var entry: Variant = constellation_list[i]
		if not entry is Dictionary or not in_range.call(entry.get("id"), i + 1, i + 1) \
				or not LevelIO.is_point(entry.get("pos")) or not LevelIO.is_int(entry.get("seed")) \
				or not in_range.call(entry.get("stars"), Balance.CONQUEST_STARS_MIN, Balance.CONQUEST_STARS_MAX) \
				or not entry.get("name") is String or not in_range.call(entry.get("owner"), 0, member_count):
			return null
		var c := Constellation.new()
		c.id = i + 1
		c.pos = Vector2(float(entry.pos[0]), float(entry.pos[1]))
		c.seed = int(entry.seed)
		c.stars = int(entry.stars)
		c.name = entry.name
		c.owner = int(entry.owner)
		galaxy.constellations.append(c)

	var link_list: Variant = data.get("links")
	if not link_list is Array:
		return null
	for entry: Variant in link_list:
		if not entry is Array or (entry as Array).size() != 2 \
				or not in_range.call(entry[0], 1, count) or not in_range.call(entry[1], 1, count) \
				or int(entry[0]) >= int(entry[1]):
			return null
		galaxy.links.append(Vector2i(int(entry[0]), int(entry[1])))

	if not in_range.call(data.get("round"), 1, 1 << 30) or not in_range.call(data.get("turn"), 1, member_count) \
			or not in_range.call(data.get("battles"), 0, 1 << 30):
		return null
	galaxy.round = int(data.round)
	galaxy.turn = int(data.turn)
	galaxy.battles = int(data.battles)
	var waiting: Variant = data.get("pending")
	if not waiting is Dictionary:
		return null
	if not (waiting as Dictionary).is_empty():
		if (waiting as Dictionary).size() != 3 or not in_range.call(waiting.get("attacker"), 1, member_count) \
				or not in_range.call(waiting.get("target"), 1, count) or not LevelIO.is_int(waiting.get("seed")):
			return null
		galaxy.pending = {"attacker": int(waiting.attacker), "target": int(waiting.target), "seed": int(waiting.seed)}
	galaxy._index_links()
	return galaxy


## Строит adjacency из links: соседи каждого созвездия по возрастанию id.
func _index_links() -> void:
	adjacency.clear()
	adjacency.resize(constellations.size())
	for link: Vector2i in links:
		var from := adjacency[link.x - 1]
		from.append(link.y)
		adjacency[link.x - 1] = from
		var to := adjacency[link.y - 1]
		to.append(link.x)
		adjacency[link.y - 1] = to
	for i: int in adjacency.size():
		var list := adjacency[i]
		list.sort()
		adjacency[i] = list


## Число линий от созвездия source до каждого (по id - 1); недостижимые — constellations.size().
func _hops(source: int) -> PackedInt32Array:
	var steps := PackedInt32Array()
	steps.resize(constellations.size())
	steps.fill(constellations.size())
	steps[source - 1] = 0
	var queue: Array[int] = [source]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for next: int in adjacency[current - 1]:
			if steps[next - 1] > steps[current - 1] + 1:
				steps[next - 1] = steps[current - 1] + 1
				queue.append(next)
	return steps


## Ход — следующему по id участнику со своими созвездиями; переход через конец списка — новый раунд.
func _next_turn() -> void:
	var current := turn
	for step: int in members.size():
		current += 1
		if current > members.size():
			current = 1
			round += 1
		if not owned_by(current).is_empty():
			break
	turn = current
