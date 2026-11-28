extends GutTest
## Спутники производства: число по уровню, бег, туман и упрощённый вид.


func _view(upgrade: StarState.Upgrade, level: int) -> StarView:
	var star := StarState.new()
	star.owner = 1
	star.upgrade = upgrade
	star.upgrade_level = level
	var view := StarView.new()
	add_child_autofree(view)
	view.bind(star, Palette.new())
	return view


func test_satellite_count_equals_level() -> void:
	for level: int in [1, 2, 3]:
		var orbit := _view(StarState.Upgrade.PROD, level).orbit
		assert_true(orbit.visible and orbit.is_processing())
		assert_eq(orbit.positions().size(), level)


func test_satellites_are_evenly_spaced_outside_the_star() -> void:
	var view := _view(StarState.Upgrade.PROD, 3)
	var points := view.orbit.positions()
	for point: Vector2 in points:
		assert_gt(point.length(), StarView.RADII[view.star.size])
	assert_almost_eq(points[0].distance_to(points[1]), points[1].distance_to(points[2]), 0.01)


func test_higher_level_runs_faster() -> void:
	var turned: Array[float] = []
	for level: int in [1, 2, 3]:
		var orbit := _view(StarState.Upgrade.PROD, level).orbit
		var from := orbit.rotation
		orbit._process(0.1)
		turned.append(wrapf(orbit.rotation - from, 0.0, TAU))
	assert_true(turned[0] > 0.0 and turned[0] < turned[1] and turned[1] < turned[2])


func test_no_satellites_without_production() -> void:
	for upgrade: StarState.Upgrade in [StarState.Upgrade.NONE, StarState.Upgrade.SHIELD]:
		var orbit := _view(upgrade, 0 if upgrade == StarState.Upgrade.NONE else 2).orbit
		assert_false(orbit.visible or orbit.is_processing())


func test_fog_hides_satellites() -> void:
	var view := _view(StarState.Upgrade.PROD, 2)
	view.fogged = true
	view.known_owner = 1
	view.refresh()
	assert_false(view.orbit.visible or view.orbit.is_processing())
	view.fogged = false
	view.refresh()
	assert_true(view.orbit.visible and view.orbit.is_processing())


func test_simple_view_keeps_satellites_still() -> void:
	var view := _view(StarState.Upgrade.PROD, 2)
	view.simple = true
	view.refresh()
	assert_true(view.orbit.visible)
	assert_false(view.orbit.is_processing())


func test_capture_removes_satellites() -> void:
	var view := _view(StarState.Upgrade.PROD, 2)
	view.star.upgrade = StarState.Upgrade.NONE
	view.star.upgrade_level = 0
	view.star.owner = 2
	view.refresh()
	assert_false(view.orbit.visible)
