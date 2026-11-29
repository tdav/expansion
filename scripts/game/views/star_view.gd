class_name StarView extends Node2D
## Звезда: неоновый контур цвета владельца, свечение, число кораблей, апгрейды, выделение.

const RADII: Array[float] = [26.0, 34.0, 43.0, 54.0]  # радиус тела по StarState.Size
const GLOW_SCALE := 2.5  # половина квада свечения в радиусах звезды
const GLOW_SHADER := preload("res://assets/shaders/star_glow.gdshader")
const BODY_COLOR := Color(0.035, 0.047, 0.09, 0.94)
const FLASH_TIME := 0.3
const FLASH_MIX := 0.75  # сквозь вспышку виден переход к цвету нового владельца
const BLINK_TIME := 0.6  # три мигания числа при отказе
const HOVER_TIME := 0.12
## Упрощённый вид: на карте больше LOD_STARS звёзд при зуме меньше LOD_ZOOM детали всё равно
## не разглядеть, а полный вид сотен звёзд не укладывается в кадр.
const LOD_STARS := 100
const LOD_ZOOM := 0.6
const LOD_SIZE := 128  # px текстуры упрощённой звезды
const LOD_EDGE := 0.82  # доля половины текстуры, где проходит обод; дальше — мягкий ореол

static var lod_texture: ImageTexture

var star: StarState
var palette: Palette
var skin: StringName = &"default":
	set(value):
		skin = value
		queue_redraw()

var selected: bool = false
var hovered: bool = false
var flash_color: Color = Color.WHITE
var flash_left: float = 0.0
var pulse: float = 0.0
var anim_time: float = 0.0  # с с прошлого шага неинтерактивных анимаций
var blink_left: float = 0.0
var hover_mix: float = 0.0  # 0..1, плавное появление обводки наведения
var shown_owner: int = -1
var old_color: Color = Color.WHITE
var shift_left: float = 0.0  # остаток перехода цвета после смены владельца
var glow: MeshInstance2D = MeshInstance2D.new()
var glow_material: ShaderMaterial = ShaderMaterial.new()
var simple: bool = false  # упрощённый вид, задаёт Game по зуму
var orbit: ProdOrbit = ProdOrbit.new()  # спутники производства
var fogged: bool = false  # в тумане: звезду видели раньше, а сейчас нет
var known_owner: int = 0  # владелец, каким его видели; действует только при fogged
var team: int = 0  # команда показанного владельца, задаёт Game; 0 — метки нет
var shown: Array = []  # то, что уже нарисовано: без изменений перерисовывать нечего


func _init() -> void:
	glow_material.shader = GLOW_SHADER
	glow.mesh = QuadMesh.new()
	glow.material = glow_material
	glow.show_behind_parent = true
	add_child(glow)
	add_child(orbit)
	set_process(false)


func _enter_tree() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func bind(star_state: StarState, view_palette: Palette) -> void:
	star = star_state
	orbit.rotation = fposmod(star.id * 2.4, TAU)  # соседние звёзды крутятся не в такт
	palette = view_palette
	refresh()


func refresh() -> void:
	if star == null:
		return
	var state: Array = [star.pos, star.size, star.owner, floori(star.ships), star.upgrade, star.upgrade_level,
			star.kind, skin, selected, hovered, flash_left, shift_left, simple, fogged, team]
	if fogged:
		# что происходит на звезде сейчас, не видно: изменения не должны её перерисовывать
		state = [star.pos, star.size, known_owner, star.kind, skin, selected, hovered, flash_left, shift_left, simple,
				fogged, team]
	if state == shown:
		return
	shown = state
	glow.visible = not simple
	position = star.pos
	var radius := RADII[star.size]
	(glow.mesh as QuadMesh).size = Vector2.ONE * radius * GLOW_SCALE * 2.0
	if shown_owner != owner_shown():
		if shown_owner != -1:
			old_color = palette.color_of(shown_owner)
			shift_left = FLASH_TIME
			set_process(true)
		shown_owner = owner_shown()
	var flash_mix := flash_left / FLASH_TIME
	glow_material.set_shader_parameter("glow_color", body_color())
	var base := 0.45 if owner_shown() == 0 else 1.0
	glow_material.set_shader_parameter("intensity", base + flash_mix * 1.2 + (0.6 if hovered else (0.35 if selected else 0.0)))
	glow_material.set_shader_parameter("body_ratio", 1.0 / GLOW_SCALE)
	# апгрейд в тумане скрыт; в упрощённом виде спутники стоят
	orbit.show_for(star.upgrade_level if star.upgrade == StarState.Upgrade.PROD and not fogged else 0,
			radius, body_color(), not simple)
	queue_redraw()


