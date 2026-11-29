class_name ProdOrbit extends Node2D
## Спутники производства: по одному на уровень, бегут по круговой орбите с затухающим хвостом.
## Фигура жёсткая, поэтому рисуется только при смене вида, а бег — это поворот узла.

const GAP := 14.0  # px от края звезды до орбиты
const SPEEDS: Array[float] = [0.0, 1.2, 1.9, 3.0]  # рад/с по уровню
const SIZE := 15.0  # px свечения спутника
const TOP_SIZE := 20.0  # на высшем уровне спутники крупнее
const STILL_SCALE := 1.5  # неподвижные спутники упрощённого вида крупнее: на дальнем зуме иначе не видны
const TAIL_LENGTH := 34.0  # px дуги хвоста
const TAIL_DOTS := 10

static var dot: GradientTexture2D

var level: int = 0
var radius: float = 0.0  # радиус орбиты
var color: Color = Color.WHITE
var moving: bool = false
var step_time: float = 0.0  # с с прошлого шага: бег — шагами Palette.ANIM_STEP


func _init() -> void:
	visible = false


func _ready() -> void:
	# движок сам включает _process перед _ready
	set_process(visible and moving)


## Уровень 0 прячет спутники; moving = false — стоят на месте и без хвоста.
func show_for(new_level: int, body_radius: float, body_color: Color, animate: bool) -> void:
	var orbit_radius := body_radius + GAP
	var tint := body_color.lightened(0.5)
	if new_level != level or orbit_radius != radius or tint != color or animate != moving:
		level = new_level
		radius = orbit_radius
		color = tint
		moving = animate
		queue_redraw()
	visible = level > 0
	set_process(visible and moving)


## Места спутников до поворота узла: равномерно по орбите.
func positions() -> PackedVector2Array:
	var points := PackedVector2Array()
	for i: int in level:
		points.append(Vector2.from_angle(TAU * i / level) * radius)
	return points


func _process(delta: float) -> void:
	step_time += delta
	if step_time < Palette.ANIM_STEP:
		return
	rotation = fposmod(rotation + SPEEDS[level] * step_time, TAU)
	step_time = 0.0


func _draw() -> void:
	if level <= 0:
		return
	if dot == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.3, 0.55, 1.0])
		gradient.colors = PackedColorArray([Color.WHITE, Color(1.0, 1.0, 1.0, 0.95), Color(1.0, 1.0, 1.0, 0.3),
				Color(1.0, 1.0, 1.0, 0.0)])
		dot = GradientTexture2D.new()
		dot.gradient = gradient
		dot.fill = GradientTexture2D.FILL_RADIAL
		dot.fill_from = Vector2(0.5, 0.5)
		dot.fill_to = Vector2(1.0, 0.5)
		dot.width = 32
		dot.height = 32
	var top := level >= Balance.UPGRADE_COST.size() - 1
	var size := (TOP_SIZE if top else SIZE) * (1.0 if moving else STILL_SCALE)
	# высший уровень: тонкая сплошная орбита
	if top:
		draw_circle(Vector2.ZERO, radius, Color(color, 0.45), false, 1.5, true)
	for point: Vector2 in positions():
		if moving:
			# от конца хвоста к голове: ближние точки ложатся сверху
			for k: int in range(TAIL_DOTS, 0, -1):
				var far := float(k) / (TAIL_DOTS + 1)
				var at := point.rotated(-far * TAIL_LENGTH / radius)
				var width := size * (1.0 - far * 0.6)
				draw_texture_rect(dot, Rect2(at - Vector2.ONE * width / 2.0, Vector2.ONE * width), false,
						Color(color, 0.7 * (1.0 - far)))
		# ядро — тем же квадом, что и свечение: иная фигура разорвала бы батч и стоила кадров
		draw_texture_rect(dot, Rect2(point - Vector2.ONE * size * 0.75, Vector2.ONE * size * 1.5), false, color)
		draw_texture_rect(dot, Rect2(point - Vector2.ONE * size * 0.4, Vector2.ONE * size * 0.8), false,
				color.lightened(0.7))
