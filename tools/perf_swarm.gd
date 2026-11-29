extends "res://tools/perf_waypoints.gd"
## Цена роя флотов при больших потоках: как perf_waypoints, но в партии держится PROF_SHIPS кораблей,
## и раз в 10 с печатается строка PROF (время шага, видов, роя; FPS, флоты, точки). Лог — build/perf_polish.log.
##   $env:PERF_VSYNC='off'; $env:PERF_WP='on'; $env:PERF_ZOOM='0.6'; $env:PROF_SHIPS='20000'
##   godot --path . --resolution 1600x900 -s tools/run_node.gd -- res://tools/perf_swarm.gd
## PROF_SHOT=res://docs/shots/swarm/swarm_1600.png — в конце замера сохранить кадр.

const PRINT_EVERY := 10.0

var t_adv: int = 0
var t_view: int = 0
var t_fleet: int = 0
var n: int = 0
var next_print: float = PRINT_EVERY


func _process(delta: float) -> void:
	if game != null and is_instance_valid(game) and game.sim != null:
		var want := OS.get_environment("PROF_SHIPS").to_int()
		if _ships() < want:
			_top_up(want + 400 - _ships())
		# Кадр ведём сами, чтобы разнести время; рой считается ровно один раз за кадр:
		# внутри refresh_views у слоя нет sim, и его refresh() сразу выходит
		game.set_process(false)
		var layer: FleetLayer = game.fleet_layer
		var a := Time.get_ticks_usec()
		game.advance(delta)
		var b := Time.get_ticks_usec()
		layer.sim = null
		game.refresh_views(delta)
		layer.sim = game.sim
		var c := Time.get_ticks_usec()
		layer.refresh()
		var d := Time.get_ticks_usec()
		t_adv += b - a
		t_view += d - b
		t_fleet += d - c
		n += 1
	# то же время, что увидит perf_polish в этом кадре: строка t=60 успевает до итога
	var t := time + delta - WARMUP
	if t < 0.0:
		t_adv = 0
		t_view = 0
		t_fleet = 0
		n = 0
	elif t >= next_print and n > 0:
		next_print += PRINT_EVERY
		_line("PROF t=%.0f advance %.2f  views(всё) %.2f  из них рой %.2f мс  FPS %.0f  флотов %d  точек %d  draw %d" % [
				t, t_adv / 1000.0 / n, t_view / 1000.0 / n, t_fleet / 1000.0 / n,
				Performance.get_monitor(Performance.TIME_FPS), game.sim.fleets.size(), game.fleet_layer.dots_drawn,
				int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))])
		t_adv = 0
		t_view = 0
		t_fleet = 0
		n = 0
		# PROF_SHOT=res://docs/shots/swarm/<файл>.png — снимок прошлого кадра в конце замера (самый крупный бой)
		var shot := OS.get_environment("PROF_SHOT")
		if shot != "" and t >= SAMPLE:
			_line("снимок %s: %s" % [shot, error_string(get_viewport().get_texture().get_image().save_png(shot))])
	super(delta)
