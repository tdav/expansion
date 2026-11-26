extends Node
## Заглушка игровой сцены для test_scene_router: запоминает вызов setup.

var calls: int = 0
var ready_before_setup: bool = false
var level: LevelData
var mode: int = -1
var options: Dictionary = {}


func setup(game_level: LevelData, game_mode: SceneRouter.Mode, game_options: Dictionary) -> void:
	calls += 1
	ready_before_setup = is_node_ready()
	level = game_level
	mode = game_mode
	options = game_options
