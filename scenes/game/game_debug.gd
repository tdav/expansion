extends Node
## Ручной запуск без меню: duel.json против тупого бота из tools/bot_run.gd.
## Аргумент после «--»: --nobot — противник бездействует.

const LEVEL_PATH := "res://data/levels/test/duel.json"
const BOT_SCRIPT := "res://tools/bot_run.gd"
const SCENE := preload("res://scenes/game/Game.tscn")


## Временный контроллер до ИИ из W3-B: раз в 2 с игрового времени вызывает act() бота.
class BotController extends Node:
	const PERIOD := 2.0

	var game: Game
	var bot: RefCounted
	var next_act: float = PERIOD

	func _process(_delta: float) -> void:
		if game.sim.elapsed < next_act:
			return
		next_act = game.sim.elapsed + PERIOD
		for player: PlayerState in game.sim.players:
			if player.id != game.local_player_id:
				bot.call("act", game.sim, player.id)


func _ready() -> void:
	var loaded := LevelIO.load_file(LEVEL_PATH)
	if not loaded["ok"]:
		var label := Label.new()
		label.text = "Ошибка уровня:\n" + "\n".join(loaded["errors"] as PackedStringArray)
		add_child(label)
		return
	var game: Game = SCENE.instantiate()
	game.setup(loaded["level"], SceneRouter.Mode.RANDOM, {})
	game.restart_sink = func() -> void: get_tree().reload_current_scene()
	game.menu_sink = func() -> void: get_tree().quit()
	add_child(game)
	if OS.get_cmdline_user_args().has("--nobot"):
		return
	# bot_run.gd — это SceneTree; берём из него только act(), не создавая второе дерево
	var source := FileAccess.get_file_as_string(BOT_SCRIPT)
	var script := GDScript.new()
	script.source_code = "extends RefCounted\n\n" + source.substr(source.find("func act("))
	if script.reload() != OK:
		push_error("не удалось собрать бота из " + BOT_SCRIPT)
		return
	var controller := BotController.new()
	controller.game = game
	controller.bot = script.new()
	game.add_controller(controller)
