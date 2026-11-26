extends Node
## Сцена обучения: обычная игровая сцена на маленьком уровне плюс TutorialController.

const SCENE := "res://scenes/tutorial/Tutorial.tscn"
const LEVEL := "res://data/tutorial/level.json"
const GAME := preload("res://scenes/game/Game.tscn")

var game: Game
var controller: TutorialController


func _ready() -> void:
	var loaded := LevelIO.load_file(LEVEL)
	if not loaded["ok"]:
		push_error("Обучение: уровень не загружен: %s" % [loaded["errors"]])
		SceneRouter.goto_menu.call_deferred()
		return
	game = GAME.instantiate()
	add_child(game)
	game.setup(loaded["level"], SceneRouter.Mode.TUTORIAL, {"local_player_id": 1})
	# «Заново» из паузы должно вернуть обучение, а не обычную партию.
	game.restart_sink = SceneRouter.goto_scene.bind(SCENE)
	controller = TutorialController.new(game)
	game.add_controller(controller)
