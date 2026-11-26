extends Node
## Переходы между сценами (автолоад SceneRouter). Заглушка W1, реализует W3-C.

enum Mode { CAMPAIGN, RANDOM, NETWORK, TUTORIAL }


func goto_menu() -> void:
	pass


## options: {"net_role": "host"|"client", ...}
@warning_ignore("unused_parameter")
func goto_game(level: LevelData, mode: Mode, options: Dictionary = {}) -> void:
	pass


func goto_scene(path: String) -> void:
	get_tree().change_scene_to_file(path)
