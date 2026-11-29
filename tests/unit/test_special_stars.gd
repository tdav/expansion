extends GutTest
## Особые звёзды: правила Sim и снимок (дизайн 2026-11-26-special-stars).

const N := StarState.Kind.NORMAL
const PULSAR := StarState.Kind.PULSAR
const TELEPORT := StarState.Kind.TELEPORT
const TRAP := StarState.Kind.TRAP
const BLOCKER := StarState.Kind.BLOCKER


# Звёзды по specs: [owner, kind, pos]; производство выключено, чтобы числа были точными.
# В конец добавляется далёкая звезда игрока 2: без второго владельца партия сразу окончена.
func _sim(specs: Array, lanes: Array, pairs: Array = [], bonus: float = 0.0) -> Sim:
	var level := LevelData.new()
	for i: int in [1, 2]:
		var p := PlayerState.new()
		p.id = i
		p.prod_bonus = bonus
		level.players.append(p)
	for i: int in specs.size():
		var s := StarState.new()
		s.id = i
		s.owner = specs[i][0]
		s.kind = specs[i][1]
		s.pos = specs[i][2]
		s.ships = 50.0
		level.stars.append(s)
	var rival := StarState.new()
	rival.id = specs.size()
	rival.owner = 2
	rival.pos = Vector2(5000, 5000)
	level.stars.append(rival)
	for pair: Array in pairs:
		level.stars[pair[0]].pair = pair[1]
		level.stars[pair[1]].pair = pair[0]
	for lane: Array in lanes:
		level.lanes.append(Vector2i(lane[0], lane[1]))
	return Sim.from_level(level)


# Цепочка через 90 px (1 с полёта): kinds[i] — тип звезды i, все свои.
func _chain(kinds: Array, owners: Array = []) -> Sim:
	var specs: Array = []
	var lanes: Array = []
	for i: int in kinds.size():
		specs.append([owners[i] if i < owners.size() else 1, kinds[i], Vector2(90 * i, 0)])
		if i > 0:
			lanes.append([i - 1, i])
	return _sim(specs, lanes)


# 0 — 1(T) ~~ 2(T) — 3; варп 1-2 длиной 900 px
func _warp_sim(owners: Array = [1, 1, 1, 1]) -> Sim:
	return _sim([[owners[0], N, Vector2(0, 0)], [owners[1], TELEPORT, Vector2(90, 0)],
			[owners[2], TELEPORT, Vector2(990, 0)], [owners[3], N, Vector2(1080, 0)]],
			[[0, 1], [2, 3]], [[1, 2]])


func _run(sim: Sim, seconds: float) -> void:
	for i: int in roundi(seconds / Balance.FIXED_DT):
		sim.step(Balance.FIXED_DT)


func _fleet(sim: Sim, owner_id: int, count: int, path: Array, progress: float) -> FleetState:
	var fleet := FleetState.new()
	fleet.id = sim.next_fleet_id
	sim.next_fleet_id += 1
	fleet.owner = owner_id
	fleet.count = count
	fleet.path = PackedInt32Array(path)
	fleet.progress = progress
	sim.fleets.append(fleet)
	return fleet


# --- телепорт ---

func test_teleport_needs_both_ends_own() -> void:
	assert_eq(_warp_sim().path_for(1, 0, 3), PackedInt32Array([0, 1, 2, 3]))
	for owners: Array in [[1, 1, 0, 1], [1, 1, 2, 1], [1, 0, 1, 1]]:
		var sim := _warp_sim(owners)
		assert_eq(sim.path_for(1, 0, 3), PackedInt32Array(), str(owners))
		assert_false(sim.cmd_send(1, PackedInt32Array([0]), 3, 1.0), str(owners))


func test_teleport_instant_transit() -> void:
	var sim := _warp_sim()
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 3, 1.0))
	_run(sim, 1.9)
	assert_eq(sim.fleets.size(), 1)
	assert_eq(sim.fleets[0].leg, 2, "варп уже позади, летит по ребру 2-3")
	_run(sim, 0.2)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[3].ships, 100.0)


func test_teleport_direct_send_arrives_next_step() -> void:
	var sim := _warp_sim()
	assert_true(sim.cmd_send(1, PackedInt32Array([1]), 2, 1.0))
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[2].ships, 100.0)


func test_cannot_send_into_enemy_teleport_via_warp() -> void:
	var sim := _warp_sim([1, 1, 2, 2])
	assert_false(sim.cmd_send(1, PackedInt32Array([1]), 2, 1.0))
	assert_false(sim.cmd_set_waypoint(1, 1, 2))


