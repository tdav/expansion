class_name GalaxyView extends Node2D
## Карта галактики «Завоевания»: 1000 созвездий и линии без узла на созвездие.
## Два холста: базовый (_draw этого узла) — линии, владения, точки, названия; он перерисовывается
## только при смене масштаба или владельцев. Слой эффектов (fx) — подсветка целей, наведение, выбор,
## стрелка атаки, волна захвата, «отбито»; он дешёвый и перерисовывается каждый кадр, пока что-то движется.
## Отношение к игроку (id 1) видно не только по цвету, но и по форме: свои — круг, союзные — ромб,
## вражеские — квадрат, нейтральные — точка. В режиме для дальтоников поверх — метка владельца (Palette).
##
## Контракт: bind(galaxy), signal picked(id) (-1 — щелчок мимо созвездий), var selected, var highlighted,
##   play_capture(id, owner), play_repelled(id), play_attack(from_id, to_id).
## Сверх контракта: camera (CameraRig, задаёт экран), signal played (анимация захвата/«отбито» закончилась),
##   fly_to(id, zoom), at(world) -> id, refresh(), clear_attack().

signal picked(constellation_id: int)
signal played

enum Shape { DOT, CIRCLE, DIAMOND, SQUARE, GLOW }

const TEXTURE_SIZE := 64
const SHAPE_EXTENT := 0.78  # доля половины текстуры, где проходит край формы; дальше — ореол
const RIM := 0.17  # ширина светлого обода в долях половины текстуры
const NEUTRAL_RADIUS := 5.0  # px мира при масштабе 1
const OWNED_RADIUS := 11.0
const NEUTRAL_MIN_PX := 2.6  # px экрана: при вписанной галактике точки не исчезают
const OWNED_MIN_PX := 5.0
const LANE_COLOR := Color(0.45, 0.6, 0.95, 0.24)
const LANE_PX := 1.2
const OWNED_LANE_PX := 2.6
const TERRITORY_RADIUS := 78.0  # px мира: мягкое пятно владения вокруг созвездия
const TERRITORY_ALPHA := 0.26
const TERRITORY_MIN_PX := 26.0  # px экрана: владения различимы и на вписанной галактике
const NAME_ZOOM := 0.75  # названия видны от этого масштаба
const NAME_SIZE := 14  # px мира
const MARK_MIN_PX := 6.0  # метка дальтоников рисуется, когда точка не меньше стольких px экрана
const TARGET_COLOR := Color("#e6f4ff")
const PULSE_TIME := 1.2  # с, период пульса допустимых целей
const HOVER_TIME := 0.12
const ATTACK_TIME := 0.45  # с, рост стрелки атаки
const CAPTURE_TIME := 0.9
const REPELLED_TIME := 0.75
const FLY_TIME := 0.6  # с, перелёт камеры
const PICK_PX := 14.0
const DRAG_PX := 6.0

static var textures: Array[ImageTexture] = []

var galaxy: Galaxy
var camera: CameraRig
var palette: Palette = Palette.new(SettingsService.colorblind)
var selected: int = -1:
	set(value):
		selected = value
		select_mix = 0.0
		fx.queue_redraw()
## Допустимые цели игрока: пульсируют, линии к ним от своих созвездий подсвечены.
var highlighted: PackedInt32Array = PackedInt32Array():
	set(value):
		highlighted = value
		target_links = PackedVector2Array()
		if galaxy != null:
			for id: int in value:
				for next: int in galaxy.neighbors(id):
					if galaxy.friendly(galaxy.constellations[next - 1].owner, 1):
						target_links.append_array([positions[next - 1], positions[id - 1]])
		fx.queue_redraw()
