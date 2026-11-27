extends GutTest
## Кластеры звёзд: генерация, формат уровня, бонус производства, ИИ и вид.


func _params(map_seed: int, star_count: int, player_count: int = 2) -> MapGen.Params:
	var p := MapGen.Params.new()
	p.seed = map_seed
	p.star_count = star_count
	p.player_count = player_count
	p.map_size = MapGen.SIZES[MapGen.size_for(star_count)]
	return p


# Звёзды 1-2-3 — кластер с единственным входом [0, 1]; 0 и 4 снаружи; все размера S
func _data() -> Dictionary:
	var stars: Array = []
	for i: int in 5:
		stars.append({"id": i, "pos": [100 + i * 200, 100], "size": "S", "owner": 0, "ships": 10})
	return {"players": [{"id": 1}, {"id": 2}], "stars": stars, "lanes": [[0, 1], [1, 2], [2, 3], [0, 4]],
			"clusters": [{"id": 0, "stars": [1, 2, 3], "entries": [[0, 1]]}]}


func _sim(owners: Array[int]) -> Sim:
	var data := _data()
	for i: int in owners.size():
		data["stars"][i]["owner"] = owners[i]
	return Sim.from_level(LevelIO.parse(JSON.stringify(data))["level"])


func test_cluster_count_by_stars() -> void:
	for pair: Vector2i in [Vector2i(20, 0), Vector2i(100, 0), Vector2i(101, 1), Vector2i(149, 1),
			Vector2i(150, 2), Vector2i(199, 2), Vector2i(200, 3)]:
		assert_eq(Balance.cluster_count(pair.x), pair.y, "звёзд %d" % pair.x)
	for pair: Vector2i in [Vector2i(100, 0), Vector2i(101, 1), Vector2i(150, 2), Vector2i(200, 3)]:
		for player_count: int in [2, 6]:
			var level := MapGen.generate(_params(1, pair.x, player_count))
			assert_eq(level.clusters.size(), pair.y, "звёзд %d, игроков %d" % [pair.x, player_count])


func test_cluster_count_override() -> void:
	var p := _params(2, 60)
	p.cluster_count = 2
	assert_eq(MapGen.generate(p).clusters.size(), 2)
	p = _params(2, 200)
	p.cluster_count = 0
	assert_eq(MapGen.generate(p).clusters.size(), 0)


func test_cluster_entries_are_only_exits() -> void:
	var entry_counts: Dictionary = {}
	for entry: Vector2i in [Vector2i(101, 2), Vector2i(150, 4), Vector2i(200, 6), Vector2i(200, 2)]:
		for map_seed: int in range(1, 11):
			var level := MapGen.generate(_params(map_seed, entry.x, entry.y))
			var message := "seed %d, звёзд %d, игроков %d" % [map_seed, entry.x, entry.y]
			assert_eq(level.clusters.size(), Balance.cluster_count(entry.x), message)
			assert_eq(level.stars.size(), entry.x, message)
			assert_eq(LevelIO.parse(LevelIO.to_json(level))["errors"], PackedStringArray(), message)
			assert_lte(MapGen.fairness(level), MapGen.FAIRNESS_TARGET + 0.0001, message)
			var graph := StarGraph.new()
			for lane: Vector2i in level.lanes:
				graph.add_lane(lane.x, lane.y)
			assert_true(graph.is_connected_graph(PackedInt32Array(range(level.stars.size()))), message)
			var taken: Dictionary = {}
			for cluster: Cluster in level.clusters:
				entry_counts[cluster.entries.size()] = true
				assert_between(cluster.stars.size(), Balance.CLUSTER_SIZE_MIN, Balance.CLUSTER_SIZE_MAX, message)
				assert_between(cluster.entries.size(), 1, 2, message)
				assert_eq(Cluster.boundary(cluster.stars, level.lanes).size(), cluster.entries.size(), message)
				assert_true(graph.is_connected_graph(cluster.stars), message + ": кластер связен внутри")
				for id: int in cluster.stars:
					assert_false(taken.has(id), message + ": кластеры не пересекаются")
					taken[id] = true
					assert_eq(level.stars[id].owner, 0, message + ": старт не в кластере")
					assert_eq(level.stars[id].kind, StarState.Kind.NORMAL, message)
			# карта без кластеров тоже связна: они не служат мостами
			var outside := PackedInt32Array()
			for star: StarState in level.stars:
				if not taken.has(star.id):
					outside.append(star.id)
			assert_true(graph.is_connected_graph(outside), message + ": остальная карта связна")
	assert_true(entry_counts.has(1) and entry_counts.has(2), "бывают и один, и два входа")


