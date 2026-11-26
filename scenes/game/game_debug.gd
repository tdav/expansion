extends Node
## Ручной запуск без меню: duel.json против лёгкого ИИ.
## Аргумент после «--»: --noai — противник бездействует.

const LEVEL_PATH := "res://data/levels/test/duel.json"
const SCENE := preload("res://scenes/game/Game.tscn")


func _ready() -> void:
	var loaded := LevelIO.load_file(LEVEL_PATH)
	if not loaded["ok"]:
		var label := Label.new()
		label.text = "Ошибка уровня:\n" + "\n".join(loaded["errors"] as PackedStringArray)
		add_child(label)
		return
	var level: LevelData = loaded["level"]
	for player: PlayerState in level.players:
		player.difficulty = PlayerState.Difficulty.EASY
		if OS.get_cmdline_user_args().has("--noai"):
			player.is_ai = false
	var game: Game = SCENE.instantiate()
	game.setup(level, SceneRouter.Mode.RANDOM, {})
	game.restart_sink = func() -> void: get_tree().reload_current_scene()
	game.menu_sink = func() -> void: get_tree().quit()
	add_child(game)