var hovered: int = -1
var hover_mix: float = 0.0
var select_mix: float = 0.0
var clock: float = 0.0
var fx: Node2D = Node2D.new()
var positions: PackedVector2Array = PackedVector2Array()
var name_widths: PackedFloat32Array = PackedFloat32Array()
var lane_points: PackedVector2Array = PackedVector2Array()  # линии не между созвездиями одного владельца
var owned_points: PackedVector2Array = PackedVector2Array()  # линии внутри владения
var owned_colors: PackedColorArray = PackedColorArray()
var target_links: PackedVector2Array = PackedVector2Array()
var drawn_zoom: float = -1.0
var attack: Dictionary = {}  # {"from", "to", "color", "start"}
var effects: Array[Dictionary] = []  # {"kind": "capture"|"repelled", "id", "color", "start"}
var flight: Tween
var press_pos: Vector2 = Vector2.ZERO
var pressing: bool = false
var dragging: bool = false


func _init() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	fx.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	fx.draw.connect(_draw_fx)
	add_child(fx)
	if textures.is_empty():
		for shape: int in Shape.size():
			textures.append(_bake(shape))


func bind(source: Galaxy) -> void:
	galaxy = source
	positions = PackedVector2Array()
	name_widths = PackedFloat32Array()
	for c: Galaxy.Constellation in galaxy.constellations:
		positions.append(c.pos)
		name_widths.append(palette.font.get_string_size(c.name, HORIZONTAL_ALIGNMENT_LEFT, -1.0, NAME_SIZE).x)
	refresh()


## Пересчёт того, что зависит от владельцев.
func refresh() -> void:
	lane_points = PackedVector2Array()
	owned_points = PackedVector2Array()
	owned_colors = PackedColorArray()
	for link: Vector2i in galaxy.links:
		var a := galaxy.constellations[link.x - 1].owner
		if a != 0 and a == galaxy.constellations[link.y - 1].owner:
			owned_points.append_array([positions[link.x - 1], positions[link.y - 1]])
			owned_colors.append(Color(palette.color_of(a), 0.8))
		else:
			lane_points.append_array([positions[link.x - 1], positions[link.y - 1]])
	highlighted = highlighted
	queue_redraw()


func zoom_level() -> float:
	return camera.zoom.x if camera != null else 1.0


## Форма по отношению владельца к игроку (id 1).
func shape_of(owner: int) -> Shape:
	if owner == 0:
		return Shape.DOT
	if owner == 1:
		return Shape.CIRCLE
	return Shape.DIAMOND if galaxy.friendly(owner, 1) else Shape.SQUARE


## Радиус точки в px мира: не меньше заданного числа px экрана при любом масштабе.
func radius_of(owner: int) -> float:
	var zoom := zoom_level()
	return maxf(OWNED_RADIUS, OWNED_MIN_PX / zoom) if owner != 0 else maxf(NEUTRAL_RADIUS, NEUTRAL_MIN_PX / zoom)


## Созвездие под точкой мира или -1.
func at(world: Vector2) -> int:
	var best := -1
	var reach := maxf(Galaxy.SPACING * 0.45, PICK_PX / zoom_level())
	var best_distance := reach * reach
	for i: int in positions.size():
		var distance := positions[i].distance_squared_to(world)
		if distance < best_distance:
			best_distance = distance
			best = i + 1
	return best


## Плавный перелёт камеры к созвездию; ручное управление прерывает его.
func fly_to(constellation_id: int, zoom: float) -> void:
	if camera == null:
		return
	if flight != null:
		flight.kill()
	camera.user_moved = true
	camera.anchored = false
	flight = create_tween().set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	flight.tween_property(camera, "target_position", positions[constellation_id - 1], FLY_TIME)
	flight.tween_property(camera, "target_zoom", clampf(zoom, camera.fit_zoom(Rect2(Vector2.ZERO, galaxy.map_size)),
			CameraRig.ZOOM_MAX), FLY_TIME)


func play_attack(from_id: int, to_id: int) -> void:
	attack = {"from": from_id, "to": to_id, "start": clock,
			"color": palette.color_of(galaxy.constellations[from_id - 1].owner)}
	fx.queue_redraw()


func clear_attack() -> void:
	attack = {}
	fx.queue_redraw()