## Владелец на экране: в тумане — последний известный.
func owner_shown() -> int:
	return known_owner if fogged else star.owner


## Цвет владельца с учётом перехода после захвата и вспышки.
func body_color() -> Color:
	return palette.color_of(owner_shown()).lerp(old_color, shift_left / FLASH_TIME) \
			.lerp(flash_color, flash_left / FLASH_TIME * FLASH_MIX)


## Отказ (не хватает кораблей): число мигает красным.
func blink_number() -> void:
	blink_left = BLINK_TIME
	set_process(true)
	queue_redraw()


func set_selected(on: bool) -> void:
	selected = on
	pulse = 0.0
	set_process(true)
	refresh()


func set_hovered(on: bool) -> void:
	hovered = on
	if not on:
		hover_mix = 0.0
	set_process(true)
	refresh()


func flash(color: Color) -> void:
	flash_color = color
	flash_left = FLASH_TIME
	set_process(true)
	refresh()


## Наведение — каждый кадр, без задержки; пульс выделения, вспышка, переход цвета и мигание —
## шагами Palette.ANIM_STEP: сотни звёзд, перерисованные каждый кадр, съедают FPS.
func _process(delta: float) -> void:
	if hovered and hover_mix < 1.0:
		hover_mix = minf(hover_mix + delta / HOVER_TIME, 1.0)
		queue_redraw()
	anim_time += delta
	if anim_time >= Palette.ANIM_STEP:
		pulse += anim_time
		blink_left = maxf(blink_left - anim_time, 0.0)
		if flash_left > 0.0 or shift_left > 0.0:
			flash_left = maxf(flash_left - anim_time, 0.0)
			shift_left = maxf(shift_left - anim_time, 0.0)
			refresh()
		anim_time = 0.0
		queue_redraw()
	var busy := selected or flash_left > 0.0 or shift_left > 0.0 or blink_left > 0.0 \
			or (hovered and hover_mix < 1.0)
	if not busy:
		anim_time = 0.0
	set_process(busy)