func test_cluster_bonus_applies_only_when_all_owned() -> void:
	var sim := _sim([1, 1, 1, 2, 1])
	assert_eq(sim.cluster_owner(sim.clusters[0]), 0)
	assert_eq(sim.cluster_mult(sim.stars[1]), 1.0)
	sim = _sim([1, 1, 1, 0, 0])
	assert_eq(sim.cluster_mult(sim.stars[1]), 1.0, "нейтральная звезда — кластер не взят")
	sim = _sim([1, 1, 1, 1, 2])
	assert_eq(sim.cluster_owner(sim.clusters[0]), 1)
	assert_eq(sim.cluster_mult(sim.stars[0]), 1.0, "своя звезда вне кластера без бонуса")
	sim.step(0.5)
	var plain := sim.stars[0].ships - 10.0
	assert_almost_eq(sim.stars[1].ships - 10.0, plain * 1.25, 0.001)
	assert_almost_eq(sim.stars[3].ships - 10.0, plain * 1.25, 0.001)


func test_cluster_bonus_lost_on_capture() -> void:
	var sim := _sim([2, 1, 1, 1, 0])
	sim.stars[0].ships = 40.0
	sim.stars[1].ships = 0.0
	assert_gt(sim.cluster_mult(sim.stars[2]), 1.0)
	assert_true(sim.cmd_send(2, PackedInt32Array([0]), 1, 1.0))
	while sim.stars[1].owner == 1:
		sim.step(0.1)
	assert_eq(sim.cluster_mult(sim.stars[2]), 1.0)
	var before := sim.stars[2].ships
	sim.step(0.5)
	assert_almost_eq(sim.stars[2].ships - before, Balance.PROD[StarState.Size.S] * 0.5, 0.001)


func test_levelio_cluster_validation() -> void:
	assert_true(LevelIO.parse(JSON.stringify(_data()))["ok"])
	var broken: Array = [
		"нет",
		[null],
		[{"id": 0, "stars": [], "entries": [[0, 1]]}],
		[{"id": 0, "stars": [1, 2, 9], "entries": [[0, 1]]}],
		[{"id": 0, "stars": [1, 2, 3], "entries": []}],
		[{"id": 0, "stars": [1, 2, 3], "entries": [[1, 2]]}],
		[{"id": 0, "stars": [1, 2], "entries": [[0, 1]]}],  # ребро 2-3 тоже ведёт наружу
		[{"id": 0, "stars": [0], "entries": [[0, 1], [0, 4], [1, 2]]}],
		[{"id": 0, "stars": [1, 2, 3], "entries": [[0, 1]]}, {"id": 1, "stars": [3], "entries": [[2, 3]]}],
		[{"id": 0, "stars": [3], "entries": [[2, 3]]}, {"id": 0, "stars": [4], "entries": [[0, 4]]}],
	]
	for clusters: Variant in broken:
		var data := _data()
		data["clusters"] = clusters
		assert_false(LevelIO.parse(JSON.stringify(data))["ok"], JSON.stringify(clusters))
	var warped := _data()
	warped["stars"][3].merge({"kind": "teleport", "pair": 4}, true)
	warped["stars"][4].merge({"kind": "teleport", "pair": 3}, true)
	assert_false(LevelIO.parse(JSON.stringify(warped))["ok"], "варп наружу — вход в обход")


func test_old_level_without_clusters_loads() -> void:
	var data := _data()
	data.erase("clusters")
	var result := LevelIO.parse(JSON.stringify(data))
	assert_true(result["ok"])
	var level: LevelData = result["level"]
	assert_eq(level.clusters.size(), 0)
	assert_false(LevelIO.to_json(level).contains("clusters"))
	assert_eq(Sim.from_level(level).cluster_mult(level.stars[1]), 1.0)