## Волна цвета нового владельца от созвездия; базовый холст уже рисует владельца из galaxy.
@warning_ignore("shadowed_variable_base_class")
func play_capture(constellation_id: int, owner: int) -> void:
	clear_attack()
	effects.append({"kind": "capture", "id": constellation_id, "color": palette.color_of(owner), "start": clock})
	refresh()
	create_tween().tween_callback(played.emit).set_delay(CAPTURE_TIME)


## Короткое «отбито»: кольцо сжимается к созвездию и разбивается о него.
func play_repelled(constellation_id: int) -> void:
	var color := Color(attack.get("color", UiTheme.DANGER))
	clear_attack()
	effects.append({"kind": "repelled", "id": constellation_id, "color": color, "start": clock})
	create_tween().tween_callback(played.emit).set_delay(REPELLED_TIME)


func _process(delta: float) -> void:
	clock += delta
	if hovered != -1 and hover_mix < 1.0:
		hover_mix = minf(hover_mix + delta / HOVER_TIME, 1.0)
	if selected != -1 and select_mix < 1.0:
		select_mix = minf(select_mix + delta / HOVER_TIME, 1.0)
	effects = effects.filter(func(e: Dictionary) -> bool:
		return clock - float(e.start) < (CAPTURE_TIME if e.kind == "capture" else REPELLED_TIME))
	# точки и линии держат размер в px экрана: при зуме базовый холст перерисовывается
	if absf(zoom_level() - drawn_zoom) > drawn_zoom * 0.015:
		queue_redraw()
	if not highlighted.is_empty() or selected != -1 or hovered != -1 or not attack.is_empty() or not effects.is_empty():
		fx.queue_redraw()


func _unhandled_input(event: InputEvent) -> void:
	if galaxy == null or camera == null:
		return
	var motion := event as InputEventMouseMotion
	if motion != null:
		if (pressing and motion.position.distance_to(press_pos) > DRAG_PX) \
				or motion.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			dragging = pressing
			_stop_flight()
			camera.pan(-motion.relative / camera.zoom.x)
		var next := at(camera.screen_to_world(motion.position))
		if next != hovered:
			hovered = next
			hover_mix = 0.0
			fx.queue_redraw()  # наведение видно в том же кадре
		return
	var button := event as InputEventMouseButton
	if button != null and button.button_index == MOUSE_BUTTON_LEFT:
		if button.pressed:
			pressing = true
			dragging = false
			press_pos = button.position
		elif pressing:
			pressing = false
			if not dragging:
				picked.emit(at(camera.screen_to_world(button.position)))
		get_viewport().set_input_as_handled()
		return
	for direction: int in [1, -1]:
		if event.is_action_pressed(&"zoom_in" if direction > 0 else &"zoom_out"):
			_stop_flight()
			camera.zoom_at(button.position if button != null else get_viewport().get_mouse_position(),
					pow(CameraRig.ZOOM_STEP, direction))
			get_viewport().set_input_as_handled()
			return
	if event.is_action_pressed(&"camera_home"):
		_stop_flight()
		camera.fly_to_fit()
		get_viewport().set_input_as_handled()


func _stop_flight() -> void:
	if flight != null:
		flight.kill()
		flight = null


