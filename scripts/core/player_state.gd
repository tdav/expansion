class_name PlayerState extends RefCounted
## Участник партии. В словаре is_ai и is_remote называются "ai" и "remote".

enum Difficulty { EASY, NORMAL, HARD }

const DIFFICULTY_NAMES: Array[String] = ["easy", "normal", "hard"]
# Цвета игроков 1..Balance.MAX_PLAYERS (дизайн §5.5)
const DEFAULT_COLORS: Array[String] = ["#4fc3f7", "#ef5350", "#ffca28", "#ab47bc", "#388e3c", "#ff94c2"]

const TEAM_MODE_TITLES: Array[String] = ["Нет", "2 команды"]  # выбор режима в меню

var id: int = 1
var color: Color = Color.WHITE
var is_ai: bool = false
var difficulty: Difficulty = Difficulty.NORMAL
var aggression: float = 0.5
var is_remote: bool = false  # сетевой человек
var prod_bonus: float = 1.0  # Hard ИИ = 1.1
var team: int = 0  # 0 — без команды, иначе 1..Balance.MAX_TEAMS


## Команда игрока номер index (с нуля) из count, пока её не выбрали: первая половина — в первой.
static func default_team(index: int, count: int) -> int:
	return 1 if index < ceili(count / 2.0) else 2


## Годится ли расстановка по командам: либо команд нет совсем, либо в каждой хотя бы один игрок
## и без команды никого.
static func teams_valid(teams: Array) -> bool:
	if teams.all(func(t: int) -> bool: return t == 0):
		return true
	return not teams.has(0) and range(1, Balance.MAX_TEAMS + 1).all(func(t: int) -> bool: return teams.has(t))


func to_dict() -> Dictionary:
	var d := {
		"id": id,
		"color": "#" + color.to_html(false),
		"ai": is_ai,
		"difficulty": DIFFICULTY_NAMES[difficulty],
		"aggression": aggression,
		"remote": is_remote,
		"prod_bonus": prod_bonus,
	}
	# без команды поля нет: старые уровни и снимки не меняются
	if team != 0:
		d["team"] = team
	return d


static func from_dict(d: Dictionary) -> PlayerState:
	var p := PlayerState.new()
	p.id = int(d.get("id", 1))
	p.color = Color(d.get("color", DEFAULT_COLORS[clampi(p.id - 1, 0, Balance.MAX_PLAYERS - 1)]) as String)
	p.is_ai = bool(d.get("ai", false))
	p.difficulty = maxi(DIFFICULTY_NAMES.find(d.get("difficulty", "normal")), 0) as Difficulty
	p.aggression = float(d.get("aggression", 0.5))
	p.is_remote = bool(d.get("remote", false))
	p.prod_bonus = float(d.get("prod_bonus", 1.0))
	p.team = int(d.get("team", 0))
	return p
