class_name FleetLayer extends Node2D
## Флоты: рой светящихся точек (MultiMeshInstance2D на игрока) и число у головы.
## Положение роя вдоль ребра — каждый кадр, «дыхание» (разброс точек) — шагами Palette.ANIM_STEP.

const DOT_SIZE := 11.0
const MAX_DOTS_PER_FLEET := 300  # число у головы показывает полный размер
const SWARM_LENGTH := 90.0  # px хвоста при полном рое
const SWARM_WIDTH := 16.0
const FONT_SIZE := 20
const LABEL_MERGE := 150.0  # px: соседние флоты одного перехода подписываются одним числом

var sim: Sim
var fog: FogOfWar
var palette: Palette = Palette.new()
var swarms: Dictionary = {}  # owner -> MultiMeshInstance2D
var labels: Array[Dictionary] = []  # {"pos","tail": Vector2, "key": Vector3i, "owner","count": int}
var dot_texture: GradientTexture2D = GradientTexture2D.new()
var additive: CanvasItemMaterial = CanvasItemMaterial.new()
var dots_drawn: int = 0
## fleet.id -> PackedVector2Array: на точку сдвиг вдоль ребра от головы и поперёк; живёт до шага дыхания
var offsets: Dictionary = {}
var breath_left: float = 0.0
var shown_labels: Array = []  # нарисованные подписи: без изменений не перерисовываем


func _init() -> void:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.25, 0.5, 1.0])
	gradient.colors = PackedColorArray([Color.WHITE, Color(1.0, 1.0, 1.0, 0.9), Color(1.0, 1.0, 1.0, 0.25), Color(1.0, 1.0, 1.0, 0.0)])
	dot_texture.gradient = gradient
	dot_texture.fill = GradientTexture2D.FILL_RADIAL
	dot_texture.fill_from = Vector2(0.5, 0.5)
	dot_texture.fill_to = Vector2(1.0, 0.5)
	dot_texture.width = 32
	dot_texture.height = 32
	additive.blend_mode = CanvasItemMaterial.BLEND_MODE_ADD


func bind(game_sim: Sim) -> void:
	sim = game_sim
	refresh()


func _process(delta: float) -> void:
	breath_left -= delta


## Вызывать каждый кадр после sim.step() или apply_snapshot().
func refresh() -> void:
	if sim == null:
		return
	var breathe := breath_left <= 0.0
	if breathe:
		breath_left = Palette.ANIM_STEP
		offsets = {}  # заодно забываем улетевшие флоты
	var positions: Dictionary = {}
	for star: StarState in sim.stars:
		positions[star.id] = star.pos
	var points: Dictionary = {}  # owner -> PackedVector2Array
	labels.clear()
	dots_drawn = 0
	for fleet: FleetState in sim.fleets:
		if fleet.count <= 0 or fleet.leg + 1 >= fleet.path.size():
			continue
		if fog != null and not fog.sees_fleet(fleet):
			continue
		# варп мгновенный: флот, на кадр числящийся на этом участке, не рисуется
		if sim.graph.warps.get(fleet.path[fleet.leg], -1) == fleet.path[fleet.leg + 1]:
			continue
		var from: Vector2 = positions[fleet.path[fleet.leg]]
		var to: Vector2 = positions[fleet.path[fleet.leg + 1]]
		var dir := from.direction_to(to)
		var side := dir.orthogonal()
		var travelled := minf(fleet.progress, from.distance_to(to))
		var dots := mini(fleet.count, MAX_DOTS_PER_FLEET)
		var tail := minf(SWARM_LENGTH, 12.0 + dots * 1.5)
		var list: PackedVector2Array = points.get(fleet.owner, PackedVector2Array())
		var spread: PackedVector2Array = offsets.get(fleet.id, PackedVector2Array())
		if spread.size() != dots:
			spread.resize(dots)
			for i: int in dots:
				# Детерминированный разброс по номеру точки; фаза от progress заставляет рой «дышать»
				var back := fposmod(i * 0.61803, 1.0)
				var phase := fposmod(sin(i * 12.9898 + fleet.id * 78.233) * 43758.5453, 1.0) * TAU
				var wobble := sin(phase + fleet.progress * 0.07)
				spread[i] = Vector2(-back * tail + cos(phase * 3.0 + fleet.progress * 0.05) * 4.0,
						wobble * SWARM_WIDTH * (1.0 - back * 0.6))
			offsets[fleet.id] = spread
		for offset: Vector2 in spread:
			list.append(from + dir * maxf(travelled + offset.x, 0.0) + side * offset.y)
		points[fleet.owner] = list
		dots_drawn += dots
		# Поток вейпоинта — цепочка мелких флотов: одно общее число вместо ряби из «1»
		var head := from + dir * travelled
		var key := Vector3i(fleet.owner, fleet.path[fleet.leg], fleet.path[fleet.leg + 1])
		var merged := false
		for label: Dictionary in labels:
			if label["key"] == key and (label["tail"] as Vector2).distance_to(head) <= LABEL_MERGE:
				label["count"] = int(label["count"]) + fleet.count
				label["tail"] = head
				merged = true
				break
		if not merged:
			labels.append({"pos": head, "tail": head, "key": key, "owner": fleet.owner, "count": fleet.count})

	for owner: int in points:
		if not swarms.has(owner):
			var instance := MultiMeshInstance2D.new()
			instance.multimesh = MultiMesh.new()
			var quad := QuadMesh.new()
			quad.size = Vector2.ONE * DOT_SIZE
			instance.multimesh.mesh = quad
			instance.texture = dot_texture
			instance.material = additive
			instance.show_behind_parent = true  # числа из _draw() — поверх роя
			add_child(instance)
			swarms[owner] = instance
	for owner: int in swarms:
		var swarm: MultiMeshInstance2D = swarms[owner]
		var list: PackedVector2Array = points.get(owner, PackedVector2Array())
		swarm.modulate = palette.color_of(owner).lightened(0.15)
		# Буфер растёт запасом по 256, чтобы не пересоздаваться каждый кадр
		if swarm.multimesh.instance_count < list.size():
			swarm.multimesh.instance_count = (list.size() / 256 + 1) * 256
		swarm.multimesh.visible_instance_count = list.size()
		for i: int in list.size():
			swarm.multimesh.set_instance_transform_2d(i, Transform2D(0.0, list[i]))
	var drawn: Array = []
	for label: Dictionary in labels:
		drawn.append_array([label["pos"], label["count"], label["owner"]])
	if drawn != shown_labels:
		shown_labels = drawn
		queue_redraw()


func _draw() -> void:
	for label: Dictionary in labels:
		var owner: int = label["owner"]
		var text := str(label["count"])
		var width := palette.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE).x
		var baseline: Vector2 = label["pos"] + Vector2(-width / 2.0, -SWARM_WIDTH - 6.0)
		draw_string_outline(palette.font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, 6, Color(0.035, 0.047, 0.09))
		draw_string(palette.font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, palette.color_of(owner).lightened(0.45))
		if palette.colorblind:
			palette.draw_mark(self, owner, baseline + Vector2(-11.0, -FONT_SIZE * 0.35), 6.0)