func _draw() -> void:
	if galaxy == null:
		return
	var zoom := zoom_level()
	drawn_zoom = zoom
	var glow := textures[Shape.GLOW]
	var spread := maxf(TERRITORY_RADIUS, TERRITORY_MIN_PX / zoom)
	for c: Galaxy.Constellation in galaxy.constellations:
		if c.owner != 0:
			draw_texture_rect(glow, Rect2(c.pos - Vector2.ONE * spread, Vector2.ONE * spread * 2.0),
					false, Color(palette.color_of(c.owner), TERRITORY_ALPHA))
	draw_multiline(lane_points, LANE_COLOR, LANE_PX / zoom, true)
	if not owned_points.is_empty():
		draw_multiline_colors(owned_points, owned_colors, OWNED_LANE_PX / zoom, true)
	var neutral_half := radius_of(0) / SHAPE_EXTENT
	var owned_half := radius_of(1) / SHAPE_EXTENT
	for c: Galaxy.Constellation in galaxy.constellations:
		var half := owned_half if c.owner != 0 else neutral_half
		var color := palette.color_of(c.owner)
		draw_texture_rect(textures[shape_of(c.owner)], Rect2(c.pos - Vector2.ONE * half, Vector2.ONE * half * 2.0),
				false, color.lightened(0.15) if c.owner != 0 else Color(color, 0.85))
	if palette.colorblind and radius_of(1) * zoom >= MARK_MIN_PX:
		for c: Galaxy.Constellation in galaxy.constellations:
			if c.owner != 0:
				palette.draw_mark(self, c.owner, c.pos, radius_of(1) * 0.42)
	if zoom >= NAME_ZOOM:
		for c: Galaxy.Constellation in galaxy.constellations:
			# ниже колец наведения и выбора: они в px экрана, название — в px мира
			var spot := c.pos + Vector2(-name_widths[c.id - 1] / 2.0, radius_of(c.owner) + 14.0 / zoom + NAME_SIZE)
			draw_string_outline(palette.font, spot, c.name, HORIZONTAL_ALIGNMENT_LEFT, -1.0, NAME_SIZE, 4,
					Color(UiTheme.BACKGROUND, 0.85))
			draw_string(palette.font, spot, c.name, HORIZONTAL_ALIGNMENT_LEFT, -1.0, NAME_SIZE,
					Color(UiTheme.TEXT, 0.9 if c.owner != 0 else 0.6))


func _draw_fx() -> void:
	if galaxy == null:
		return
	var zoom := zoom_level()
	var px := 1.0 / zoom
	var glow := textures[Shape.GLOW]
	# Допустимые цели: линии от своих созвездий и сплошное кольцо, дышащее в такт
	var beat := 0.5 + 0.5 * sin(clock * TAU / PULSE_TIME)
	if not target_links.is_empty():
		fx.draw_multiline(target_links, Color(TARGET_COLOR, 0.25 + 0.3 * beat), 2.0 * px, true)
	for id: int in highlighted:
		var p := positions[id - 1]
		var r := radius_of(galaxy.constellations[id - 1].owner)
		var halo := r * 3.2 + 6.0 * px * beat
		fx.draw_texture_rect(glow, Rect2(p - Vector2.ONE * halo, Vector2.ONE * halo * 2.0), false,
				Color(TARGET_COLOR, 0.12 + 0.18 * beat))
		fx.draw_arc(p, r + (5.0 + 3.0 * beat) * px, 0.0, TAU, 40, Color(TARGET_COLOR, 0.55 + 0.4 * beat), 2.0 * px, true)
	if hovered != -1:
		var r := radius_of(galaxy.constellations[hovered - 1].owner)
		fx.draw_arc(positions[hovered - 1], r + (10.0 - 3.0 * hover_mix) * px, 0.0, TAU, 40,
				Color(Color.WHITE, 0.85 * hover_mix), 1.5 * px, true)
	if selected != -1:
		var p := positions[selected - 1]
		var r := radius_of(galaxy.constellations[selected - 1].owner)
		var ease_in := 1.0 - pow(1.0 - select_mix, 3.0)
		var halo := r * 4.0
		fx.draw_texture_rect(glow, Rect2(p - Vector2.ONE * halo, Vector2.ONE * halo * 2.0), false,
				Color(UiTheme.ACCENT, 0.35 * ease_in))
		fx.draw_arc(p, r + lerpf(22.0, 12.0, ease_in) * px, 0.0, TAU, 48, Color(UiTheme.ACCENT, ease_in), 2.5 * px, true)
		fx.draw_arc(p, r + 17.0 * px + 2.0 * px * beat, 0.0, TAU, 48, Color(UiTheme.ACCENT, 0.35 * ease_in), 1.0 * px, true)
	if not attack.is_empty():
		_draw_attack(px)
	for effect: Dictionary in effects:
		_draw_effect(effect, px)


