class_name SlowMo extends Node
## Кратковременное замедление всей игры через Engine.time_scale.
## Длительность считается в реальных секундах; уход узла из дерева возвращает скорость.

const SCALE := 0.5
const DURATION := 1.0

var left: float = 0.0


func _init() -> void:
	# пауза не должна оставить игру замедленной навсегда
	process_mode = Node.PROCESS_MODE_ALWAYS


func start() -> void:
	left = DURATION
	Engine.time_scale = SCALE


func _process(delta: float) -> void:
	if left <= 0.0:
		return
	left -= delta / Engine.time_scale
	if left <= 0.0:
		Engine.time_scale = 1.0


func _exit_tree() -> void:
	if left > 0.0:
		left = 0.0
		Engine.time_scale = 1.0