func test_partner_lost_in_flight_stops_fleet_at_teleport() -> void:
	var sim := _warp_sim()
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 3, 1.0))
	_run(sim, 0.5)
	sim.stars[2].owner = 2
	_run(sim, 1.0)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[1].ships, 100.0, "флот остался на своём телепорте")
	assert_eq(sim.stars[2].ships, 50.0)


# партнёра захватили в том же шаге, когда флот уже стоит на варпе: возврат, а не атака
func test_warp_into_just_captured_partner_returns_to_source() -> void:
	var sim := _warp_sim()
	_fleet(sim, 1, 10, [1, 2], 0.0)
	sim.stars[2].owner = 2
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[1].ships, 60.0)
	assert_eq(sim.stars[2].ships, 50.0)


# --- ловушка ---

func test_trap_lane_half_speed() -> void:
	var sim := _chain([N, TRAP, N, N])
	assert_eq(Balance.lane_speed_mult(sim.stars[0], sim.stars[1]), 0.5)
	assert_eq(Balance.lane_speed_mult(sim.stars[1], sim.stars[2]), 0.5)
	assert_eq(Balance.lane_speed_mult(sim.stars[2], sim.stars[3]), 1.0)
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 3, 1.0))
	_run(sim, 4.9)  # 2 с + 2 с + 1 с
	assert_eq(sim.fleets.size(), 1)
	_run(sim, 0.2)
	assert_eq(sim.fleets.size(), 0)


func test_trap_leftover_rescaled_on_next_leg() -> void:
	var sim := _chain([TRAP, N, N])
	var fleet := _fleet(sim, 1, 10, [0, 1, 2], 89.5)
	sim.step(Balance.FIXED_DT)  # 0.75 px по вязкому ребру: 0.25 px сверх, на обычном это 0.5 px
	assert_eq(fleet.leg, 1)
	assert_almost_eq(fleet.progress, 0.5, 0.001)


func test_path_time_counts_trap_and_warp() -> void:
	var sim := _chain([N, TRAP, N, N])
	assert_almost_eq(sim.path_time(PackedInt32Array([0, 1, 2, 3])), 5.0, 0.001)
	assert_almost_eq(_warp_sim().path_time(PackedInt32Array([0, 1, 2, 3])), 2.0, 0.001)
	assert_eq(sim.path_time(PackedInt32Array([0])), 0.0)


# --- блокиратор ---

func test_blocker_cycle() -> void:
	var star := StarState.new()
	star.kind = BLOCKER
	assert_true(Balance.blocker_open(star, 0.0))
	assert_true(Balance.blocker_open(star, 14.9))
	assert_false(Balance.blocker_open(star, 15.1))
	assert_false(Balance.blocker_open(star, 22.9))
	assert_true(Balance.blocker_open(star, 23.1))
	star.phase = 15.0
	assert_false(Balance.blocker_open(star, 0.1))
	star.kind = N
	assert_true(Balance.blocker_open(star, 0.1))
	var sim := _chain([N, BLOCKER, N])
	assert_true(sim.lane_open(0, 1))
	sim.elapsed = 16.0
	assert_false(sim.lane_open(0, 1))
	assert_false(sim.lane_open(2, 1))


func test_send_detours_closed_blocker() -> void:
	# короткий путь 0-1-3 через блокиратор, длинный 0-2-3
	var sim := _sim([[1, N, Vector2(0, 0)], [1, BLOCKER, Vector2(90, 0)], [1, N, Vector2(90, 200)],
			[1, N, Vector2(180, 0)]], [[0, 1], [1, 3], [0, 2], [2, 3]])
	assert_eq(sim.path_for(1, 0, 3), PackedInt32Array([0, 1, 3]))
	sim.elapsed = 16.0
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 3, 1.0))
	assert_eq(sim.fleets[0].path, PackedInt32Array([0, 2, 3]))


func test_send_denied_when_only_path_closed() -> void:
	var sim := _chain([N, BLOCKER, N])
	sim.elapsed = 16.0
	assert_false(sim.cmd_send(1, PackedInt32Array([0]), 2, 1.0))
	assert_false(sim.cmd_send(1, PackedInt32Array([1]), 0, 1.0), "с самого блокиратора тоже нельзя")
	assert_eq(sim.stars[0].ships, 50.0)
	assert_eq(sim.moves_of(1), 0)


