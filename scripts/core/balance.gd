class_name Balance
## Все числа баланса игры. Менять только здесь.

const PROD := {StarState.Size.S: 0.5, StarState.Size.M: 1.0, StarState.Size.L: 1.5, StarState.Size.XL: 2.0}
const CAP_PER_SIZE := 50  # cap = 50 * (size + 1)
const FLEET_SPEED := 90.0  # px/с
const CLASH_FX_TIME := 0.6  # с игрового времени: столько партия помнит встречу флотов для вспышки
const SHIELD_MULT := [1.0, 1.5, 2.0, 2.5]
const PROD_MULT := [1.0, 1.5, 2.0, 2.5]
const UPGRADE_COST := [0, 20, 40, 60]  # цена уровня i
const UPGRADE_SWITCH_COOLDOWN := 5.0  # с игрового времени между переводами апгрейда одной звезды
const WAYPOINT_BATCH := 1.0  # с игрового времени: раз в пачку звезда с вейпоинтом шлёт весь гарнизон
const PULSAR_PERIOD := 20.0  # с игрового времени между импульсами
const PULSAR_LOSS := 0.3  # доля гарнизона и флотов, с округлением вниз
const PULSAR_RADIUS := 180.0  # px: дальше флоты на рёбрах пульсара не задевает
const TRAP_SPEED_MULT := 0.5
const BLOCKER_OPEN := 15.0  # с: цикл начинается открытым
const BLOCKER_CLOSED := 8.0
## Ступени скорости игры: выбираются перед боем, в бою не меняются. Ядро (Sim.game_speed) их не знает —
## инструменты ставят множитель напрямую.
const GAME_SPEEDS: Array[float] = [0.25, 0.5, 1.0]
const GAME_SPEED_TITLES: Array[String] = ["Медленная", "Нормальная", "Очень быстрая"]
const GAME_SPEED_DEFAULT := 1  # индекс «Нормальной»
const SEND_PCTS := [0.25, 0.5, 0.75, 1.0]
const FIXED_DT := 1.0 / 60.0
const MAX_STEPS_PER_CALL := 30
const MAX_PLAYERS := 6  # на сервере — своя GameHub.MaxMembers
const MAX_TEAMS := 2
## Доля большей команды в суммарной ценности стартовых зон, когда команды разного размера (MapGen)
const TEAM_SHARE_LARGER := 0.7
const MAX_STARS := 200  # звёзд на карте
# Кластеры: на картах больше CLUSTER_MIN_STARS их floor(звёзд / CLUSTER_PER_STARS) - 1
const CLUSTER_MIN_STARS := 100
const CLUSTER_PER_STARS := 50
const CLUSTER_SIZE_MIN := 8
const CLUSTER_SIZE_MAX := 15
const CLUSTER_MAX := 6  # предел ручной настройки в MapGen
const CLUSTER_PROD_BONUS := 0.25  # прибавка производства владельцу всех звёзд кластера
const FOG_MIN_STARS := 100  # туман «авто» включается на картах больше этого
# Значения генератора по умолчанию по числу игроков: звёзд и размер карты (индекс MapGen.SIZES)
const DEFAULT_STARS := {2: 20, 3: 20, 4: 24, 5: 32, 6: 40}
const DEFAULT_MAP_SIZE := {2: 1, 3: 1, 4: 1, 5: 2, 6: 2}
# Завоевание: созвездий в галактике, звёзд в бою за созвездие, раскладок MapGen на бой
const CONQUEST_CONSTELLATIONS := 1000
const CONQUEST_STARS_MIN := 100
const CONQUEST_STARS_MAX := 200
const CONQUEST_MAP_ATTEMPTS := 5


## Индекс ступени скорости, ближайшей к value.
static func speed_index(value: float) -> int:
	var best := 0
	for i: int in GAME_SPEEDS.size():
		if absf(GAME_SPEEDS[i] - value) < absf(GAME_SPEEDS[best] - value):
			best = i
	return best


static func cap(star: StarState) -> float:
	return float(CAP_PER_SIZE * (star.size + 1))


## Сколько кластеров генератор ставит на карту из star_count звёзд.
@warning_ignore("integer_division")
static func cluster_count(star_count: int) -> int:
	return 0 if star_count <= CLUSTER_MIN_STARS else star_count / CLUSTER_PER_STARS - 1


## У нейтрала (owner 0) производства нет; prod_bonus берётся из PlayerState.
static func production(star: StarState, prod_bonus: float = 1.0) -> float:
	if star.owner == 0:
		return 0.0
	var mult: float = PROD_MULT[star.upgrade_level] if star.upgrade == StarState.Upgrade.PROD else 1.0
	return PROD[star.size] * mult * prod_bonus


static func shield_mult(star: StarState) -> float:
	return SHIELD_MULT[star.upgrade_level] if star.upgrade == StarState.Upgrade.SHIELD else 1.0


## Секунд до следующего возможного перевода апгрейда звезды; t — игровое время.
static func switch_cooldown_left(star: StarState, t: float) -> float:
	return maxf(star.switch_ready_at - t, 0.0)


## Все звёзды, кроме блокиратора, открыты всегда; t — игровое время (Sim.elapsed).
static func blocker_open(star: StarState, t: float) -> bool:
	return star.kind != StarState.Kind.BLOCKER \
			or fposmod(t + star.phase, BLOCKER_OPEN + BLOCKER_CLOSED) < BLOCKER_OPEN


## Секунд до смены состояния блокиратора (открыт ↔ закрыт).
static func blocker_time_to_change(star: StarState, t: float) -> float:
	var cycle := BLOCKER_OPEN + BLOCKER_CLOSED
	var into := fposmod(t + star.phase, cycle)
	return (BLOCKER_OPEN if into < BLOCKER_OPEN else cycle) - into


## Секунд до следующего импульса; INF, если звезда не пульсар.
static func pulsar_time_to_pulse(star: StarState, t: float) -> float:
	if star.kind != StarState.Kind.PULSAR:
		return INF
	return PULSAR_PERIOD - fposmod(t + star.phase, PULSAR_PERIOD)


## Множитель скорости флота на ребре a — b.
static func lane_speed_mult(a: StarState, b: StarState) -> float:
	return TRAP_SPEED_MULT if a.kind == StarState.Kind.TRAP or b.kind == StarState.Kind.TRAP else 1.0
