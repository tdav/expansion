class_name MenuMap extends Node2D
## Фон главного меню: демо-бой двух ИИ на карте MapGen с медленным параллаксом.

const SEED := 7
const DRIFT := Vector2(40.0, 26.0)
const MARGIN := 1.12  # карта чуть больше экрана, чтобы дрейф не открывал краёв

var background: Background = Background.new()
var world: Node2D = Node2D.new()
var level: LevelData
var time: float = 0.0
var sim: Sim
var command_sink: Callable  # вместе с sim — всё, что AIDriver берёт у «игры»
var fleet_layer: FleetLayer = FleetLayer.new()
var views: Array[StarView] = []


func _ready() -> void:
	var params := MapGen.Params.new()
	params.seed = SEED
	params.star_count = 22
	params.player_count = 2
	params.human_players = 0
	level = MapGen.generate(params)
	sim = Sim.from_level(level)
	command_sink = sim.apply_command

	var palette := Palette.new(SettingsService.colorblind)
	add_child(background)
	add_child(world)
	var lanes := LaneView.new()
	world.add_child(lanes)
	lanes.bind(sim)
	fleet_layer.palette = palette
	world.add_child(fleet_layer)
	fleet_layer.bind(sim)
	for star: StarState in sim.stars:
		var view := StarView.new()
		world.add_child(view)
		view.bind(star, palette)
		views.append(view)
	world.modulate.a = 0.6
	var driver := AIDriver.new()
	add_child(driver)
	driver.setup(self)
	_process(0.0)


func _process(delta: float) -> void:
	time += delta
	sim.step(delta)
	if sim.is_over:
		# заново с начальной расстановки; звёзды обновляются на месте
		sim.apply_snapshot(Sim.from_level(level).to_snapshot())
	for view: StarView in views:
		view.refresh()
	fleet_layer.refresh()
	var screen := get_viewport_rect().size
	var fit := maxf(screen.x / level.size.x, screen.y / level.size.y) * MARGIN
	world.scale = Vector2.ONE * fit
	world.position = (screen - Vector2(level.size) * fit) / 2.0 \
			+ Vector2(sin(time * 0.11), cos(time * 0.08)) * DRIFT
	background.scroll = Vector2(time * 14.0, time * 5.0)
