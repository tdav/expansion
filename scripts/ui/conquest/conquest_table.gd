class_name ConquestTable extends Control
## Таблица участников «Завоевания» справа наверху: раунд и ход, участники блоками по командам
## (своя сверху) с созвездиями и статистикой атак, внизу нейтральные. Метки — те же формы и цвета,
## что у точек на карте. Рисуется из rows(), мышь пропускает.

const WIDTH := 344.0
const GAP := 12.0  # от краёв экрана
const ROW := 24.0
const PAD := 8.0
const TITLE_HEIGHT := 28.0
const NAME_X := 34.0
const COLUMNS: Array[Array] = [["Созв.", "held", 168.0], ["Бои", "attacks", 220.0], ["Поб.", "wins", 276.0],
		["Пор.", "losses", 332.0]]  # заголовок, ключ строки, правый край
const ICON := 18.0
const FONT_SIZE := 17
const SMALL_SIZE := 14

var view: GalaxyView  # формы и цвета участников — как на карте
var title: String = ""
var neutral: int = 0
var _rows: Array[Dictionary] = []
# плотнее прочих панелей: под таблицей при крупном масштабе проходят названия созвездий
var back: StyleBoxFlat = UiTheme.box(Color(UiTheme.PANEL, 0.96), Color(UiTheme.ACCENT, 0.3))


func setup(map_view: GalaxyView) -> void:
	view = map_view
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	set_anchors_preset(Control.PRESET_TOP_RIGHT)
	offset_left = -GAP - WIDTH
	offset_right = -GAP
	offset_top = GAP


## Первые строки — когда таблица уже в дереве.
func _ready() -> void:
	refresh()


## Строки по порядку отображения: подзаголовки {"caption", "team"} и участники.
## С командами — блоки «Команда N», своя сверху; без команд — «Вы», затем под «Враги» остальные.
func refresh() -> void:
	var galaxy := view.galaxy
	var own := galaxy.members[0].team
	var ordered := galaxy.members.duplicate()
	ordered.sort_custom(func(a: Galaxy.Member, b: Galaxy.Member) -> bool:
		return [a.team != own, a.team, a.id] < [b.team != own, b.team, b.id])
	var rows_now: Array[Dictionary] = []
	var team := 0
	for member: Galaxy.Member in ordered:
		if member.team != team:
			team = member.team
			rows_now.append({"caption": "Команда %d · %s" % [team, "ваша" if team == own else "враги"], "team": team})
		var held := galaxy.owned_by(member.id).size()
		rows_now.append({"id": member.id, "name": "Вы" if member.id == 1 else "ИИ %d" % member.id,
				"shape": view.shape_of(member.id), "held": held, "attacks": member.attacks, "wins": member.wins,
				"losses": member.losses, "turn": member.id == galaxy.turn, "out": held == 0})
		if own == 0 and member.id == 1:
			rows_now.append({"caption": "Враги", "team": 0})
	_rows = rows_now
	title = "Раунд %d · Ход: %s" % [galaxy.round, "Вы" if galaxy.turn == 1 else "ИИ %d" % galaxy.turn]
	neutral = galaxy.owned_by(0).size()
	# заголовок, шапка столбцов, строки и «Нейтральные»
	offset_bottom = offset_top + PAD * 2.0 + TITLE_HEIGHT + (_rows.size() + 2) * ROW
	queue_redraw()


func rows() -> Array[Dictionary]:
	return _rows


func _draw() -> void:
	var palette := view.palette
	draw_style_box(back, Rect2(Vector2.ZERO, size))
	var y := PAD
	draw_string(palette.font, Vector2(PAD + 4.0, y + 19.0), title, HORIZONTAL_ALIGNMENT_LEFT, -1.0, 19, UiTheme.ACCENT)
	y += TITLE_HEIGHT
	for column: Array in COLUMNS:
		_text(column[0], column[2], y, UiTheme.MUTED, SMALL_SIZE)
	y += ROW
	for row: Dictionary in _rows:
		if row.has("caption"):
			var x := PAD + 4.0
			if row["team"] != 0:
				palette.draw_team_mark(self, row["team"], Vector2(PAD + 9.0, y + ROW / 2.0), 8.0)
				x += 20.0
			draw_string(palette.font, Vector2(x, y + 18.0), row["caption"], HORIZONTAL_ALIGNMENT_LEFT, -1.0,
					SMALL_SIZE + 1, UiTheme.MUTED)
			y += ROW
			continue
		var id: int = row["id"]
		var color := palette.color_of(id)
		if row["turn"]:
			var line := Rect2(3.0, y, size.x - 6.0, ROW)
			draw_rect(line, Color(color, 0.28))
			draw_rect(Rect2(line.position, Vector2(3.0, ROW)), color)
		var center := Vector2(PAD + 11.0, y + ROW / 2.0)
		var ink := UiTheme.MUTED if row["out"] else UiTheme.TEXT
		var mark := Color(Palette.NEUTRAL, 0.6) if row["out"] else color.lightened(0.15)
		draw_texture_rect(GalaxyView.textures[row["shape"]], Rect2(center - Vector2.ONE * ICON / 2.0, Vector2.ONE * ICON),
				false, mark)
		if palette.colorblind and not row["out"]:
			palette.draw_mark(self, id, center, 4.5)
		draw_string(palette.font, Vector2(NAME_X, y + 18.0), row["name"], HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, ink)
		for column: Array in COLUMNS:
			_text(str(row[column[1]]), column[2], y, ink, FONT_SIZE)
		y += ROW
	draw_texture_rect(GalaxyView.textures[GalaxyView.Shape.DOT],
			Rect2(Vector2(PAD + 11.0, y + ROW / 2.0) - Vector2.ONE * ICON / 2.0, Vector2.ONE * ICON), false, Palette.NEUTRAL)
	draw_string(palette.font, Vector2(NAME_X, y + 18.0), "Нейтральные: %d" % neutral, HORIZONTAL_ALIGNMENT_LEFT, -1.0,
			FONT_SIZE, UiTheme.MUTED)


## Строка, прижатая правым краем к right.
func _text(text: String, right: float, top: float, color: Color, font_size: int) -> void:
	var font := view.palette.font
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size).x
	draw_string(font, Vector2(right - width, top + 18.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