func test_transit_stops_before_closed_blocker() -> void:
	var sim := _chain([N, N, BLOCKER])
	sim.elapsed = 14.5
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 2, 1.0))
	_run(sim, 1.2)
	assert_eq(sim.fleets.size(), 0)
	assert_eq(sim.stars[1].ships, 100.0)
	assert_eq(sim.stars[2].ships, 50.0)


func test_fleet_already_on_closed_lane_finishes() -> void:
	var sim := _chain([N, BLOCKER])
	sim.elapsed = 14.5
	assert_true(sim.cmd_send(1, PackedInt32Array([0]), 1, 1.0))
	_run(sim, 1.2)
	assert_eq(sim.stars[1].ships, 100.0)


func test_waypoint_waits_while_closed_then_resumes() -> void:
	var sim := _sim([[1, N, Vector2(0, 0)], [1, BLOCKER, Vector2(90, 0)], [2, N, Vector2(500, 500)]],
			[[0, 1]], [], 1.0)
	sim.stars[0].ships = 10.0
	sim.elapsed = 16.0
	assert_true(sim.cmd_set_waypoint(1, 0, 1), "путь есть при открытых блокираторах")
	_run(sim, 6.9)  # 16..22.9: закрыт
	assert_eq(sim.fleets.size(), 0)
	var stored := floorf(sim.stars[0].ships)
	assert_gt(stored, 10.0)
	_run(sim, 0.2)  # 22.9..23.1: открылся в 23, пачка на 23 уходит
	assert_eq(sim.next_fleet_id, 1, "всё накопленное — одним флотом")
	assert_eq(sim.fleets[0].count, int(stored), "уходят и накопленные за время закрытия")
	assert_eq(floori(sim.stars[0].ships), 0)


# --- пульсар ---

func test_pulsar_period_and_phase() -> void:
	var star := StarState.new()
	star.kind = PULSAR
	assert_almost_eq(Balance.pulsar_time_to_pulse(star, 0.0), 20.0, 0.001)
	assert_almost_eq(Balance.pulsar_time_to_pulse(star, 19.0), 1.0, 0.001)
	assert_almost_eq(Balance.pulsar_time_to_pulse(star, 21.0), 19.0, 0.001)
	star.phase = 5.0
	assert_almost_eq(Balance.pulsar_time_to_pulse(star, 0.0), 15.0, 0.001)
	star.kind = N
	assert_eq(Balance.pulsar_time_to_pulse(star, 0.0), INF)

	var sim := _chain([PULSAR, N])
	sim.stars[0].phase = 5.0
	_run(sim, 14.9)
	assert_eq(sim.stars[0].ships, 50.0)
	assert_eq(sim.recent_pulses.size(), 0)
	_run(sim, 0.2)
	assert_eq(sim.stars[0].ships, 35.0)
	assert_eq(sim.recent_pulses.size(), 1)
	assert_eq(sim.recent_pulses[0]["star"], 0)
	assert_almost_eq(sim.recent_pulses[0]["at"] as float, 15.0, 0.02)
	_run(sim, Balance.CLASH_FX_TIME + 0.1)
	assert_eq(sim.recent_pulses.size(), 0)
	assert_eq(sim.stars[0].ships, 35.0, "один импульс за период")
	_run(sim, 20.0)
	assert_eq(sim.stars[0].ships, 25.0)  # 35 - floor(10.5)


func test_pulsar_hits_owner_and_nearby_fleets_only() -> void:
	# 0 — пульсар; 1 в 400 px от него; 2-3 — постороннее ребро рядом
	var sim := _sim([[1, PULSAR, Vector2(0, 0)], [2, N, Vector2(400, 0)], [1, N, Vector2(0, 50)],
			[1, N, Vector2(100, 50)]], [[0, 1], [2, 3]])
	# все на ребре пульсара — одного игрока, чтобы встречный бой не вмешался
	var out := _fleet(sim, 2, 20, [0, 1], 100.0)
	var back := _fleet(sim, 2, 10, [1, 0], 250.0)  # в 150 px от пульсара
	var far := _fleet(sim, 2, 30, [0, 1], 200.0)  # за радиусом
	var other := _fleet(sim, 1, 40, [2, 3], 20.0)  # рядом, но не на ребре пульсара
	sim.elapsed = Balance.PULSAR_PERIOD - Balance.FIXED_DT / 2.0
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.stars[0].ships, 35.0)
	assert_eq(sim.stars[1].ships, 50.0)
	# сумма 30 -> потеря 9, снимаются с крупного
	assert_eq(out.count, 11)
	assert_eq(back.count, 10)
	assert_eq(far.count, 30)
	assert_eq(other.count, 40)


