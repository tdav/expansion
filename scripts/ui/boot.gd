extends Node
## Главная сцена проекта: сразу переходит в главное меню.


func _ready() -> void:
	SceneRouter.goto_menu.call_deferred()
