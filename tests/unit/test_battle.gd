extends GutTest


func _star(owner: int, ships: float, upgrade: StarState.Upgrade = StarState.Upgrade.NONE, level: int = 0) -> StarState:
	var s := StarState.new()
	s.owner = owner
	s.ships = ships
	s.upgrade = upgrade
	s.upgrade_level = level
	return s


func test_reinforcement_adds_ships() -> void:
	var star := _star(1, 10, StarState.Upgrade.PROD, 1)
	star.waypoint_target = 3
	Battle.arrive(star, 1, 5)
	assert_eq(star.ships, 15.0)
	assert_eq(star.upgrade, StarState.Upgrade.PROD)
	assert_eq(star.waypoint_target, 3)


func test_equal_forces_defender_keeps_star_with_zero() -> void:
	var star := _star(2, 10)
	Battle.arrive(star, 1, 10)
	assert_eq(star.owner, 2)
	assert_eq(star.ships, 0.0)


func test_capture_leaves_remainder() -> void:
	var star := _star(2, 10)
	Battle.arrive(star, 1, 20)
	assert_eq(star.owner, 1)
	assert_eq(star.ships, 10.0)


func test_shield_lvl1_multiplies_defense() -> void:
	var star := _star(2, 10, StarState.Upgrade.SHIELD, 1)
	Battle.arrive(star, 1, 15)
	assert_eq(star.owner, 2)
	assert_eq(star.ships, 0.0)


func test_defender_losses_are_divided_by_shield() -> void:
	var star := _star(2, 10, StarState.Upgrade.SHIELD, 2)
	Battle.arrive(star, 1, 10)
	assert_eq(star.owner, 2)
	assert_eq(star.ships, 5.0)
	assert_eq(star.upgrade_level, 2)


func test_capture_resets_upgrade_and_waypoint() -> void:
	var star := _star(2, 10, StarState.Upgrade.SHIELD, 2)
	star.waypoint_target = 4
	Battle.arrive(star, 1, 30)
	assert_eq(star.owner, 1)
	assert_eq(star.ships, 10.0)
	assert_eq(star.upgrade, StarState.Upgrade.NONE)
	assert_eq(star.upgrade_level, 0)
	assert_eq(star.waypoint_target, -1)
