extends GutTest
## Аномалии (дизайн §5.3): появление и срок жизни, бонус первому флоту, снимок.
## Карта: 0 — игрок 1, 1 — игрок 2, 2 — нейтрал; рёбра 0-2 (400 px) и 2-1 (400 px).

const LEVEL := """{"players":[{"id":1,"ai":false},{"id":2,"ai":false}],
"stars":[{"id":0,"pos":[0,0],"size":"S","owner":1,"ships":40},
{"id":1,"pos":[800,0],"size":"S","owner":2,"ships":40},
{"id":2,"pos":[400,0],"size":"S","owner":0,"ships":50}],
"lanes":[[0,2],[1,2]],
"anomalies":[{"pos":[200,30],"spawn_at":1,"duration":10,"effect":"bonus_ships","amount":15}]}"""

var sim: Sim


func before_each() -> void:
	sim = Sim.from_level(LevelIO.parse(LEVEL)["level"])


func _run(seconds: float) -> void:
	var until := sim.elapsed + seconds
	while sim.elapsed < until - 1e-6:
		sim.step(Balance.FIXED_DT)


func test_anomaly_sits_on_nearest_lane() -> void:
	var anomaly := sim.anomalies[0]
	assert_eq(anomaly.lane, Vector2i(0, 2))
	assert_almost_eq(anomaly.pos, Vector2(200, 0), Vector2.ONE * 0.01)


func test_anomaly_spawns_and_expires() -> void:
	var anomaly := sim.anomalies[0]
	assert_false(anomaly.is_active(0.5))
	assert_true(anomaly.is_active(1.0))
	assert_almost_eq(anomaly.time_left(4.0), 7.0, 0.001)
	assert_false(anomaly.is_active(11.0))


func test_first_fleet_through_gets_bonus_once() -> void:
	_run(1.5)
	sim.cmd_send(1, PackedInt32Array([0]), 2, 0.25)
	var first := sim.fleets[0]
	var sent := first.count
	sim.cmd_send(1, PackedInt32Array([0]), 2, 0.25)
	var second := sim.fleets[1]
	var second_sent := second.count
	_run(3.0)  # 270 px — точка на 200 px пройдена
	assert_eq(first.count, sent + 15)
	assert_eq(second.count, second_sent)
	assert_eq(sim.anomalies[0].taken_by, 1)
	assert_false(sim.anomalies[0].is_active(sim.elapsed))


func test_fleet_from_other_end_gets_bonus() -> void:
	sim.star_by_id(2).owner = 2
	_run(1.5)
	sim.cmd_send(2, PackedInt32Array([2]), 0, 0.5)
	var sent := sim.fleets[0].count
	_run(1.0)  # 90 px от звезды 2 — до точки ещё далеко
	assert_eq(sim.fleets[0].count, sent)
	_run(2.0)
	assert_eq(sim.fleets[0].count, sent + 15)


func test_no_bonus_before_spawn_or_after_expiry() -> void:
	sim.anomalies[0].spawn_at = 100.0
	sim.cmd_send(1, PackedInt32Array([0]), 2, 0.25)
	_run(3.0)
	assert_eq(sim.anomalies[0].taken_by, 0)
	sim.anomalies[0].spawn_at = 0.0
	sim.anomalies[0].duration = 1.0
	sim.cmd_send(1, PackedInt32Array([0]), 2, 0.25)
	_run(3.0)
	assert_eq(sim.anomalies[0].taken_by, 0)


## Флот летит транзитом через свою звезду: проверяется каждое ребро пути.
func test_bonus_on_second_leg_of_transit() -> void:
	sim.star_by_id(2).owner = 1
	var anomaly := sim.anomalies[0]
	anomaly.lane = Vector2i(1, 2)
	anomaly.pos = Vector2(600, 0)
	anomaly.spawn_at = 0.0
	anomaly.duration = 100.0
	sim.cmd_send(1, PackedInt32Array([0]), 1, 0.5)
	var sent := sim.fleets[0].count
	_run(7.0)  # 630 px: 400 по первому ребру и 230 по второму
	assert_eq(sim.fleets[0].count, sent + 15)


func test_anomaly_in_snapshot() -> void:
	_run(1.5)
	sim.cmd_send(1, PackedInt32Array([0]), 2, 0.5)
	_run(3.0)
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(sim.to_snapshot()))
	var client := Sim.from_level(LevelIO.parse(LEVEL)["level"])
	client.apply_snapshot(snapshot)
	assert_eq(client.anomalies.size(), 1)
	assert_eq(client.anomalies[0].to_dict(), sim.anomalies[0].to_dict())
	assert_eq(client.anomalies[0].taken_by, 1)


func test_broken_entries_are_skipped() -> void:
	var level: LevelData = LevelIO.parse(LEVEL)["level"]
	level.anomalies.assign([{}, {"pos": "x", "spawn_at": 1.0, "duration": 5.0, "amount": 5.0},
		{"pos": [1.0, 1.0], "spawn_at": 1.0, "duration": 0.0, "amount": 5.0},
		{"pos": [1.0, 1.0], "spawn_at": 1.0, "duration": 5.0, "amount": 5.0, "effect": "black_star"}])
	assert_eq(Sim.from_level(level).anomalies.size(), 0)
