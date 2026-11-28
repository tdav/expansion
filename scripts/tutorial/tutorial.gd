extends Node
## Сцена обучения: обычная игровая сцена на маленьком уровне плюс TutorialController.
## Для шага про особые звёзды партия заменяется на отдельный уровень.

const SCENE := "res://scenes/tutorial/Tutorial.tscn"
const LEVEL := "res://data/tutorial/level.json"
const SPECIAL_LEVEL := "res://data/tutorial/special.json"
const GAME := preload("res://scenes/game/Game.tscn")

var game: Game
var controller: TutorialController


func _ready() -> void:
	_open(LEVEL, 0)


func _open(path: String, first_step: int) -> void:
	var loaded := LevelIO.load_file(path)
	if not loaded["ok"]:
		push_error("Обучение: уровень не загружен: %s" % [loaded["errors"]])
		SceneRouter.goto_menu.call_deferred()
		return
	if game != null:
		remove_child(game)
		game.queue_free()
	game = GAME.instantiate()
	add_child(game)
	# обучение всегда на «Нормальной», выбор игрока сюда не действует
	game.setup(loaded["level"], SceneRouter.Mode.TUTORIAL,
			{"local_player_id": 1, "speed": Balance.GAME_SPEEDS[Balance.GAME_SPEED_DEFAULT]})
	# «Заново» из паузы должно вернуть обучение, а не обычную партию.
	game.restart_sink = SceneRouter.goto_scene.bind(SCENE)
	controller = TutorialController.new(game, first_step)
	controller.step_changed.connect(_on_step_changed)
	game.add_controller(controller)


## Отложенно: сигнал приходит из _process контроллера, который удаляется вместе с партией.
func _on_step_changed(step: int) -> void:
	if step == TutorialController.SPECIAL_STEP:
		_open.call_deferred(SPECIAL_LEVEL, step)
