class_name Balance
## Все числа баланса игры. Менять только здесь.

const PROD := {StarState.Size.S: 0.5, StarState.Size.M: 1.0, StarState.Size.L: 1.5, StarState.Size.XL: 2.0}
const CAP_PER_SIZE := 50  # cap = 50 * (size + 1)
const FLEET_SPEED := 90.0  # px/с
const CLASH_FX_TIME := 0.6  # с игрового времени: столько партия помнит встречу флотов для вспышки
const SHIELD_MULT := [1.0, 1.5, 2.0]
const PROD_MULT := [1.0, 1.5, 2.0]
const UPGRADE_COST := [0, 20, 40]  # цена уровня i
const GAME_SPEED_MIN := 0.5
const GAME_SPEED_MAX := 3.0
const GAME_SPEED_STEP := 0.25
const SEND_PCTS := [0.25, 0.5, 0.75, 1.0]
const FIXED_DT := 1.0 / 60.0
const MAX_STEPS_PER_CALL := 30


static func cap(star: StarState) -> float:
	return float(CAP_PER_SIZE * (star.size + 1))


## У нейтрала (owner 0) производства нет; prod_bonus берётся из PlayerState.
static func production(star: StarState, prod_bonus: float = 1.0) -> float:
	if star.owner == 0:
		return 0.0
	var mult: float = PROD_MULT[star.upgrade_level] if star.upgrade == StarState.Upgrade.PROD else 1.0
	return PROD[star.size] * mult * prod_bonus


static func shield_mult(star: StarState) -> float:
	return SHIELD_MULT[star.upgrade_level] if star.upgrade == StarState.Upgrade.SHIELD else 1.0