func test_pulsar_loss_floor_and_remove_empty() -> void:
	var sim := _chain([PULSAR, N])
	sim.stars[0].ships = 9.5
	var one := _fleet(sim, 1, 1, [0, 1], 10.0)
	_fleet(sim, 1, 0, [0, 1], 10.0)
	sim.elapsed = Balance.PULSAR_PERIOD - Balance.FIXED_DT / 2.0
	sim.step(Balance.FIXED_DT)
	assert_eq(sim.stars[0].ships, 7.5)  # floor(2.85) = 2
	assert_eq(sim.fleets.size(), 1)
	assert_same(sim.fleets[0], one)
	assert_eq(one.count, 1)


func _pulse_now(sim: Sim) -> void:
	sim.elapsed = Balance.PULSAR_PERIOD - Balance.FIXED_DT / 2.0
	sim.step(Balance.FIXED_DT)


func _counts(sim: Sim) -> Array:
	return sim.fleets.map(func(f: FleetState) -> Array: return [f.id, f.count])


func test_pulsar_stream_of_single_ships_loses_by_sum() -> void:
	var sim := _chain([PULSAR, N])
	for i: int in 10:
		_fleet(sim, 1, 1, [0, 1], 10.0 + i)
	_pulse_now(sim)
	assert_eq(sim.fleets.size(), 7)
	assert_eq(sim.fleets[0].id, 3, "при равенстве гибнут младшие id")


func test_pulsar_single_fleet_loses_share() -> void:
	var sim := _chain([PULSAR, N])
	var fleet := _fleet(sim, 1, 10, [0, 1], 10.0)
	_pulse_now(sim)
	assert_eq(fleet.count, 7)


func test_pulsar_equal_fleets_deterministic() -> void:
	var results: Array = []
	for attempt: int in 2:
		var sim := _chain([PULSAR, N])
		for i: int in 3:
			_fleet(sim, 1, 4, [0, 1], 10.0)
		_pulse_now(sim)
		results.append(_counts(sim))
	assert_eq(results[0], [[0, 3], [1, 3], [2, 3]])
	assert_eq(results[1], results[0])


# --- маршрут и ловушка ---

# 0 — 1(ловушка) — 2(враг) по прямой через 200 px: 8.9 с; обход через 3 длиной 447 px: 5 с
func test_path_detours_trap_when_faster() -> void:
	var sim := _sim([[1, N, Vector2(0, 0)], [1, TRAP, Vector2(200, 0)], [2, N, Vector2(400, 0)],
			[1, N, Vector2(200, 100)]], [[0, 1], [1, 2], [0, 3], [3, 2]])
	assert_eq(sim.path_for(1, 0, 2), PackedInt32Array([0, 3, 2]))


func test_path_goes_through_trap_when_only_way() -> void:
	var sim := _chain([N, TRAP, N])
	assert_eq(sim.path_for(1, 0, 2), PackedInt32Array([0, 1, 2]))


# --- снимок ---

func test_special_stars_snapshot_roundtrip() -> void:
	var specs: Array = [[1, PULSAR, Vector2(0, 0)], [1, TELEPORT, Vector2(90, 0)],
			[1, TELEPORT, Vector2(400, 0)], [2, BLOCKER, Vector2(490, 0)]]
	var sim := _sim(specs, [[0, 1], [2, 3]], [[1, 2]])
	sim.stars[0].phase = 3.5
	sim.elapsed = 16.45
	_run(sim, 0.1)
	assert_eq(sim.recent_pulses.size(), 1)
	var wire := JSON.parse_string(JSON.stringify(sim.to_snapshot(), "", true, true)) as Dictionary
	# у клиента тот же уровень, но без особенностей: всё приходит из снимка
	var plain: Array = specs.map(func(s: Array) -> Array: return [s[0], N, s[2]])
	var client := _sim(plain, [[0, 1], [2, 3]])
	assert_true(client.apply_snapshot(wire))
	for i: int in 4:
		assert_eq(client.stars[i].kind, sim.stars[i].kind)
		assert_eq(client.stars[i].pair, sim.stars[i].pair)
		assert_eq(client.stars[i].phase, sim.stars[i].phase)
	assert_eq(client.path_for(1, 0, 2), PackedInt32Array([0, 1, 2]), "варп восстановлен")
	assert_eq(client.recent_pulses.size(), 1)
	assert_eq(client.recent_pulses[0]["star"], 0)
	assert_almost_eq(client.recent_pulses[0]["at"] as float, sim.recent_pulses[0]["at"] as float, 1e-9)


