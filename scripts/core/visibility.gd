class_name Visibility extends RefCounted
## Туман войны: что игрок видит прямо сейчас. Правила партии он не меняет, ИИ его не учитывает.
## Память «увиденного раньше» хранит слой вида (FogOfWar).

enum Mode { AUTO, ON, OFF }

const TITLES: Array[String] = ["Авто", "Вкл", "Выкл"]  # по порядку Mode


## Действует ли туман на карте из star_count звёзд при выбранном режиме.
static func enabled(mode: Mode, star_count: int) -> bool:
	return mode == Mode.ON or (mode == Mode.AUTO and star_count > Balance.FOG_MIN_STARS)


## Видимые звёзды (id -> true): свои и союзные плюс соседние с ними по ребру. Варп телепорта
## действует, только когда обе звезды пары свои или союзные, — тогда обе и так видны.
## Выбывший игрок без живых союзников — зритель: видит всё. После конца партии всё видно всем.
static func compute(sim: Sim, player_id: int) -> Dictionary:
	var result: Dictionary = {}
	for star: StarState in sim.stars:
		if not sim.friendly(star.owner, player_id):
			continue
		result[star.id] = true
		for next: int in sim.graph.neighbors(star.id):
			result[next] = true
	if sim.is_over or (result.is_empty() and not sim.side_alive(player_id)):
		for star: StarState in sim.stars:
			result[star.id] = true
	return result


## Свои и союзные (когда задан sim) флоты видны всегда, чужие — на ребре, у которого виден хотя бы
## один конец.
static func fleet_visible(fleet: FleetState, visible: Dictionary, player_id: int, sim: Sim = null) -> bool:
	if fleet.owner == player_id or (sim != null and sim.are_allies(fleet.owner, player_id)):
		return true
	return fleet.leg + 1 < fleet.path.size() \
			and (visible.has(fleet.path[fleet.leg]) or visible.has(fleet.path[fleet.leg + 1]))
