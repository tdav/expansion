extends GutTest

const POSITIONS := {0: Vector2(0, 0), 1: Vector2(100, 0), 2: Vector2(200, 0)}


func test_neighbors_symmetric() -> void:
	var g := StarGraph.new()
	g.add_lane(0, 1)
	g.add_lane(1, 0)  # повтор не дублируется
	g.add_lane(2, 2)  # петля игнорируется
	assert_eq(g.neighbors(0), PackedInt32Array([1]))
	assert_eq(g.neighbors(1), PackedInt32Array([0]))
	assert_eq(g.neighbors(2), PackedInt32Array())
	assert_true(g.has_lane(0, 1) and g.has_lane(1, 0))
	assert_false(g.has_lane(0, 2))
	assert_eq(g.lanes(), [Vector2i(0, 1)] as Array[Vector2i])


# Два рёбра через далёкую звезду 3 длиннее, чем три ребра почти по прямой.
func test_shortest_path_prefers_shorter_total_length() -> void:
	var g := StarGraph.new()
	for lane: Vector2i in [Vector2i(0, 3), Vector2i(3, 2), Vector2i(0, 1), Vector2i(1, 4), Vector2i(4, 2)]:
		g.add_lane(lane.x, lane.y)
	var positions := {0: Vector2(0, 0), 1: Vector2(100, 0), 4: Vector2(200, 0), 2: Vector2(300, 0), 3: Vector2(150, 400)}
	var path := g.shortest_path(0, 2, positions, func(_id: int) -> bool: return true)
	assert_eq(path, PackedInt32Array([0, 1, 4, 2]))


func test_shortest_path_respects_passable() -> void:
	var g := StarGraph.new()
	g.add_lane(0, 1)
	g.add_lane(1, 2)
	var passable := func(id: int) -> bool: return id != 1
	assert_eq(g.shortest_path(0, 2, POSITIONS, passable), PackedInt32Array())


func test_target_need_not_be_passable() -> void:
	var g := StarGraph.new()
	g.add_lane(0, 1)
	g.add_lane(1, 2)
	# Непроходимы источник и цель: проверяются только промежуточные узлы
	var passable := func(id: int) -> bool: return id == 1
	assert_eq(g.shortest_path(0, 2, POSITIONS, passable), PackedInt32Array([0, 1, 2]))


func test_shortest_path_unknown_or_isolated_is_empty() -> void:
	var g := StarGraph.new()
	g.add_lane(0, 1)
	var all := func(_id: int) -> bool: return true
	assert_eq(g.shortest_path(0, 2, POSITIONS, all), PackedInt32Array())
	assert_eq(g.shortest_path(7, 0, POSITIONS, all), PackedInt32Array())
	assert_eq(g.shortest_path(0, 0, POSITIONS, all), PackedInt32Array([0]))


func test_is_connected_graph_false_for_island() -> void:
	var g := StarGraph.new()
	g.add_lane(0, 1)
	g.add_lane(1, 2)
	assert_true(g.is_connected_graph(PackedInt32Array([0, 1, 2])))
	assert_false(g.is_connected_graph(PackedInt32Array([0, 1, 2, 3])))
	assert_false(g.is_connected_graph(PackedInt32Array([0, 2])), "связность только через звёзды из списка")
