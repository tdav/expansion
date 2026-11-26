class_name FleetState extends RefCounted
## Состояние флота в полёте.

var id: int = 0
var owner: int = 0
var count: int = 0
var path: PackedInt32Array = PackedInt32Array()  # id звёзд; path[0] — источник, path[-1] — цель
var leg: int = 0  # индекс начала текущего ребра в path
var progress: float = 0.0  # пройдено px по текущему ребру


func to_dict() -> Dictionary:
	return {
		"id": id,
		"owner": owner,
		"count": count,
		"path": Array(path),
		"leg": leg,
		"progress": progress,
	}


static func from_dict(d: Dictionary) -> FleetState:
	var f := FleetState.new()
	f.id = int(d.get("id", 0))
	f.owner = int(d.get("owner", 0))
	f.count = int(d.get("count", 0))
	f.path = PackedInt32Array(d.get("path", []) as Array)
	f.leg = int(d.get("leg", 0))
	f.progress = float(d.get("progress", 0))
	return f
