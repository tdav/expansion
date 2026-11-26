class_name Anomaly extends RefCounted
## Аномалия на ребре (дизайн §5.3): появляется в spawn_at, живёт duration; первый флот,
## пролетевший через её точку, получает amount кораблей. Время — игровое (Sim.elapsed),
## поэтому отдельного шага у аномалии нет: активность вычисляется.

const EFFECT := "bonus_ships"
const END_MARGIN := 0.15  # доля ребра от концов: точка не прячется под звездой

var pos: Vector2 = Vector2.ZERO  # точка на ребре
var lane: Vector2i = Vector2i.ZERO  # (a, b), a < b
var spawn_at: float = 0.0
var duration: float = 0.0
var amount: int = 0
var taken_by: int = 0  # id игрока, забравшего бонус; 0 — ещё никто


func is_active(time: float) -> bool:
	return taken_by == 0 and time >= spawn_at and time < spawn_at + duration


func time_left(time: float) -> float:
	return maxf(spawn_at + duration - time, 0.0)


## Аномалии уровня садятся на ближайшее к pos ребро. Негодные записи пропускаются:
## LevelIO проверяет только то, что это объекты.
static func from_level(level: LevelData) -> Array[Anomaly]:
	var positions: Dictionary = {}
	for star: StarState in level.stars:
		positions[star.id] = star.pos
	var result: Array[Anomaly] = []
	for entry: Dictionary in level.anomalies:
		var point: Variant = entry.get("pos")
		if not LevelIO.is_point(point) or entry.get("effect", EFFECT) != EFFECT:
			continue
		if not ["spawn_at", "duration", "amount"].all(
				func(key: String) -> bool: return LevelIO.is_number(entry.get(key))):
			continue
		if float(entry["duration"]) <= 0.0 or int(entry["amount"]) < 1:
			continue
		var wanted := Vector2(float(point[0]), float(point[1]))
		var anomaly := Anomaly.new()
		var best := INF
		for pair: Vector2i in level.lanes:
			var from: Vector2 = positions[pair.x]
			var to: Vector2 = positions[pair.y]
			var distance := Geometry2D.get_closest_point_to_segment(wanted, from, to).distance_squared_to(wanted)
			if distance < best:
				best = distance
				anomaly.lane = pair
				var along := (wanted - from).dot(to - from) / maxf(from.distance_squared_to(to), 1.0)
				anomaly.pos = from.lerp(to, clampf(along, END_MARGIN, 1.0 - END_MARGIN))
		if best == INF:
			continue
		anomaly.spawn_at = float(entry["spawn_at"])
		anomaly.duration = float(entry["duration"])
		anomaly.amount = int(entry["amount"])
		result.append(anomaly)
	return result


## Флот прошёл по ребру from → to участок (before, after] px: отдаёт бонус, если точка внутри.
static func pass_fleet(anomalies: Array[Anomaly], fleet: FleetState, from: StarState, to: StarState,
		before: float, after: float, time: float) -> void:
	var travelled := Vector2i(mini(from.id, to.id), maxi(from.id, to.id))
	for anomaly: Anomaly in anomalies:
		if anomaly.lane != travelled or not anomaly.is_active(time):
			continue
		var offset := from.pos.distance_to(anomaly.pos)
		if before < offset and offset <= after:
			fleet.count += anomaly.amount
			anomaly.taken_by = fleet.owner


func to_dict() -> Dictionary:
	return {"pos": [pos.x, pos.y], "lane": [lane.x, lane.y], "spawn_at": spawn_at,
			"duration": duration, "amount": amount, "taken_by": taken_by}


static func from_dict(d: Dictionary) -> Anomaly:
	var anomaly := Anomaly.new()
	anomaly.pos = Vector2(float(d["pos"][0]), float(d["pos"][1]))
	anomaly.lane = Vector2i(int(d["lane"][0]), int(d["lane"][1]))
	anomaly.spawn_at = float(d["spawn_at"])
	anomaly.duration = float(d["duration"])
	anomaly.amount = int(d["amount"])
	anomaly.taken_by = int(d["taken_by"])
	return anomaly
