extends SceneTree
## Бот-прогон: 60 с симуляции duel.json на скорости 1x. W2-A добавит сюда ботов.

const LEVEL_PATH := "res://data/levels/test/duel.json"
const DURATION := 60.0


func _initialize() -> void:
	var result := LevelIO.load_file(LEVEL_PATH)
	if not result["ok"]:
		printerr("BOT RUN FAIL: ", result["errors"])
		quit(1)
		return
	var sim := Sim.from_level(result["level"] as LevelData)
	var steps := roundi(DURATION / Balance.FIXED_DT)
	for i: int in steps:
		sim.step(Balance.FIXED_DT)
	print("BOT RUN OK: steps=%d elapsed=%.1f stars=%d fleets=%d winner=%d" %
		[steps, sim.elapsed, sim.stars.size(), sim.fleets.size(), sim.winner()])
	quit(0)
