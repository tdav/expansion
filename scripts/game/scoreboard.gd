class_name Scoreboard extends Control
## Табличка игроков в боевой панели (дизайн 2026-11-28-scoreboard-and-web, раздел 1): метка, имя,
## корабли и звёзды, блоками по командам. Рисуется из rows(), мышь пропускает. Фон — у панели.

signal changed  # строки стали другими

const PERIOD := 0.25  # с между обновлениями
const ROW := 24.0
const ROW_COMPACT := 20.0
const SHIPS_X := 184.0  # правые края столбцов чисел
const STARS_X := 248.0
const NAME_X := 26.0
const NAME_WIDTH := 108.0  # длинное имя из сети обрезается
const FONT_SIZE := 17
const BACK := Color(0.035, 0.047, 0.09, 0.72)
const TEXT := Color(0.9, 0.92, 0.97)
const DIM := Color(0.6, 0.63, 0.72)
const OUT := Color(0.45, 0.47, 0.53)
const LINE := Color(DIM, 0.3)
const LINE_HEIGHT := 2.0  # px: при 1280×720 интерфейс мельче в 1,25 раза, тоньше — черта пропадает

var game: Game
var _rows: Array[Dictionary] = []
var row_height: float = ROW


func setup(owner_game: Game) -> void:
	game = owner_game
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var timer := Timer.new()
	timer.wait_time = PERIOD
	timer.autostart = true
	timer.timeout.connect(refresh)
	add_child(timer)


## Первые строки — когда HUD уже в дереве и game.hud назначен.
func _ready() -> void:
	refresh()


## Высота строки; по ней — высота таблички. Число строк за партию не меняется.
func set_row(height: float) -> void:
	row_height = height
	var lines := game.sim.players.size() + 1  # шапка столбцов
	var teams: Dictionary = {}
	for player: PlayerState in game.sim.players:
		if player.team != 0:
			teams[player.team] = true
	custom_minimum_size.y = (lines + teams.size()) * height
	queue_redraw()


## Строки в порядке отображения: своя команда сверху; внутри блока — видимые по убыванию кораблей,
## затем скрытые туманом по id (порядок не должен выдавать их силу), затем выбывшие.
func refresh() -> void:
	var sim := game.sim
	var local := game.local_player_id
	var rows_now: Array[Dictionary] = []
	for player: PlayerState in sim.players:
		var out := not sim.is_alive(player.id)
		# то же правило, что у полосы «Силы»: под туманом видны только свои и союзники
		var concealed := not out and game.fog != null and not sim.friendly(player.id, local)
		var held := 0
		for star: StarState in sim.stars:
			if star.owner == player.id:
				held += 1
		rows_now.append({"team": player.team, "id": player.id, "name": game.player_name(player.id),
				"ships": 0 if concealed else game.hud.ships_of(player.id), "stars": 0 if concealed else held,
				"hidden": concealed, "out": out, "local": player.id == local})
	var own := sim.team_of(local)
	rows_now.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return [a["team"] != own, a["team"], a["out"], a["hidden"], -int(a["ships"]), a["id"]] \
				< [b["team"] != own, b["team"], b["out"], b["hidden"], -int(b["ships"]), b["id"]])
	if rows_now == _rows:
		return
	_rows = rows_now
	queue_redraw()
	changed.emit()


func rows() -> Array[Dictionary]:
	return _rows


func _draw() -> void:
	var palette := game.palette
	var y := 0.0
	var shift := row_height / 2.0 + 6.0  # от верха строки до базовой линии
	draw_string(palette.font, Vector2(0.0, shift), "Игроки", HORIZONTAL_ALIGNMENT_LEFT, -1.0, 14, DIM)
	draw_rect(Rect2(52.0, row_height / 2.0, SHIPS_X - 62.0 - 52.0, LINE_HEIGHT), LINE)
	_text("Корабли", SHIPS_X, y, DIM, 14)
	_text("Звёзды", STARS_X, y, DIM, 14)
	y += row_height
	var team := 0
	for row: Dictionary in _rows:
		if row["team"] != team:
			team = row["team"]
			palette.draw_team_mark(self, team, Vector2(9.0, y + row_height / 2.0), 8.0)
			draw_string(palette.font, Vector2(24.0, y + shift), "Команда %d" % team,
					HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, DIM)
			y += row_height
		var id: int = row["id"]
		var color := palette.color_of(id)
		if row["local"]:
			# полоса своей строки заходит на поля панели
			var line := Rect2(-5.0, y, size.x + 10.0, row_height)
			draw_rect(line, Color(color, 0.22))
			draw_rect(Rect2(line.position, Vector2(3.0, row_height)), color)
		var center := Vector2(11.0, y + row_height / 2.0)
		if palette.colorblind:
			palette.draw_mark(self, id, center, 7.0)
		else:
			draw_circle(center, 6.0, color, true, -1.0, true)
		var ink := TEXT
		if row["out"]:
			ink = OUT
			draw_circle(center, 9.0, Color(BACK, 0.65))  # метка выбывшего тускнеет
		draw_string(palette.font, Vector2(NAME_X, y + shift), row["name"], HORIZONTAL_ALIGNMENT_LEFT,
				NAME_WIDTH, FONT_SIZE, ink)
		_text("?" if row["hidden"] else str(row["ships"]), SHIPS_X, y, ink, FONT_SIZE)
		_text("?" if row["hidden"] else str(row["stars"]), STARS_X, y, ink, FONT_SIZE)
		y += row_height


## Строка, прижатая правым краем к right.
func _text(text: String, right: float, top: float, color: Color, font_size: int) -> void:
	var font := game.palette.font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	draw_string(font, Vector2(right - width, top + row_height / 2.0 + 6.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			font_size, color)
