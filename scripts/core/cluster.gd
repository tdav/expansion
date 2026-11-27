class_name Cluster extends RefCounted
## Кластер звёзд: плотная группа, связанная с остальной картой одним-двумя рёбрами (входами).
## Владелец всех его звёзд получает прибавку производства (Balance.CLUSTER_PROD_BONUS).
## В партии не меняется: владелец бонуса вычисляется по owner звёзд (Sim.cluster_owner).

var id: int = 0
var stars: PackedInt32Array = PackedInt32Array()
var entries: Array[Vector2i] = []  # рёбра наружу


## Рёбра, у которых внутри star_ids ровно один конец.
static func boundary(star_ids: PackedInt32Array, lanes: Array[Vector2i]) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for lane: Vector2i in lanes:
		if star_ids.has(lane.x) != star_ids.has(lane.y):
			result.append(lane)
	return result


## Звёзды кластера, из которых есть ребро наружу.
func entry_stars() -> PackedInt32Array:
	var result := PackedInt32Array()
	for lane: Vector2i in entries:
		var inner := lane.x if stars.has(lane.x) else lane.y
		if not result.has(inner):
			result.append(inner)
	return result


## Поля уже проверены LevelIO.
static func from_dict(d: Dictionary) -> Cluster:
	var cluster := Cluster.new()
	cluster.id = int(d["id"])
	cluster.stars = PackedInt32Array(d["stars"] as Array)
	for lane: Array in d["entries"]:
		cluster.entries.append(Vector2i(int(lane[0]), int(lane[1])))
	return cluster


func to_dict() -> Dictionary:
	return {"id": id, "stars": Array(stars),
			"entries": entries.map(func(l: Vector2i) -> Array: return [l.x, l.y])}
