class_name AIDriver extends Node
## Ведёт всех ИИ-игроков партии: Game.add_controller(driver), затем driver.setup(game).
## В сетевой партии драйвер добавляет только хост.

# Object, а не Game: от игры нужны только поля sim и command_sink
var game: Object
var bots: Array[AI] = []


## Повторный вызов пересоздаёт ботов (например, ушедший сетевой игрок стал ИИ).
func setup(target: Object) -> void:
	game = target
	bots.clear()
	var sim: Sim = game.get("sim")
	for player: PlayerState in sim.players:
		if player.is_ai:
			bots.append(AI.new(player.id, player.difficulty, player.aggression, player.id))


func _process(delta: float) -> void:
	if game == null:
		return
	var sim: Sim = game.get("sim")
	if sim.paused or sim.is_over:
		return
	var sink: Callable = game.get("command_sink")
	for bot: AI in bots:
		for command: Dictionary in bot.think(sim, delta * sim.game_speed):
			sink.call(command)
