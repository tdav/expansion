class_name UiTheme
## Неоновая тема меню: тёмные панели, голубые контуры, Exo 2 (дизайн §5.5).

const FONT_FILE := preload("res://assets/fonts/Exo2-Variable.ttf")
const ACCENT := Color("#4fc3f7")
const DANGER := Color("#ef5350")
const BACKGROUND := Color("#0b0e1a")
const PANEL := Color(0.055, 0.075, 0.14, 0.88)
const TEXT := Color("#e6f4ff")
const MUTED := Color(0.9, 0.96, 1.0, 0.55)
const FONT_SIZE := 22
const TITLE_SIZE := 44
const LOGO_SIZE := 92


static func font(weight: int) -> FontVariation:
	var result := FontVariation.new()
	result.base_font = FONT_FILE
	result.variation_opentype = {TextServerManager.get_primary_interface().name_to_tag("wght"): weight}
	return result


## Прямоугольник с неоновым контуром; glow > 0 добавляет свечение цвета контура.
static func box(fill: Color, border: Color, width: int = 2, glow: int = 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(width)
	style.set_corner_radius_all(8)
	style.shadow_color = Color(border, 0.35)
	style.shadow_size = glow
	style.set_content_margin_all(8.0)
	style.content_margin_left = 18.0
	style.content_margin_right = 18.0
	return style


## Типы: Button и вариации PrimaryButton, TitleLabel, LogoLabel, MutedLabel.
static func build() -> Theme:
	var theme := Theme.new()
	theme.default_font = font(500)
	theme.default_font_size = FONT_SIZE

	theme.set_stylebox("normal", "Button", box(PANEL, Color(ACCENT, 0.45)))
	theme.set_stylebox("hover", "Button", box(Color(ACCENT, 0.18), ACCENT, 2, 8))
	theme.set_stylebox("pressed", "Button", box(Color(ACCENT, 0.32), ACCENT, 2, 8))
	theme.set_stylebox("disabled", "Button", box(Color(PANEL, 0.5), Color(1.0, 1.0, 1.0, 0.14)))
	# Без свечения: тень StyleBoxFlat просвечивает сквозь прозрачную заливку и красит кнопку серым.
	theme.set_stylebox("focus", "Button", box(Color.TRANSPARENT, Color.WHITE))
	for color_name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
			"font_hover_pressed_color"]:
		theme.set_color(color_name, "Button", TEXT)
	theme.set_color("font_disabled_color", "Button", Color(TEXT, 0.35))

	theme.set_type_variation("PrimaryButton", "Button")
	theme.set_stylebox("normal", "PrimaryButton", box(Color(ACCENT, 0.85), ACCENT, 2, 6))
	theme.set_stylebox("hover", "PrimaryButton", box(ACCENT.lightened(0.25), Color.WHITE, 2, 12))
	theme.set_stylebox("pressed", "PrimaryButton", box(ACCENT.darkened(0.15), Color.WHITE, 2, 12))
	for color_name: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color",
			"font_hover_pressed_color"]:
		theme.set_color(color_name, "PrimaryButton", BACKGROUND)

	# Флажки наследуют Button — без рамки вокруг всей строки.
	for state: String in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		theme.set_stylebox(state, "CheckButton", StyleBoxEmpty.new())

	var track := box(Color(1.0, 1.0, 1.0, 0.12), Color.TRANSPARENT, 0)
	var filled := box(ACCENT, Color.TRANSPARENT, 0)
	for style: StyleBoxFlat in [track, filled]:
		style.set_content_margin_all(3.0)
	theme.set_stylebox("slider", "HSlider", track)
	theme.set_stylebox("grabber_area", "HSlider", filled)
	theme.set_stylebox("grabber_area_highlight", "HSlider", filled)

	theme.set_color("font_color", "Label", TEXT)
	for variation: Array in [["TitleLabel", TITLE_SIZE, ACCENT], ["LogoLabel", LOGO_SIZE, Color.WHITE],
			["MutedLabel", FONT_SIZE - 3, MUTED]]:
		theme.set_type_variation(variation[0], "Label")
		theme.set_font_size("font_size", variation[0], variation[1])
		theme.set_color("font_color", variation[0], variation[2])
	theme.set_font("font", "TitleLabel", font(700))
	theme.set_font("font", "LogoLabel", font(800))
	theme.set_color("font_outline_color", "LogoLabel", Color(ACCENT, 0.45))
	theme.set_constant("outline_size", "LogoLabel", 14)

	theme.set_stylebox("panel", "PanelContainer", box(PANEL, Color(ACCENT, 0.3)))
	theme.set_stylebox("panel", "PopupMenu", box(Color(PANEL, 1.0), Color(ACCENT, 0.6)))
	theme.set_stylebox("hover", "PopupMenu", box(Color(ACCENT, 0.25), ACCENT, 1))
	theme.set_stylebox("normal", "LineEdit", box(Color(0.02, 0.03, 0.07, 0.9), Color(ACCENT, 0.45), 1))
	theme.set_stylebox("focus", "LineEdit", box(Color.TRANSPARENT, ACCENT, 2))
	theme.set_color("font_color", "LineEdit", TEXT)
	return theme
