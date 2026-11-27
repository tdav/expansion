class_name LevelData extends RefCounted
## Описание уровня (формат JSON — см. LevelIO).

var id: String = ""
var name: String = ""
var size: Vector2i = Vector2i(1920, 1080)
@warning_ignore("shadowed_global_identifier")
var seed: int = 0
var players: Array[PlayerState] = []
var stars: Array[StarState] = []
var lanes: Array[Vector2i] = []
var clusters: Array[Cluster] = []
## {"pos":[x,y],"spawn_at":s,"duration":s,"effect":"bonus_ships","amount":n}; числа — float
var anomalies: Array[Dictionary] = []
## {"time_s": int, "max_moves": int}
var challenges: Dictionary = {}
