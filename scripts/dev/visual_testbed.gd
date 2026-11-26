extends Node2D
## Стенд визуального стиля на duel.json.
## Аргументы после «--»: --colorblind — метки-формы; --perf — замер FPS на 3000 точках и выход.

const PERF_FLEETS := 30
const PERF_SHIPS := 100
const PERF_WARMUP := 2.0
const PERF_TIME := 5.0
const PERF_MIN_FPS := 58.0

var sim: Sim
var fleet_layer: FleetLayer = FleetLayer.new()
var perf: bool = false
var perf_elapsed: float = 0.0
var perf_frames: int = 0
var perf_sampled: float = 0.0
var perf_min_monitor: float = INF


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	perf = args.has("--perf")
	var palette := Palette.new(args.has("--colorblind"))
	var loaded := LevelIO.load_file("res://data/levels/test/duel.json")
	if not loaded["ok"]:
		push_error("duel.json: %s" % [loaded["errors"]])
		get_tree().quit(1)
		return
	var level: LevelData = loaded["level"]
	sim = Sim.from_level(level)

	# id звезды -> [владелец, корабли, апгрейд, уровень]: все владельцы и оба апгрейда
	var setup := {
		0: [1, 64, StarState.Upgrade.PROD, 2], 1: [2, 57, StarState.Upgrade.SHIELD, 2],
		2: [3, 31, StarState.Upgrade.SHIELD, 1], 3: [1, 12, StarState.Upgrade.NONE, 0],
		4: [0, 35, StarState.Upgrade.NONE, 0], 5: [2, 18, StarState.Upgrade.PROD, 1],
		6: [4, 44, StarState.Upgrade.NONE, 0],
	}
	for star: StarState in sim.stars:
		var data: Array = setup[star.id]
		star.owner = data[0]
		star.ships = data[1]
		star.upgrade = data[2]
		star.upgrade_level = data[3]

	var world := Node2D.new()
	var view := get_viewport_rect().size
	var fit := minf(view.x / level.size.x, view.y / level.size.y)
	world.scale = Vector2.ONE * fit
	world.position = (view - Vector2(level.size) * fit) / 2.0
	add_child(Background.new())
	add_child(world)

	var lane_view := LaneView.new()
	world.add_child(lane_view)
	lane_view.bind(sim)
	var positions: Dictionary = {}
	for star: StarState in sim.stars:
		positions[star.id] = star.pos
	var anywhere := func(_id: int) -> bool: return true
	lane_view.highlight_path(sim.graph.shortest_path(0, 5, positions, anywhere), palette.color_of(1))

	# [владелец, откуда, куда, кораблей, доля первого перехода]
	var routes: Array = [[1, 0, 4, 26, 0.55], [2, 1, 4, 48, 0.7], [4, 6, 3, 14, 0.8]]
	if perf:
		routes.clear()
		var lanes := sim.graph.lanes()
		for i: int in PERF_FLEETS:
			var lane := lanes[i % lanes.size()]
			routes.append([i % 4 + 1, lane.x, lane.y, PERF_SHIPS, fposmod(i * 0.37, 1.0)])
	for route: Array in routes:
		var fleet := FleetState.new()
		fleet.id = sim.fleets.size() + 1
		fleet.owner = route[0]
		fleet.path = sim.graph.shortest_path(route[1], route[2], positions, anywhere)
		fleet.count = route[3]
		var from: Vector2 = positions[fleet.path[0]]
		fleet.progress = from.distance_to(positions[fleet.path[1]]) * float(route[4])
		sim.fleets.append(fleet)
	fleet_layer.palette = palette
	world.add_child(fleet_layer)
	fleet_layer.bind(sim)

	for star: StarState in sim.stars:
		var star_view := StarView.new()
		world.add_child(star_view)
		star_view.bind(star, palette)
		star_view.set_selected(star.id == 0)
		star_view.set_hovered(star.id == 5)

	# Образцы всех скинов внизу экрана
	for i: int in Skins.ALL.size():
		var sample := StarState.new()
		sample.pos = Vector2(640.0 + i * 160.0, 990.0)
		sample.size = StarState.Size.M
		sample.owner = 1
		sample.ships = i + 1
		var sample_view := StarView.new()
		sample_view.skin = Skins.ALL[i]
		world.add_child(sample_view)
		sample_view.bind(sample, palette)
		var caption := Label.new()
		caption.text = Skins.ALL[i]
		caption.add_theme_font_override("font", palette.font)
		caption.add_theme_font_size_override("font_size", 18)
		caption.position = sample.pos + Vector2(-60.0, 46.0)
		caption.size = Vector2(120.0, 24.0)
		caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		world.add_child(caption)
	set_process(perf)


## Только замер: гоняет флоты по переходам и копит FPS после прогрева.
func _process(delta: float) -> void:
	if not perf:
		return
	for fleet: FleetState in sim.fleets:
		var from: Vector2 = sim.stars[fleet.path[0]].pos
		var length := from.distance_to(sim.stars[fleet.path[1]].pos)
		fleet.progress = fposmod(fleet.progress + Balance.FLEET_SPEED * delta, length)
	fleet_layer.refresh()
	perf_elapsed += delta
	if perf_elapsed < PERF_WARMUP:
		return
	perf_frames += 1
	perf_sampled += delta
	perf_min_monitor = minf(perf_min_monitor, Performance.get_monitor(Performance.TIME_FPS))
	if perf_sampled < PERF_TIME:
		return
	var average := perf_frames / perf_sampled
	var passed := perf_min_monitor >= PERF_MIN_FPS and average >= PERF_MIN_FPS
	print("PERF %s: точек %d, %.1f с, кадров %d, средний FPS %.1f, минимум Performance.TIME_FPS %.0f (порог %.0f)" % [
			"OK" if passed else "FAIL", fleet_layer.dots_drawn, perf_sampled, perf_frames, average, perf_min_monitor, PERF_MIN_FPS])
	set_process(false)
	get_tree().quit(0 if passed else 1)
