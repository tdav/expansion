class_name Scoreboard extends Control
## Табличка игроков справа наверху (дизайн 2026-11-28-scoreboard-and-web, раздел 1): метка, имя,
## корабли и звёзды, блоками по командам. Рисуется из rows(), мышь пропускает.

const PERIOD := 0.25  # с между обновлениями
const WIDTH := 264.0
const TOP := 62.0  # под кнопкой «Меню»
const RIGHT := 12.0
const ROW := 24.0
const PAD := 8.0
const SHIPS_X := 192.0  # правые края столбцов чисел
const STARS_X := 256.0
const NAME_X := 34.0
const NAME_WIDTH := 108.0  # длинное имя из сети обрезается
const FONT_SIZE := 17
const BACK := Color(0.035, 0.047, 0.09, 0.72)
const TEXT := Color(0.9, 0.92, 0.97)
const DIM := Color(0.6, 0.63, 0.72)
const OUT := Color(0.45, 0.47, 0.53)

var game: Game
var _rows: Array[Dictionary] = []
var back: StyleBoxFlat = StyleBoxFlat.new()


func setup(owner_game: Game) -> void:
	game = owner_game
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	back.bg_color = BACK
	back.set_corner_radius_all(6)
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -RIGHT - WIDTH
	offset_right = -RIGHT
	offset_top = TOP
	var timer := Timer.new()
	timer.wait_time = PERIOD
	timer.autostart = true
	timer.timeout.connect(refresh)
	add_child(timer)


## Первые строки — когда HUD уже в дереве и game.hud назначен.
func _ready() -> void:
	refresh()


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
	_rows = rows_now
	var lines := _rows.size() + 1  # шапка столбцов
	if sim.has_teams():
		var teams: Dictionary = {}
		for row: Dictionary in _rows:
			teams[row["team"]] = true
		lines += teams.size()
	offset_bottom = TOP + lines * ROW + PAD * 2.0
	queue_redraw()


func rows() -> Array[Dictionary]:
	return _rows


func _draw() -> void:
	var palette := game.palette
	draw_style_box(back, Rect2(Vector2.ZERO, size))
	var y := PAD
	_text("Корабли", SHIPS_X, y, DIM, 14)
	_text("Звёзды", STARS_X, y, DIM, 14)
	y += ROW
	var team := 0
	for row: Dictionary in _rows:
		if row["team"] != team:
			team = row["team"]
			palette.draw_team_mark(self, team, Vector2(PAD + 9.0, y + ROW / 2.0), 8.0)
			draw_string(palette.font, Vector2(PAD + 24.0, y + 18.0), "Команда %d" % team,
					HORIZONTAL_ALIGNMENT_LEFT, -1.0, 15, DIM)
			y += ROW
		var id: int = row["id"]
		var color := palette.color_of(id)
		if row["local"]:
			var line := Rect2(3.0, y, size.x - 6.0, ROW)
			draw_rect(line, Color(color, 0.22))
			draw_rect(Rect2(line.position, Vector2(3.0, ROW)), color)
		var center := Vector2(PAD + 11.0, y + ROW / 2.0)
		if palette.colorblind:
			palette.draw_mark(self, id, center, 7.0)
		else:
			draw_circle(center, 6.0, color, true, -1.0, true)
		var ink := TEXT
		if row["out"]:
			ink = OUT
			draw_circle(center, 9.0, Color(BACK, 0.65))  # метка выбывшего тускнеет
		draw_string(palette.font, Vector2(NAME_X, y + 18.0), row["name"], HORIZONTAL_ALIGNMENT_LEFT,
				NAME_WIDTH, FONT_SIZE, ink)
		_text("?" if row["hidden"] else str(row["ships"]), SHIPS_X, y, ink, FONT_SIZE)
		_text("?" if row["hidden"] else str(row["stars"]), STARS_X, y, ink, FONT_SIZE)
		y += ROW


## Строка, прижатая правым краем к right.
func _text(text: String, right: float, top: float, color: Color, font_size: int) -> void:
	var font := game.palette.font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	draw_string(font, Vector2(right - width, top + 18.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			font_size, color)
