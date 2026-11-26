class_name MenuMap extends Node2D
## Фон главного меню: статичная карта MapGen с медленным параллаксом, без боя.
## ponytail: когда будет AIDriver (W3-B), заменить на демо-бой двух ИИ.

const SEED := 7
const DRIFT := Vector2(40.0, 26.0)
const MARGIN := 1.12  # карта чуть больше экрана, чтобы дрейф не открывал краёв

var background: Background = Background.new()
var world: Node2D = Node2D.new()
var level: LevelData
var time: float = 0.0


func _ready() -> void:
	var params := MapGen.Params.new()
	params.seed = SEED
	params.star_count = 22
	params.player_count = 4
	params.human_players = 0
	level = MapGen.generate(params)
	# Раздаём игрокам соседние со стартами звёзды, чтобы карта выглядела как идущая партия.
	var starts: Array[StarState] = []
	for star: StarState in level.stars:
		if star.owner != 0:
			starts.append(star)
	for star: StarState in level.stars:
		for start: StarState in starts:
			if star.owner == 0 and star.pos.distance_to(start.pos) < 330.0:
				star.owner = start.owner

	var palette := Palette.new(SettingsService.colorblind)
	add_child(background)
	add_child(world)
	var lanes := LaneView.new()
	world.add_child(lanes)
	lanes.bind(Sim.from_level(level))
	for star: StarState in level.stars:
		var view := StarView.new()
		world.add_child(view)
		view.bind(star, palette)
	world.modulate.a = 0.6
	_process(0.0)


func _process(delta: float) -> void:
	time += delta
	var screen := get_viewport_rect().size
	var fit := maxf(screen.x / level.size.x, screen.y / level.size.y) * MARGIN
	world.scale = Vector2.ONE * fit
	world.position = (screen - Vector2(level.size) * fit) / 2.0 \
			+ Vector2(sin(time * 0.11), cos(time * 0.08)) * DRIFT
	background.scroll = Vector2(time * 14.0, time * 5.0)