func test_snapshot_roundtrip_with_clusters() -> void:
	var level := MapGen.generate(_params(4, 150))
	var loaded: LevelData = LevelIO.parse(LevelIO.to_json(level))["level"]
	assert_eq(LevelIO.to_json(loaded), LevelIO.to_json(level))
	var host := Sim.from_level(loaded)
	var cluster := host.clusters[0]
	for id: int in cluster.stars:
		host.star_by_id(id).owner = 1
	var client := Sim.from_level(loaded)
	assert_eq(client.cluster_owner(client.clusters[0]), 0)
	assert_true(client.apply_snapshot(JSON.parse_string(JSON.stringify(host.to_snapshot()))))
	assert_eq(client.clusters.size(), 2)
	assert_eq(client.cluster_owner(client.clusters[0]), 1)
	assert_gt(client.cluster_mult(client.star_by_id(cluster.stars[0])), 1.0)


func test_ai_prefers_cluster_star_when_close_to_owning() -> void:
	# своя звезда 1 между двумя равными нейтралами: 0 — вне кластера, 2 — последняя в кластере 2-1
	var data := {"players": [{"id": 1, "ai": true}, {"id": 2}], "stars": [
			{"id": 0, "pos": [0, 0], "size": "M", "owner": 0, "ships": 5},
			{"id": 1, "pos": [200, 0], "size": "M", "owner": 1, "ships": 40},
			{"id": 2, "pos": [410, 0], "size": "M", "owner": 0, "ships": 5},
			{"id": 3, "pos": [900, 0], "size": "M", "owner": 2, "ships": 90}],
			"lanes": [[0, 1], [1, 2], [0, 3]],
			"clusters": [{"id": 0, "stars": [1, 2], "entries": [[0, 1]]}]}
	var sim := Sim.from_level(LevelIO.parse(JSON.stringify(data))["level"])
	var commands := AI.new(1, PlayerState.Difficulty.NORMAL, 0.5, 1).think(sim, 10.0)
	assert_eq(commands[0]["dst"], 2)


func test_ai_keeps_garrison_on_cluster_entry() -> void:
	# кластер 1-2 из одной цепочки; с входа 1 нейтрал 0 берётся, только пока кластер не весь свой
	for held: bool in [false, true]:
		var sim := _sim([0, 1, 1 if held else 2, 0, 2])
		sim.clusters[0].stars = PackedInt32Array([1, 2])
		sim.clusters[0].entries = [Vector2i(0, 1)] as Array[Vector2i]
		sim.cluster_by_star = {1: sim.clusters[0], 2: sim.clusters[0]}
		sim.stars[0].ships = 14.0
		sim.stars[1].ships = 30.0
		sim.stars[2].ships = 0.0 if held else 400.0
		var from_entry := AI.new(1, PlayerState.Difficulty.NORMAL, 0.5, 1).think(sim, 10.0).filter(
				func(c: Dictionary) -> bool: return c["t"] == "send" and (c["src"] as Array).has(1))
		assert_eq(from_entry.is_empty(), held, "кластер весь свой: %s" % held)

func test_view_and_tooltip() -> void:
	var game: Game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
	add_child_autofree(game)
	game.setup(LevelIO.parse(JSON.stringify(_data()))["level"], SceneRouter.Mode.RANDOM, {})
	assert_eq(game.hud.tooltip_text_for(game.sim.stars[2]).split("\n")[-1],
			"Кластер: 3 звёзд, входов: 1; бонус +25 % владельцу всех звёзд")
	assert_false(game.hud.tooltip_text_for(game.sim.stars[0]).contains("Кластер"))
	var hull := ClusterView.outline(PackedVector2Array([Vector2.ZERO, Vector2(100, 0)]), 50.0)
	assert_true(Geometry2D.is_point_in_polygon(Vector2(50, 30), hull))
	assert_false(Geometry2D.is_point_in_polygon(Vector2(50, 70), hull))
