class_name GalaxyBackdrop extends ColorRect
## Фон экрана галактики: рисунок спиральной галактики (galaxy_spiral.gdshader), вписанный в овал созвездий.
## Лежит в мире карты под GalaxyView, поэтому движется и масштабируется вместе с камерой, а появляется
## и гаснет вместе с картой под заслонкой экрана.
## Рисунок задан зерном галактики: одно зерно — один рисунок; поворот, закрутка и её направление,
## сдвиг шума — из зерна. Ядро Galaxy и координаты созвездий не меняются.

const SHADER := preload("res://assets/shaders/galaxy_spiral.gdshader")
const PAD := 0.25  # запас вокруг овала в долях полуосей: свечение гаснет за краем точек
const TWIST_MIN := 1.8
const TWIST_MAX := 2.5

var spin: float  # рад
var twist: float  # закрутка рукавов; знак — направление
var offset: Vector2  # сдвиг шума


func _init(galaxy: Galaxy) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var radii := (galaxy.map_size - Vector2.ONE * Galaxy.MARGIN * 2.0) / 2.0
	var half := radii * (1.0 + PAD)
	position = galaxy.map_size / 2.0 - half
	size = half * 2.0
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([galaxy.seed, "spiral"])  # свой поток: не повторяет случайность расстановки созвездий
	spin = rng.randf() * TAU
	twist = rng.randf_range(TWIST_MIN, TWIST_MAX) * (1.0 if rng.randf() < 0.5 else -1.0)
	offset = Vector2(rng.randf(), rng.randf()) * 100.0
	var shader_material := ShaderMaterial.new()
	shader_material.shader = SHADER
	shader_material.set_shader_parameter("rect_size", size)
	shader_material.set_shader_parameter("radii", radii)
	shader_material.set_shader_parameter("spin", spin)
	shader_material.set_shader_parameter("twist", twist)
	shader_material.set_shader_parameter("offset", offset)
	material = shader_material
