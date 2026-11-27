class_name StarGraph extends RefCounted
## Граф маршрутов: узлы — id звёзд, рёбра неориентированные.

# id -> PackedInt32Array соседей
var adjacency: Dictionary = {}
# id телепорта -> id пары: рёбра нулевой длины, в lanes() и neighbors() не входят
var warps: Dictionary = {}


## Петли и повторы игнорируются.
func add_lane(a: int, b: int) -> void:
	if a == b or has_lane(a, b):
		return
	for pair: Vector2i in [Vector2i(a, b), Vector2i(b, a)]:
		var list: PackedInt32Array = adjacency.get(pair.x, PackedInt32Array())
		list.append(pair.y)
		adjacency[pair.x] = list


func has_lane(a: int, b: int) -> bool:
	return neighbors(a).has(b)


func neighbors(id: int) -> PackedInt32Array:
	return adjacency.get(id, PackedInt32Array())


## Все рёбра (a < b), отсортированы.
func lanes() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for a: int in adjacency:
		for b: int in neighbors(a):
			if a < b:
				result.append(Vector2i(a, b))
	result.sort()
	return result


## Дейкстра по весу рёбер: edge_weight.call(a, b) -> float, без него — длина. Промежуточные узлы — только где passable.call(id) == true;
## источник и цель не проверяются. Путь включает from и to; пустой, если пути нет.
## Варп из warps (длина 0) проходим, только если passable истинно для ОБОИХ его концов.
## edge_passable.call(a, b) == false закрывает обычное ребро; без него открыты все.
func shortest_path(from: int, to: int, positions: Dictionary, passable: Callable,
		edge_passable: Callable = Callable(), edge_weight: Callable = Callable()) -> PackedInt32Array:
	if from == to:
		return PackedInt32Array([from])
	var dist: Dictionary = {from: 0.0}
	var prev: Dictionary = {}
	var queue: Array[int] = [from]
	var done: Dictionary = {}
	# ponytail: очередь линейным поиском, O(n^2); куча понадобится при сотнях звёзд
	while not queue.is_empty():
		var best := 0
		for i: int in range(1, queue.size()):
			if dist[queue[i]] < dist[queue[best]]:
				best = i
		var current: int = queue.pop_at(best)
		if current == to:
			var path := PackedInt32Array([to])
			while prev.has(path[0]):
				path.insert(0, prev[path[0]])
			return path
		done[current] = true
		if current != from and not passable.call(current):
			continue
		var edges: Dictionary = {}  # сосед -> вес ребра
		for next: int in neighbors(current):
			if not edge_passable.is_valid() or edge_passable.call(current, next):
				edges[next] = edge_weight.call(current, next) if edge_weight.is_valid() \
						else (positions[current] as Vector2).distance_to(positions[next])
		var warp: int = warps.get(current, -1)
		if warp != -1 and passable.call(current) and passable.call(warp):
			edges[warp] = 0.0
		for next: int in edges:
			if done.has(next):
				continue
			var length: float = dist[current] + edges[next]
			if not dist.has(next):
				queue.append(next)
			elif length >= dist[next]:
				continue
			dist[next] = length
			prev[next] = current
	return PackedInt32Array()


## true, если все звёзды из ids связаны между собой рёбрами через звёзды из того же списка.
func is_connected_graph(ids: PackedInt32Array) -> bool:
	if ids.size() < 2:
		return true
	var seen: Dictionary = {ids[0]: true}
	var stack: Array[int] = [ids[0]]
	while not stack.is_empty():
		for next: int in neighbors(stack.pop_back()):
			if ids.has(next) and not seen.has(next):
				seen[next] = true
				stack.append(next)
	for id: int in ids:
		if not seen.has(id):
			return false
	return true
