extends "res://tools/perf_polish.gd"
## Замер FPS как perf_polish (60 звёзд, 4 ИИ, 3000+ кораблей), но с 20 особыми звёздами.
##   godot --path . -s tools/run_node.gd -- res://tools/perf_special.gd


func _start_game() -> void:
	super()
	var sim := game.sim
	var plain: Array = sim.stars.filter(func(s: StarState) -> bool: return s.owner == 0)
	var made := 0
	var lonely: StarState = null
	for i: int in range(0, plain.size(), 2):
		if made >= 20:
			break
		var star: StarState = plain[i]
		var kind: StarState.Kind = [StarState.Kind.PULSAR, StarState.Kind.TRAP, StarState.Kind.BLOCKER,
				StarState.Kind.TELEPORT][made % 4]
		if kind == StarState.Kind.TELEPORT:
			if lonely == null:
				lonely = star
				star.kind = kind
			elif not sim.graph.neighbors(lonely.id).has(star.id):
				star.kind = kind
				star.pair = lonely.id
				lonely.pair = star.id
				lonely = null
		else:
			star.kind = kind
		star.phase = made * 1.7
		made += 1
	if lonely != null:
		lonely.kind = StarState.Kind.NORMAL
	sim._link_warps()
	_line("особых звёзд %d, телепорт-пар %d" % [sim.stars.filter(
			func(s: StarState) -> bool: return s.kind != StarState.Kind.NORMAL).size(), sim.graph.warps.size() / 2])
