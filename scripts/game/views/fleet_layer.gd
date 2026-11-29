class_name FleetLayer extends Node2D
## Флоты: рой светящихся точек (MultiMeshInstance2D на игрока) и число у головы.
## Точка роя — на SHIPS_PER_DOT кораблей; флоты вне вида камеры не рисуются; точек на экране не больше MAX_DOTS.
## Положение роя вдоль ребра — каждый кадр, «дыхание» (разброс точек) — шагами Palette.ANIM_STEP.

const DOT_SIZE := 11.0
const SHIPS_PER_DOT := 10  # число у головы показывает полный размер
const MAX_DOTS := 1500  # потолок точек на экране: сверх него рои прореживаются поровну, у флота — хотя бы одна
const SWARM_LENGTH := 90.0  # px хвоста при полном рое
const SWARM_WIDTH := 16.0
const FONT_SIZE := 20
const LABEL_MERGE := 150.0  # px: соседние флоты одного перехода подписываются одним числом
const CULL_MARGIN := 64.0  # px мира вокруг вида камеры: ширина роя и подпись над головой

var sim: Sim
var fog: FogOfWar
var camera: CameraRig  # вид для отсечения; без камеры рисуется всё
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
	var view := Rect2()
	if camera != null:
		view = Rect2(camera.screen_to_world(Vector2.ZERO), camera.view_size() / camera.zoom.x).grow(CULL_MARGIN)
	var positions: Dictionary = {}
	for star: StarState in sim.stars:
		positions[star.id] = star.pos
	# Проход 1: видимые флоты, их геометрия и подписи; точки раздаются после подсчёта суммы
	var shown: Array[FleetState] = []
	var froms := PackedVector2Array()
	var dirs := PackedVector2Array()
	var travels := PackedFloat32Array()
	var wants := PackedInt32Array()
	var by_owner: Dictionary = {}  # owner -> PackedInt32Array номеров в shown
	var by_key: Dictionary = {}  # Vector3i(owner, from, to) -> Array подписей этого перехода
	var total := 0
	labels.clear()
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
		var travelled := minf(fleet.progress, from.distance_to(to))
		var head := from + dir * travelled
		# Отрезок от хвоста до головы против вида с запасом: всё, что могло бы попасть на экран, рисуется,
		# поэтому флот у края при панораме не мигает
		if camera != null:
			var tail_end := from + dir * maxf(travelled - SWARM_LENGTH, 0.0)
			if not Rect2(head, Vector2.ZERO).expand(tail_end).intersects(view, true):
				continue
		var want := ceili(float(fleet.count) / SHIPS_PER_DOT)
		var mine: PackedInt32Array = by_owner.get(fleet.owner, PackedInt32Array())
		mine.append(shown.size())
		by_owner[fleet.owner] = mine
		shown.append(fleet)
		froms.append(from)
		dirs.append(dir)
		travels.append(travelled)
		wants.append(want)
		total += want
		# Поток вейпоинта — цепочка мелких флотов: одно общее число вместо ряби из «1»
		var key := Vector3i(fleet.owner, fleet.path[fleet.leg], fleet.path[fleet.leg + 1])
		# подписи того же перехода — по ключу, а не перебором всех: сотни флотов давали O(n²)
		var same: Array = by_key.get(key, [])
		var merged := false
		for label: Dictionary in same:
			if (label["tail"] as Vector2).distance_to(head) <= LABEL_MERGE:
				label["count"] = int(label["count"]) + fleet.count
				label["tail"] = head
				merged = true
				break
		if not merged:
			var label := {"pos": head, "tail": head, "key": key, "owner": fleet.owner, "count": fleet.count}
			labels.append(label)
			same.append(label)
			by_key[key] = same

	# Проход 2: точки в буфер MultiMesh игрока, один set_buffer на игрока за кадр.
	# Сверх потолка каждый рой берёт первые точки своего разброса — они распределены по всему хвосту.
	var thin := minf(1.0, float(MAX_DOTS) / maxi(total, 1))
	dots_drawn = 0
	for owner: int in by_owner:
		if not swarms.has(owner):
			var instance := MultiMeshInstance2D.new()
			instance.multimesh = MultiMesh.new()  # transform_format по умолчанию TRANSFORM_2D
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
		var mine: PackedInt32Array = by_owner.get(owner, PackedInt32Array())
		var count := 0
		for index: int in mine:
			wants[index] = wants[index] if thin >= 1.0 else maxi(1, floori(wants[index] * thin))
			count += wants[index]
		swarm.modulate = palette.color_of(owner).lightened(0.15)
		# Буфер растёт запасом по 256, чтобы не пересоздаваться каждый кадр
		if swarm.multimesh.instance_count < count:
			swarm.multimesh.instance_count = (count / 256 + 1) * 256
		swarm.multimesh.visible_instance_count = count
		dots_drawn += count
		if count == 0:
			continue
		# Transform2D инстанса — 8 float построчно: (x.x, y.x, 0, origin.x, x.y, y.y, 0, origin.y)
		var buffer := PackedFloat32Array()
		buffer.resize(swarm.multimesh.instance_count * 8)
		buffer.fill(0.0)
		var k := 0
		for index: int in mine:
			var fleet := shown[index]
			var dots := wants[index]
			var from := froms[index]
			var dir := dirs[index]
			var side := dir.orthogonal()
			var travelled := travels[index]
			var spread: PackedVector2Array = offsets.get(fleet.id, PackedVector2Array())
			if spread.size() < dots:
				var tail := minf(SWARM_LENGTH, 12.0 + fleet.count * 1.5)
				spread.resize(dots)
				for i: int in dots:
					# Детерминированный разброс по номеру точки; фаза от progress заставляет рой «дышать»
					var back := fposmod(i * 0.61803, 1.0)
					var phase := fposmod(sin(i * 12.9898 + fleet.id * 78.233) * 43758.5453, 1.0) * TAU
					var wobble := sin(phase + fleet.progress * 0.07)
					spread[i] = Vector2(-back * tail + cos(phase * 3.0 + fleet.progress * 0.05) * 4.0,
							wobble * SWARM_WIDTH * (1.0 - back * 0.6))
				offsets[fleet.id] = spread
			for i: int in dots:
				var offset := spread[i]
				var point := from + dir * maxf(travelled + offset.x, 0.0) + side * offset.y
				buffer[k] = 1.0
				buffer[k + 3] = point.x
				buffer[k + 5] = 1.0
				buffer[k + 7] = point.y
				k += 8
		swarm.multimesh.buffer = buffer
	var drawn: Array = []
	for label: Dictionary in labels:
		drawn.append_array([label["pos"], label["count"], label["owner"]])
	if drawn != shown_labels:
		shown_labels = drawn
		queue_redraw()


## Сначала все обводки, потом все заливки: чередование обводки и заливки рвёт пакет отрисовки на каждой подписи.
func _draw() -> void:
	var baselines := PackedVector2Array()
	for label: Dictionary in labels:
		var text := str(label["count"])
		var width := palette.font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE).x
		var baseline: Vector2 = label["pos"] + Vector2(-width / 2.0, -SWARM_WIDTH - 6.0)
		baselines.append(baseline)
		draw_string_outline(palette.font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, 6, Color(0.035, 0.047, 0.09))
	for i: int in labels.size():
		var owner: int = labels[i]["owner"]
		draw_string(palette.font, baselines[i], str(labels[i]["count"]), HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, palette.color_of(owner).lightened(0.45))
	if palette.colorblind:
		for i: int in labels.size():
			palette.draw_mark(self, labels[i]["owner"], baselines[i] + Vector2(-11.0, -FONT_SIZE * 0.35), 6.0)
