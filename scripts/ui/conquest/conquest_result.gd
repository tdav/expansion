extends MenuScreen
## Итог партии «Завоевания»: победа или поражение и краткая статистика.
## Файл сохранения к этому моменту уже удалён; по выходе с экрана партия забывается.
## Эмблема итога раскрывается (победа — звезда с лучами, поражение — гаснущее кольцо с разломом),
## цифры отсчитываются от нуля.

const BLOOM_TIME := 0.7  # с, раскрытие эмблемы
const COUNT_TIME := 0.6  # с, отсчёт каждой цифры
const COUNT_STAGGER := 0.12  # с, задержка между цифрами

## Переход по пути сцены; тесты подменяют.
var navigate: Callable = SceneRouter.goto_scene
var emblem: Control = Control.new()
var won: bool = false
var bloom: float = 0.0  # 0..1 — раскрытие эмблемы
var clock: float = 0.0


func _init() -> void:
	super()
	var galaxy := ConquestService.galaxy
	if galaxy == null:
		title = "Итог партии"
	elif galaxy.outcome() == Galaxy.Outcome.WON:
		title = "Галактика завоёвана"
	else:
		title = "Галактика потеряна"


func build() -> void:
	(footer.get_child(0) as Button).text = "В меню"
	button(footer, "Новая галактика",
			func() -> void: navigate.call(ConquestService.SETUP_SCENE), true).grab_focus()
	var galaxy := ConquestService.galaxy
	if galaxy == null:
		return
	var column := panel_column(460.0)
	won = galaxy.outcome() == Galaxy.Outcome.WON
	emblem.custom_minimum_size = Vector2(0.0, 150.0)
	emblem.draw.connect(_draw_emblem)
	column.add_child(emblem)
	var tween := create_tween().set_parallel()
	tween.tween_property(self, "bloom", 1.0, BLOOM_TIME).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var summary := Label.new()
	summary.text = "У противников не осталось ни одного созвездия." if galaxy.outcome() == Galaxy.Outcome.WON \
			else "У вашей стороны не осталось ни одного созвездия."
	summary.theme_type_variation = &"MutedLabel"
	summary.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	summary.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(summary)
	column.add_theme_constant_override("separation", 24)  # воздух между пояснением и цифрами
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("v_separation", 12)
	column.add_child(grid)
	for row: Array in [["Раундов", galaxy.round], ["Боёв", galaxy.battles],
			["Ваших созвездий", galaxy.owned_by(1).size()]]:
		var value := Label.new()
		value.text = "0"
		value.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		value.add_theme_color_override("font_color", Color(PlayerState.DEFAULT_COLORS[0]))
		field(grid, row[0], value)
		tween.tween_method(func(shown: float) -> void: value.text = str(roundi(shown)), 0.0, float(row[1]), COUNT_TIME) \
				.set_delay(0.25 + COUNT_STAGGER * grid.get_child_count() / 2.0).set_ease(Tween.EASE_OUT) \
				.set_trans(Tween.TRANS_CUBIC)


func _process(delta: float) -> void:
	clock += delta
	emblem.queue_redraw()


## Победа: звезда с лучами цвета игрока медленно вращается; поражение: кольцо с разломом гаснет и сжимается.
## Только сплошные линии — без пунктирных колец.
func _draw_emblem() -> void:
	var center := emblem.size / 2.0
	var k := clampf(bloom, 0.0, 1.2)
	if won:
		var color := Color(PlayerState.DEFAULT_COLORS[0])
		for i: int in 4:
			emblem.draw_circle(center, (26.0 + 14.0 * i) * k, Color(color, 0.07), true, -1.0, true)
		var spin := clock * 0.35
		for i: int in 12:
			var dir := Vector2.from_angle(spin + TAU * i / 12.0)
			var reach := (62.0 + 8.0 * sin(clock * 2.0 + i)) * k
			emblem.draw_line(center + dir * 44.0 * k, center + dir * reach, Color(color, 0.55 * minf(k, 1.0)), 2.0, true)
		var star := PackedVector2Array()
		for i: int in 10:
			star.append(center + Vector2.from_angle(-PI / 2.0 + spin * 0.5 + TAU * i / 10.0) * (38.0 if i % 2 == 0 else 16.0) * k)
		emblem.draw_colored_polygon(star, color.lightened(0.25))
		emblem.draw_circle(center, 7.0 * k, Color.WHITE, true, -1.0, true)
	else:
		var color := UiTheme.DANGER
		var fade := minf(k, 1.0)
		var radius := lerpf(70.0, 48.0, fade)
		emblem.draw_circle(center, radius + 10.0, Color(color, 0.08 * fade), true, -1.0, true)
		# кольцо с одним разломом: созвездие, которое не удержали
		var gap := 0.35 + 0.08 * sin(clock * 1.5)
		emblem.draw_arc(center, radius, -PI / 4.0 + gap, -PI / 4.0 + TAU - gap, 64, Color(color, 0.85 * fade), 4.0, true)
		emblem.draw_circle(center, 10.0, Color(color.darkened(0.3), fade), true, -1.0, true)


func back() -> void:
	navigate.call(SceneRouter.MENU_SCENE)


func _exit_tree() -> void:
	ConquestService.galaxy = null