## Стрелка атаки растёт дугой от созвездия нападающего к цели.
func _draw_attack(px: float) -> void:
	var from := positions[int(attack.from) - 1]
	var to := positions[int(attack.to) - 1]
	var color: Color = attack.color
	var grow := clampf((clock - float(attack.start)) / ATTACK_TIME, 0.0, 1.0)
	grow = 1.0 - pow(1.0 - grow, 3.0)
	var bend := (to - from).orthogonal() * 0.15
	var middle := (from + to) / 2.0 + bend
	var start := from.move_toward(to, radius_of(1) + 4.0 * px)
	var finish := to.move_toward(from, radius_of(1) + 10.0 * px)
	var line := PackedVector2Array()
	var steps := 24
	for i: int in steps + 1:
		var t := float(i) / steps * grow
		line.append(start.lerp(middle, t).lerp(middle.lerp(finish, t), t))
	if line.size() < 2 or grow <= 0.0:
		return
	# цель нападения пульсирует цветом нападающего
	var beat := 0.5 + 0.5 * sin(clock * TAU / PULSE_TIME * 1.5)
	var r := radius_of(galaxy.constellations[int(attack.to) - 1].owner)
	fx.draw_arc(to, r + (7.0 + 4.0 * beat) * px, 0.0, TAU, 40, Color(color.lightened(0.3), 0.5 + 0.5 * beat * grow),
			2.5 * px, true)
	fx.draw_polyline(line, Color(color, 0.25), 12.0 * px, true)
	fx.draw_polyline(line, color.lightened(0.35), 3.5 * px, true)
	var tip := line[line.size() - 1]
	var dir := line[line.size() - 2].direction_to(tip)
	var head := 16.0 * px
	fx.draw_colored_polygon(PackedVector2Array([tip + dir * head * 0.4, tip - dir * head + dir.orthogonal() * head * 0.6,
			tip - dir * head - dir.orthogonal() * head * 0.6]), color.lightened(0.35))
	if grow >= 1.0:
		# по готовой стрелке бежит огонёк — атака «живая», пока игрок не войдёт в бой
		var run := fposmod(clock - float(attack.start) - ATTACK_TIME, 1.0)
		var at_point := line[int(run * (line.size() - 1))]
		var size := 14.0 * px
		fx.draw_texture_rect(textures[Shape.GLOW], Rect2(at_point - Vector2.ONE * size, Vector2.ONE * size * 2.0), false,
				Color(Color.WHITE, 0.8 * (1.0 - run)))


func _draw_effect(effect: Dictionary, px: float) -> void:
	var p := positions[int(effect.id) - 1]
	var color: Color = effect.color
	var r := radius_of(1)
	var glow := textures[Shape.GLOW]
	if effect.kind == "capture":
		var k := (clock - float(effect.start)) / CAPTURE_TIME
		for lag: float in [0.0, 0.18]:
			var t := clampf((k - lag) / (1.0 - lag), 0.0, 1.0)
			if t <= 0.0 or t >= 1.0:
				continue
			var wave := 1.0 - pow(1.0 - t, 2.0)
			fx.draw_arc(p, r + wave * Galaxy.SPACING * 2.6, 0.0, TAU, 64, Color(color.lightened(0.3), 1.0 - t),
					lerpf(7.0, 1.0, t) * px, true)
		var flash := clampf(1.0 - k * 1.6, 0.0, 1.0)
		var size := r * (2.0 + 4.0 * flash)
		fx.draw_texture_rect(glow, Rect2(p - Vector2.ONE * size, Vector2.ONE * size * 2.0), false,
				Color(Color.WHITE.lerp(color, 1.0 - flash), 0.9 * flash + 0.25))
		_draw_caption(p, "Захвачено", color.lightened(0.4), k, px)
	else:
		var k := (clock - float(effect.start)) / REPELLED_TIME
		var squeeze := clampf(k / 0.45, 0.0, 1.0)
		var shake := sin(clock * 70.0) * 3.0 * px * clampf(1.0 - absf(k - 0.5) * 4.0, 0.0, 1.0)
		var center := p + Vector2(shake, 0.0)
		if squeeze < 1.0:
			fx.draw_arc(center, lerpf(r * 4.0, r * 1.3, squeeze * squeeze), 0.0, TAU, 48, Color(color, 0.9), 3.0 * px, true)
		else:
			var burst := clampf((k - 0.45) / 0.55, 0.0, 1.0)
			fx.draw_arc(center, r * (1.3 + burst * 0.9), 0.0, TAU, 48, Color(Color.WHITE, 1.0 - burst),
					lerpf(5.0, 1.0, burst) * px, true)
			var size := r * 3.0
			fx.draw_texture_rect(glow, Rect2(center - Vector2.ONE * size, Vector2.ONE * size * 2.0), false,
					Color(Color.WHITE, 0.6 * (1.0 - burst)))
		_draw_caption(p, "Отбито", UiTheme.DANGER.lightened(0.25), k, px)