func test_old_snapshot_without_new_fields_applies() -> void:
	var sim := _chain([PULSAR, N])
	var old := sim.to_snapshot()
	old.erase("pulses")
	for d: Dictionary in old["stars"]:
		for key: String in ["kind", "pair", "phase"]:
			d.erase(key)
	sim.recent_pulses.append({"star": 0, "at": 0.0})
	assert_true(sim.apply_snapshot(old))
	assert_eq(sim.stars[0].kind, PULSAR, "нет поля — остаётся из уровня")
	assert_eq(sim.recent_pulses.size(), 0)


func test_snapshot_with_broken_special_fields_is_rejected() -> void:
	var sim := _chain([N, N])
	for spec: Array in [["kind", "дыра"], ["kind", 1.0], ["pair", "1"], ["phase", []]]:
		var snapshot := sim.to_snapshot()
		snapshot["stars"][0][spec[0]] = spec[1]
		assert_false(sim.apply_snapshot(snapshot), str(spec))
	for bad: Variant in [5.0, [5.0], [{"star": "0", "at": 0.0}], [{"star": 0.0}]]:
		var snapshot := sim.to_snapshot()
		snapshot["pulses"] = bad
		assert_false(sim.apply_snapshot(snapshot), JSON.stringify(bad))


# --- уровень ---

func _level_data(stars: Array, lanes: Array = []) -> Dictionary:
	for i: int in stars.size():
		(stars[i] as Dictionary).merge({"id": i, "pos": [i * 100, 0], "size": "S"})
	return {"players": [{"id": 1}], "stars": stars, "lanes": lanes}


func test_levelio_teleport_pair_must_be_mutual() -> void:
	var good := _level_data([{"kind": "teleport", "pair": 1}, {"kind": "teleport", "pair": 0}])
	var parsed := LevelIO.parse(JSON.stringify(good))
	assert_true(parsed["ok"], str(parsed["errors"]))
	var bad: Array = [
		_level_data([{"kind": "teleport"}]),
		_level_data([{"kind": "teleport", "pair": 7}]),
		_level_data([{"kind": "teleport", "pair": 0}]),
		_level_data([{"kind": "teleport", "pair": 1}, {}]),
		_level_data([{"kind": "teleport", "pair": 1}, {"kind": "teleport", "pair": 2},
				{"kind": "teleport", "pair": 1}]),
		_level_data([{"kind": "pulsar", "pair": 1}, {}]),
		_level_data([{"kind": "teleport", "pair": 1}, {"kind": "teleport", "pair": 0}], [[0, 1]]),
		_level_data([{"kind": "teleport", "pair": "1"}, {"kind": "teleport", "pair": 0}]),
		_level_data([{"kind": "blocker", "phase": "x"}]),
	]
	for data: Dictionary in bad:
		assert_false(LevelIO.parse(JSON.stringify(data))["ok"], JSON.stringify(data["stars"]))


func test_levelio_unknown_kind_rejected() -> void:
	for kind: Variant in ["blackhole", 2]:
		var result := LevelIO.parse(JSON.stringify(_level_data([{"kind": kind}])))
		assert_false(result["ok"], str(kind))
		assert_string_contains("; ".join(result["errors"] as PackedStringArray), str(kind))


func test_old_level_without_kind_loads() -> void:
	var result := LevelIO.parse(JSON.stringify(_level_data([{}])))
	assert_true(result["ok"], str(result["errors"]))
	var star: StarState = (result["level"] as LevelData).stars[0]
	assert_eq(star.kind, N)
	assert_eq(star.pair, -1)
	assert_eq(star.phase, 0.0)


func test_special_test_level_has_every_kind() -> void:
	var result := LevelIO.load_file("res://data/levels/test/special.json")
	assert_true(result["ok"], str(result["errors"]))
	if not result["ok"]:
		return
	var level: LevelData = result["level"]
	for kind: int in StarState.Kind.values():
		assert_true(level.stars.any(func(s: StarState) -> bool: return s.kind == kind), str(kind))
	var copy := LevelIO.parse(LevelIO.to_json(level))
	assert_eq(LevelIO.to_json(copy["level"] as LevelData), LevelIO.to_json(level))
	var sim := Sim.from_level(level)
	_run(sim, 1.0)
