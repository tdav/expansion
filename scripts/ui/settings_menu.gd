extends MenuScreen
## Настройки: изменения применяются и сохраняются сразу.

const SCALES: Array[float] = [1.0, 1.1, 1.25, 1.5]
const SKIN_TITLES := {&"default": "Классика", &"hex": "Соты", &"ring": "Кольцо", &"spark": "Искра", &"core": "Ядро"}


func _init() -> void:
	super()
	title = "Настройки"


func build() -> void:
	var column := panel_column(760.0)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 32)
	grid.add_theme_constant_override("v_separation", 8)
	column.add_child(grid)

	for spec: Array in [["master_volume", "Общая громкость"], ["music_volume", "Музыка"], ["sfx_volume", "Звуки"]]:
		var slider := HSlider.new()
		slider.max_value = 1.0
		slider.step = 0.05
		slider.value = SettingsService.get(spec[0])
		slider.custom_minimum_size = Vector2(360.0, 32.0)
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.value_changed.connect(change.bind(spec[0]))
		field(grid, spec[1], slider)

	for spec: Array in [["fullscreen", "Полный экран"], ["vsync", "Вертикальная синхронизация"],
			["colorblind", "Метки для дальтоников"],
			["match_log", "Запись партии (для разработчика)"]]:
		# в браузере кадры задаёт сама страница, VSync не переключается, а файл записи не достать
		if web and spec[0] in ["vsync", "match_log"]:
			continue
		var check := CheckButton.new()
		check.button_pressed = SettingsService.get(spec[0])
		check.toggled.connect(change.bind(spec[0]))
		if spec[0] == "fullscreen":
			SettingsService.fullscreen_changed.connect(check.set_pressed_no_signal)
		field(grid, spec[1], check)
		check.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN

	var scale_option := OptionButton.new()
	for i: int in SCALES.size():
		scale_option.add_item("%d %%" % roundi(SCALES[i] * 100.0))
		if SCALES[i] <= SettingsService.ui_scale + 0.001:
			scale_option.select(i)
	scale_option.item_selected.connect(func(index: int) -> void: change(SCALES[index], "ui_scale"))
	field(grid, "Масштаб интерфейса", scale_option)

	var skin_option := OptionButton.new()
	var unlocked := SaveService.unlocked_skins()
	for i: int in Skins.ALL.size():
		var id: StringName = Skins.ALL[i]
		var open := unlocked.has(id)
		skin_option.add_item(SKIN_TITLES[id] if open else "%s — нужно ★ %d" % [SKIN_TITLES[id], Skins.required_stars(id)])
		skin_option.set_item_disabled(i, not open)
		if open and id == SettingsService.skin:
			skin_option.select(i)
	skin_option.item_selected.connect(func(index: int) -> void: change(Skins.ALL[index] as StringName, "skin"))
	field(grid, "Стиль ваших звёзд", skin_option)

	var name_edit := LineEdit.new()
	name_edit.text = SettingsService.player_name
	name_edit.max_length = 24
	name_edit.text_changed.connect(change.bind("player_name"))
	field(grid, "Имя игрока", name_edit)

	var reset := button(column, "Сбросить прогресс…", func() -> void:
		var dialog := ModalDialog.new("Удалить звёзды и открытые уровни кампании? Отменить это нельзя.", "Сбросить")
		dialog.confirmed.connect(func() -> void:
			SaveService.reset_progress()
			# Закрытые теперь стили недоступны.
			change(&"default", "skin")
			skin_option.select(0)
			for i: int in range(1, Skins.ALL.size()):
				skin_option.set_item_disabled(i, true)
				skin_option.set_item_text(i, "%s — нужно ★ %d" % [SKIN_TITLES[Skins.ALL[i]], Skins.required_stars(Skins.ALL[i])]))
		add_child(dialog))
	reset.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	reset.add_theme_color_override("font_color", UiTheme.DANGER)


## Порядок аргументов (значение, ключ) — под bind() у сигналов с одним параметром.
func change(value: Variant, key: String) -> void:
	SettingsService.set(key, value)
	SettingsService.apply()
	SettingsService.save()
