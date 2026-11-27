class_name Visibility extends RefCounted
## Туман войны: что игрок видит прямо сейчас. Правила партии он не меняет, ИИ его не учитывает.
## Память «увиденного раньше» хранит слой вида (FogOfWar).

enum Mode { AUTO, ON, OFF }

const TITLES: Array[String] = ["Авто", "Вкл", "Выкл"]  # по порядку Mode


## Действует ли туман на карте из star_count звёзд при выбранном режиме.
static func enabled(mode: Mode, star_count: int) -> bool:
	return mode == Mode.ON or (mode == Mode.AUTO and star_count > Balance.FOG_MIN_STARS)


## Видимые звёзды (id -> true): свои и соседние с ними по ребру. Варп телепорта действует, только
## когда обе звезды пары свои, — тогда обе и так видны.
## Выбывший игрок — зритель: видит всё.
static func compute(sim: Sim, player_id: int) -> Dictionary:
	var result: Dictionary = {}
	for star: StarState in sim.stars:
		if star.owner != player_id:
			continue
		result[star.id] = true
		for next: int in sim.graph.neighbors(star.id):
			result[next] = true
	if result.is_empty() and not sim.is_alive(player_id):
		for star: StarState in sim.stars:
			result[star.id] = true
	return result


## Свои флоты видны всегда, чужие — на ребре, у которого виден хотя бы один конец.
static func fleet_visible(fleet: FleetState, visible: Dictionary, player_id: int) -> bool:
	if fleet.owner == player_id:
		return true
	return fleet.leg + 1 < fleet.path.size() \
			and (visible.has(fleet.path[fleet.leg]) or visible.has(fleet.path[fleet.leg + 1]))
