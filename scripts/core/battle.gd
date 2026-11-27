class_name Battle
## Разрешение боя при прибытии флота (mydocs/tasks.md §B.3).


## ally — звезда союзника: флот вливается в гарнизон и становится кораблями её владельца.
static func arrive(star: StarState, owner: int, ships: int, ally: bool = false) -> void:
	if ally or star.owner == owner:
		star.ships += ships
		return
	var mult := Balance.shield_mult(star)
	var defenders := star.ships * mult
	if ships > defenders:
		star.owner = owner
		star.ships = ships - defenders
		star.upgrade = StarState.Upgrade.NONE
		star.upgrade_level = 0
		star.waypoint_target = -1
	else:
		star.ships = (defenders - ships) / mult
