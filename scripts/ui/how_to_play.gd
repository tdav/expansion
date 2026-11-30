extends MenuScreen
## «Как играть»: краткие правила и вход в туториал, когда он появится (W4-C).

const TUTORIAL := "res://scenes/tutorial/Tutorial.tscn"
const SECTIONS: Array[Array] = [
	["Цель", "Захватите все звёзды соперников."],
	["Корабли", "Ваши звёзды строят корабли. Корабли летят только по маршрутам и проходят насквозь через ваши звёзды."],
	["Отправка", "Левой кнопкой выберите свою звезду (Shift — добавить, рамка — несколько, Ctrl+A — все), затем щёлкните по цели. Клавиши 1–4 — доля отправки: 25, 50, 75 или 100 %; то же — щелчки по кнопке «Отправка» на панели справа вверху."],
	["Снабжение", "Протяните правой кнопкой от своей звезды к другой — все её корабли, и новые, и стоявшие, будут улетать туда сами. Несколько звёзд: выделите их и щёлкните правой по цели. Отмена: повторите щелчок по той же цели или, без другого выделения, щёлкните правой по самой звезде."],
	["Улучшения", "Двойной щелчок по своей звезде открывает меню. Q — щит, E — производство."],
	["Аномалии", "Зелёная искра на маршруте — подарок: первый флот, пролетевший через неё, получает указанное число кораблей. Кольцо и таймер показывают, сколько ей осталось."],
	["Управление боем", "Время, ходы, силы игроков — на панели справа вверху; остальной экран — карта. Пробел — пауза. Скорость боя выбирается перед игрой и в бою не меняется. Колесо — масштаб, WASD — сдвиг карты, Home — вся карта, Esc или кнопка «Меню» — меню паузы."],
]


func _init() -> void:
	super()
	title = "Как играть"


func build() -> void:
	var column := panel_column(980.0)
	for section: Array in SECTIONS:
		var heading := Label.new()
		heading.text = section[0]
		heading.add_theme_color_override("font_color", UiTheme.ACCENT)
		column.add_child(heading)
		var text := Label.new()
		text.text = section[1]
		text.theme_type_variation = &"MutedLabel"
		text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		column.add_child(text)
	if ResourceLoader.exists(TUTORIAL):
		button(footer, "Пройти обучение", SceneRouter.goto_scene.bind(TUTORIAL), true)
	else:
		var soon := Label.new()
		soon.text = "Интерактивное обучение — скоро."
		soon.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		column.add_child(soon)
