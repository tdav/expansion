class_name StarState extends RefCounted
## Состояние звезды. Словарь to_dict() — общий формат для JSON уровня и снимка Sim.

enum Size { S, M, L, XL }
enum Upgrade { NONE, SHIELD, PROD }
enum Kind { NORMAL, PULSAR, TELEPORT, TRAP, BLOCKER }

const SIZE_NAMES: Array[String] = ["S", "M", "L", "XL"]
const UPGRADE_NAMES: Array[String] = ["none", "shield", "prod"]
const KIND_NAMES: Array[String] = ["normal", "pulsar", "teleport", "trap", "blocker"]

var id: int = 0
var pos: Vector2 = Vector2.ZERO
var size: Size = Size.S
var owner: int = 0  # 0 = нейтрал, 1..4
var ships: float = 0.0
var upgrade: Upgrade = Upgrade.NONE
var upgrade_level: int = 0
var switch_ready_at: float = 0.0  # игровое время, с которого апгрейд снова можно перевести
var waypoint_target: int = -1
var name: String = ""
var kind: Kind = Kind.NORMAL
var pair: int = -1  # id парного телепорта; -1 у остальных
var phase: float = 0.0  # сдвиг цикла пульсара и блокиратора, с


func to_dict() -> Dictionary:
	var data := {
		"id": id,
		"pos": [pos.x, pos.y],
		"size": SIZE_NAMES[size],
		"owner": owner,
		"ships": ships,
		"upgrade": UPGRADE_NAMES[upgrade],
		"upgrade_level": upgrade_level,
		"waypoint_target": waypoint_target,
		"name": name,
		"kind": KIND_NAMES[kind],
		"pair": pair,
		"phase": phase,
	}
	# пока апгрейд не переводили, поля нет: файлы уровней остаются прежними
	if switch_ready_at > 0.0:
		data["switch_ready_at"] = switch_ready_at
	return data


## Типы не проверяет: недоверенные данные сначала проходят LevelIO.
static func from_dict(d: Dictionary) -> StarState:
	var s := StarState.new()
	s.id = int(d.get("id", 0))
	var p: Array = d.get("pos", [0, 0])
	s.pos = Vector2(p[0], p[1])
	s.size = maxi(SIZE_NAMES.find(d.get("size", "S")), 0) as Size
	s.owner = int(d.get("owner", 0))
	s.ships = float(d.get("ships", 0))
	s.upgrade = maxi(UPGRADE_NAMES.find(d.get("upgrade", "none")), 0) as Upgrade
	s.upgrade_level = int(d.get("upgrade_level", 0))
	s.switch_ready_at = float(d.get("switch_ready_at", 0))
	s.waypoint_target = int(d.get("waypoint_target", -1))
	s.name = d.get("name", "")
	s.kind = maxi(KIND_NAMES.find(d.get("kind", "normal")), 0) as Kind
	s.pair = int(d.get("pair", -1))
	s.phase = float(d.get("phase", 0))
	return s
