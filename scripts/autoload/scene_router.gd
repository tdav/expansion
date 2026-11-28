extends Node
## Переходы между сценами (автолоад SceneRouter).

enum Mode { CAMPAIGN, RANDOM, NETWORK, TUTORIAL, CONQUEST }  # новые значения — только в конец

const MENU_SCENE := "res://scenes/menus/MainMenu.tscn"
const GAME_SCENE := "res://scenes/game/Game.tscn"

## Корень этой сцены должен иметь setup(level, mode, options). Тесты подменяют на заглушку.
var game_scene: String = GAME_SCENE


func goto_menu() -> void:
	goto_scene(MENU_SCENE)


## options: {"net_role": "host"|"client", ...}
## setup() вызывается, когда сцена уже в дереве и прошла _ready.
func goto_game(level: LevelData, mode: Mode, options: Dictionary = {}) -> void:
	var packed: PackedScene = load(game_scene) if ResourceLoader.exists(game_scene) else null
	var scene: Node = packed.instantiate() if packed != null else null
	if scene == null or not scene.has_method("setup"):
		push_error("SceneRouter: нет игровой сцены с setup(): %s" % game_scene)
		if scene != null:
			scene.free()
		return
	get_tree().paused = false
	get_tree().scene_changed.connect(Callable(scene, "setup").bind(level, mode, options), CONNECT_ONE_SHOT)
	get_tree().change_scene_to_node(scene)


func goto_scene(path: String) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(path)