## Подпись над созвездием: всплывает и гаснет к концу анимации.
func _draw_caption(p: Vector2, text: String, color: Color, k: float, px: float) -> void:
	var size := int(20.0 * px)
	if size < 2:
		return
	var width := palette.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size).x
	var spot := p + Vector2(-width / 2.0, -radius_of(1) - (30.0 + 24.0 * k) * px)
	var alpha := clampf(k * 6.0, 0.0, 1.0) * clampf((1.0 - k) * 3.0, 0.0, 1.0)
	fx.draw_string_outline(palette.font, spot, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, int(5.0 * px),
			Color(UiTheme.BACKGROUND, 0.9 * alpha))
	fx.draw_string(palette.font, spot, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, size, Color(color, alpha))


## Текстура формы: тёмное тело, светлый обод и мягкий ореол (окрашивается modulate); GLOW — пятно света.
static func _bake(shape: int) -> ImageTexture:
	var image := Image.create_empty(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	var pixel := 2.0 / TEXTURE_SIZE
	var fill := Color(0.2, 0.2, 0.23)
	for y: int in TEXTURE_SIZE:
		for x: int in TEXTURE_SIZE:
			var p := Vector2(x + 0.5, y + 0.5) * pixel - Vector2.ONE
			if shape == Shape.GLOW:
				var fade := clampf(1.0 - p.length(), 0.0, 1.0)
				image.set_pixel(x, y, Color(1.0, 1.0, 1.0, fade * fade))
				continue
			var distance: float
			match shape:
				Shape.DIAMOND:
					distance = (absf(p.x) + absf(p.y) - SHAPE_EXTENT * 1.12) * 0.7071
				Shape.SQUARE:
					distance = maxf(absf(p.x), absf(p.y)) - SHAPE_EXTENT * 0.84
				Shape.DOT:
					distance = p.length() - SHAPE_EXTENT * 0.8
				_:
					distance = p.length() - SHAPE_EXTENT
			var inside := clampf(0.5 - distance / pixel, 0.0, 1.0)
			# у нейтральной точки тела нет: она светлая целиком
			var rim := 1.0 if shape == Shape.DOT else clampf(0.5 + (distance + RIM) / pixel, 0.0, 1.0)
			var body := fill.lerp(Color.WHITE, rim)
			var alpha := inside * lerpf(0.95, 1.0, rim)
			var halo := 0.35 * clampf(1.0 - distance / 0.2, 0.0, 1.0) * (1.0 - inside)
			var total := alpha + halo * (1.0 - alpha)
			if total <= 0.0:
				image.set_pixel(x, y, Color(1.0, 1.0, 1.0, 0.0))
				continue
			var rgb := (Vector3(body.r, body.g, body.b) * alpha + Vector3.ONE * halo * (1.0 - alpha)) / total
			image.set_pixel(x, y, Color(rgb.x, rgb.y, rgb.z, total))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)
