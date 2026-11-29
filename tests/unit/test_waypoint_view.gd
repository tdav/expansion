extends GutTest
## Вид автопутей: маршрут ищется заново только при изменении карты, пунктир ползёт шагами.
## special.json: 0 — игрок 1, 1 — игрок 2, 6 — блокиратор (phase 2: открыт до 13-й секунды).

var sim: Sim
var view: WaypointView


func before_each() -> void:
	sim = Sim.from_level(LevelIO.load_file("res://data/levels/test/special.json")["level"])
	view = WaypointView.new()
	view.sim = sim
	view.palette = Palette.new()
	view.player_id = 1
	add_child_autofree(view)
	sim.star_by_id(3).owner = 1
	sim.star_by_id(0).waypoint_target = 3


func test_route_is_not_rebuilt_between_frames() -> void:
	for i: int in 30:
		view.refresh(0.016)
	assert_eq(view.builds, 1)
	assert_eq(view.routes.size(), 1)
	assert_true(view.routes[0]["alive"])
	sim.elapsed = 5.0  # время идёт, блокиратор не переключился
	view.refresh(0.016)
	assert_eq(view.builds, 1)


func test_route_rebuilt_after_owner_change() -> void:
	view.refresh(0.016)
	sim.star_by_id(4).owner = 1
	view.refresh(0.016)
	assert_eq(view.builds, 2)
	view.refresh(0.016)
	assert_eq(view.builds, 2)


func test_route_rebuilt_after_target_change() -> void:
	view.refresh(0.016)
	sim.star_by_id(0).waypoint_target = 4
	view.refresh(0.016)
	assert_eq(view.builds, 2)
	sim.star_by_id(0).waypoint_target = -1
	view.refresh(0.016)
	assert_eq(view.builds, 3)
	assert_true(view.routes.is_empty())


func test_route_rebuilt_when_blocker_closes() -> void:
	for id: int in [4, 6]:
		sim.star_by_id(id).owner = 1
	sim.star_by_id(4).waypoint_target = 1  # к врагу через блокиратор 6
	view.refresh(0.016)
	var alive: Array = view.routes.map(func(r: Dictionary) -> bool: return r["alive"])
	assert_eq(alive, [true, true])
	sim.elapsed = 14.0  # 14 + 2 = 16: блокиратор закрыт
	view.refresh(0.016)
	assert_eq(view.builds, 2)
	alive = view.routes.map(func(r: Dictionary) -> bool: return r["alive"])
	assert_eq(alive, [true, false], "пути сейчас нет — бледный вид")


func test_dashes_step_at_most_ten_times_a_second() -> void:
	view.refresh(0.0)
	var start := view.offset
	view.refresh(0.05)
	assert_eq(view.offset, start, "полшага — пунктир стоит")
	view.refresh(0.05)
	assert_ne(view.offset, start)
	var moved := view.offset
	view.refresh(1.0)  # долгий кадр — один шаг, без рывка
	assert_almost_eq(fposmod(view.offset - moved, WaypointView.DASH + WaypointView.GAP),
			WaypointView.CRAWL * WaypointView.STEP_TIME, 0.001)
