class_name UpgradeMenu extends CanvasLayer
## Радиальное меню звезды: «Щит» слева, «Производство» справа. У звезды с апгрейдом кнопка
## другого типа переводит на него (бесплатно, до уровня 1) и недоступна, пока идёт пауза перевода.

const GAP := 18.0  # px от края звезды до кнопки
const KINDS: Array[StarState.Upgrade] = [StarState.Upgrade.SHIELD, StarState.Upgrade.PROD]
const TITLES: Array[String] = ["Щит (Q)", "Производство (E)"]
const SWITCH_TITLES: Array[String] = ["Перевести на защиту (Q)", "Перевести на производство (E)"]

var game: Game
var star_id: int = -1  # -1 — меню закрыто
var buttons: Array[Button] = []


func _init(owner_game: Game) -> void:
	game = owner_game
	layer = 2
	visible = false
	var theme := Hud.make_theme(game.palette.font)
	for kind: StarState.Upgrade in KINDS:
		var button := Hud.make_button("", func() -> void:
			game.upgrade(star_id, kind)
			close())
		button.theme = theme
		button.custom_minimum_size = Vector2(190.0, 64.0)
		add_child(button)
		buttons.append(button)


func open(id: int) -> void:
	star_id = id
	visible = true
	refresh()


func close() -> void:
	star_id = -1
	visible = false


func refresh() -> void:
	if star_id == -1:
		return
	var star := game.sim.star_by_id(star_id)
	if star == null or star.owner != game.local_player_id:
		close()
		return
	var center := game.camera.world_to_screen(star.pos)
	var reach := StarView.RADII[star.size] * game.camera.zoom.x + GAP
	for i: int in KINDS.size():
		var level := star.upgrade_level + 1 if star.upgrade == KINDS[i] else 1
		var price := "ур. %d · цена %d" % [level, Balance.UPGRADE_COST[mini(level, Balance.UPGRADE_COST.size() - 1)]]
		var title := TITLES[i]
		var wait := 0.0
		if star.upgrade != StarState.Upgrade.NONE and star.upgrade != KINDS[i]:
			title = SWITCH_TITLES[i]
			price = "→ уровень 1"
			wait = Balance.switch_cooldown_left(star, game.sim.view_time())
		elif level >= Balance.UPGRADE_COST.size():
			price = "максимум (ур. %d)" % star.upgrade_level
		buttons[i].disabled = wait > 0.0
		buttons[i].tooltip_text = "Перевести можно через %d с" % ceili(wait) if wait > 0.0 else ""
		buttons[i].text = "%s\n%s" % [title, price]
		var button_size := buttons[i].size
		buttons[i].position = center + Vector2(-reach - button_size.x if i == 0 else reach, -button_size.y / 2.0)
	# «Производство» задело бы боевую панель: обе кнопки слева от звезды, одна над другой
	var production := Rect2(buttons[1].position, buttons[1].size)
	if game.hud.keep_clear(production) != production.position:
		for i: int in buttons.size():
			buttons[i].position = center + Vector2(-reach - buttons[i].size.x, 2.0 if i == 1 else -buttons[i].size.y - 2.0)
	# звезда сама под панелью
	var taken := Rect2(buttons[0].position, buttons[0].size).merge(Rect2(buttons[1].position, buttons[1].size))
	var shift := game.hud.keep_clear(taken) - taken.position
	for button: Button in buttons:
		button.position += shift
