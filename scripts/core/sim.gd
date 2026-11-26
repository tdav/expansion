class_name Sim extends RefCounted
## Симуляция партии. W1 фиксирует API (тела — заглушки), реализует W2-A.
##
## Команды apply_command:
##   {"t":"send","p":1,"src":[0,2],"dst":3,"pct":1.0}   -> cmd_send
##   {"t":"wp","p":1,"src":0,"dst":3}                   -> cmd_set_waypoint
##   {"t":"wpc","p":1,"src":0}                          -> cmd_clear_waypoint
##   {"t":"up","p":1,"s":2,"k":1}                       -> cmd_upgrade (k — StarState.Upgrade)
## После JSON все числа в команде — float: приводить через int()/float().
##
## Снимок: {"v":1,"t":elapsed,"stars":[StarState.to_dict()],"fleets":[FleetState.to_dict()],
##          "players":[PlayerState.to_dict()],"moves":{"1":n}} — ключи moves строковые (JSON).

@warning_ignore("unused_signal")
signal star_captured(star_id: int, old_owner: int, new_owner: int)
@warning_ignore("unused_signal")
signal fleet_launched(fleet_id: int)
@warning_ignore("unused_signal")
signal game_over(winner_id: int)  # -1 = нет победителя (все проиграли)

var stars: Array[StarState] = []
var fleets: Array[FleetState] = []
var players: Array[PlayerState] = []
var graph: StarGraph = StarGraph.new()
var game_speed: float = 1.0
var paused: bool = false
var elapsed: float = 0.0


## Копирует состояние уровня: партия не меняет LevelData.
static func from_level(level: LevelData) -> Sim:
	var sim := Sim.new()
	for star: StarState in level.stars:
		sim.stars.append(StarState.from_dict(star.to_dict()))
	for player: PlayerState in level.players:
		sim.players.append(PlayerState.from_dict(player.to_dict()))
	for lane: Vector2i in level.lanes:
		sim.graph.add_lane(lane.x, lane.y)
	return sim


@warning_ignore("unused_parameter")
func step(dt: float) -> void:
	pass


@warning_ignore("unused_parameter")
func cmd_send(player_id: int, src_ids: PackedInt32Array, dst: int, pct: float) -> bool:
	return false


@warning_ignore("unused_parameter")
func cmd_set_waypoint(player_id: int, src: int, dst: int) -> bool:
	return false


@warning_ignore("unused_parameter")
func cmd_clear_waypoint(player_id: int, src: int) -> bool:
	return false


@warning_ignore("unused_parameter")
func cmd_upgrade(player_id: int, star_id: int, kind: StarState.Upgrade) -> bool:
	return false


@warning_ignore("unused_parameter")
func apply_command(cmd: Dictionary) -> bool:
	return false


@warning_ignore("unused_parameter")
func path_for(player_id: int, src: int, dst: int) -> PackedInt32Array:
	return PackedInt32Array()


@warning_ignore("unused_parameter")
func moves_of(player_id: int) -> int:
	return 0


## Есть звёзды или флоты.
@warning_ignore("unused_parameter")
func is_alive(player_id: int) -> bool:
	return false


## id победителя; -1, пока партия идёт.
func winner() -> int:
	return -1


func to_snapshot() -> Dictionary:
	return {}


@warning_ignore("unused_parameter")
func apply_snapshot(s: Dictionary) -> void:
	pass
