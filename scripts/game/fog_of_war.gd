class_name FogOfWar extends RefCounted
## Туман войны глазами локального игрока: что видно сейчас, что видено раньше (с последним
## известным владельцем) и плавное появление нового. Живёт в слое вида, в снимок не входит.
## Ни разу не увиденные звёзды не рисуются вовсе.

const FADE_TIME := 0.5  # с: появление новой звезды и её рёбер
const AREA_PADDING := 260.0  # px карты вокруг увиденного: пределы камеры

var sim: Sim
var player_id: int
var visible: Dictionary = {}  # id звезды -> true: видна сейчас
var owners: Dictionary = {}  # id увиденной хоть раз звезды -> последний известный владелец
var alphas: Dictionary = {}  # id увиденной звезды -> 0..1, плавное появление
var area: Rect2 = Rect2()  # прямоугольник увиденного с отступом
var version: int = 0  # растёт, когда меняется то, что надо перерисовать


func _init(game_sim: Sim, local_id: int) -> void:
	sim = game_sim
	player_id = local_id


## Вызывать каждый кадр до обновления видов.
func update(delta: float) -> void:
	var now := Visibility.compute(sim, player_id)
	if now.keys() != visible.keys():
		version += 1
	visible = now
	var grew := false
	for id: int in now:
		var star := sim.star_by_id(id)
		if not owners.has(id):
			alphas[id] = 0.0
			var point := Rect2(star.pos, Vector2.ZERO).grow(AREA_PADDING)
			area = point if owners.is_empty() else area.merge(point)
			grew = true
		owners[id] = star.owner
	if grew:
		version += 1
	if delta <= 0.0:
		return
	var fading := false
	for id: int in alphas:
		if alphas[id] < 1.0:
			alphas[id] = minf(float(alphas[id]) + delta / FADE_TIME, 1.0)
			fading = true
	if fading:
		version += 1


## Видел хоть раз: только такие звёзды и рисуются.
func is_seen(id: int) -> bool:
	return owners.has(id)


func is_visible(id: int) -> bool:
	return visible.has(id)


func alpha(id: int) -> float:
	return alphas.get(id, 0.0)


## Владелец, каким его видели в последний раз.
func owner_of(id: int) -> int:
	return owners.get(id, 0)


func sees_fleet(fleet: FleetState) -> bool:
	return Visibility.fleet_visible(fleet, visible, player_id, sim)


## Точка на маршрутах (вспышка боя): видна, если лежит на ребре с видимым концом.
func sees_point(point: Vector2) -> bool:
	for id: int in visible:
		var from := sim.star_by_id(id).pos
		for next: int in sim.graph.neighbors(id):
			if point.distance_to(Geometry2D.get_closest_point_to_segment(point, from, sim.star_by_id(next).pos)) < 2.0:
				return true
	return false