func _draw() -> void:
	if star == null:
		return
	var radius := RADII[star.size]
	var color := body_color()
	var style := Skins.params(skin)
	if simple:
		# один общий квад на все звёзды: рендер объединяет их в считаные вызовы отрисовки
		var half := radius * 1.15 / LOD_EDGE
		draw_texture_rect(_lod(), Rect2(-half, -half, half * 2.0, half * 2.0), false, color.lightened(0.15))
		style = {}

	# Внешний контур и внутренняя фигура. Только сплошные линии.
	for layer: int in (0 if simple else 2):
		var sides: int = style["sides" if layer == 0 else "inner_sides"]
		var spike: float = style["spike"] if layer == 0 else 1.0
		var size: float = radius if layer == 0 else radius * float(style["inner"])
		var count := 48 if sides == 0 else sides * (1 if spike == 1.0 else 2)
		var points := PackedVector2Array()
		for i: int in count:
			var reach := size * (spike if spike < 1.0 and i % 2 == 1 else 1.0)
			points.append(Vector2.from_angle(-PI / 2.0 + TAU * i / count) * reach)
		if layer == 0:
			draw_colored_polygon(points, BODY_COLOR)
			draw_colored_polygon(points, Color(color, 0.12))
		points.append(points[0])
		if layer == 0:
			draw_polyline(points, Color(color, 0.3), 8.0, true)
			draw_polyline(points, color.lightened(0.25), 2.5, true)
		else:
			draw_polyline(points, Color(color, 0.45), 1.5, true)
	if style.get("dot", false):
		draw_circle(Vector2(0.0, -radius * 0.45), radius * 0.09, color.lightened(0.6), true, -1.0, true)

	# Щит: сплошные шестиугольные рамки по уровню.
	var upgrade := StarState.Upgrade.NONE if fogged else star.upgrade  # апгрейд в тумане скрыт
	if upgrade == StarState.Upgrade.SHIELD:
		for level: int in star.upgrade_level:
			var frame := PackedVector2Array()
			for i: int in 7:
				frame.append(Vector2.from_angle(TAU * i / 6.0) * (radius + 11.0 + level * 7.0))
			draw_polyline(frame, Color(color.lightened(0.5), 0.85), 2.0, true)

	# Высший уровень щита: узлы на внешней рамке. Производство рисует orbit.
	if upgrade == StarState.Upgrade.SHIELD and star.upgrade_level >= Balance.UPGRADE_COST.size() - 1:
		var reach := radius + 11.0 + (star.upgrade_level - 1) * 7.0
		for i: int in 6:
			draw_circle(Vector2.from_angle(TAU * i / 6.0) * reach, 4.0, color.lightened(0.7), true, -1.0, true)

	# Наведение: яркая сплошная обводка с широким ореолом, «садится» на звезду.
	if hovered:
		# у пульсара видно, докуда достаёт импульс
		if star.kind == StarState.Kind.PULSAR:
			draw_circle(Vector2.ZERO, Balance.PULSAR_RADIUS,
					Color(Palette.KIND_COLORS[star.kind], 0.35 * hover_mix), false, 1.5, true)
		var reach := radius + 8.0 + (1.0 - hover_mix) * 10.0
		draw_circle(Vector2.ZERO, reach + 2.0, Color(color.lightened(0.4), 0.28 * hover_mix), false, 11.0, true)
		draw_circle(Vector2.ZERO, reach, Color(color.lightened(0.75), hover_mix), false, 3.0, true)

	# Выделение: пульсирующее кольцо и четыре засечки.
	if selected:
		var ring := radius + 22.0 + sin(pulse * 5.0) * 3.0
		draw_circle(Vector2.ZERO, ring, Color(1.0, 1.0, 1.0, 0.85), false, 2.0, true)
		for i: int in 4:
			var dir := Vector2.from_angle(PI / 4.0 + TAU * i / 4.0)
			draw_line(dir * (ring + 3.0), dir * (ring + 11.0), Color.WHITE, 3.0, true)

	if flash_left > 0.0:
		var spread := 1.0 - flash_left / FLASH_TIME
		draw_circle(Vector2.ZERO, radius * (1.0 + spread * 1.2), Color(flash_color, 1.0 - spread), false, 3.0, true)

	var text := "?" if fogged else str(floori(star.ships))
	var font_size := int(radius * (0.95 if simple else 0.62))
	var text_size := palette.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size)
	var baseline := Vector2(-text_size.x / 2.0, font_size * 0.36)
	if not simple:
		draw_string_outline(palette.font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, 6, BODY_COLOR)
	var red := blink_left > 0.0 and int((BLINK_TIME - blink_left) / (BLINK_TIME / 6.0)) % 2 == 0
	draw_string(palette.font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size,
			Game.LOSS_COLOR if red else Color.WHITE)
	if palette.colorblind:
		palette.draw_mark(self, owner_shown(), Vector2(0.0, radius * 0.52), radius * 0.15)
	palette.draw_team_mark(self, team, Vector2(radius * 0.86, radius * 0.72), maxf(radius * 0.3, 11.0))


## Белый обод, тёмная середина и ореол; цвет владельца даёт modulate.
static func _lod() -> ImageTexture:
	if lod_texture == null:
		var image := Image.create_empty(LOD_SIZE, LOD_SIZE, false, Image.FORMAT_RGBA8)
		for y: int in LOD_SIZE:
			for x: int in LOD_SIZE:
				var far := Vector2(x + 0.5, y + 0.5).distance_to(Vector2.ONE * LOD_SIZE / 2.0) / (LOD_SIZE / 2.0)
				var pixel := Color(0.22, 0.22, 0.24, 0.96)
				if far > LOD_EDGE:
					pixel = Color(1.0, 1.0, 1.0, 0.35 * clampf((1.0 - far) / (1.0 - LOD_EDGE), 0.0, 1.0))
				elif far > LOD_EDGE - 0.16:
					pixel = Color.WHITE
				image.set_pixel(x, y, pixel)
		image.generate_mipmaps()
		lod_texture = ImageTexture.create_from_image(image)
	return lod_texture
