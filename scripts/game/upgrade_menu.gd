class_name UpgradeMenu extends CanvasLayer
## Радиальное меню звезды: «Щит» слева, «Производство» справа.

const GAP := 18.0  # px от края звезды до кнопки
const KINDS: Array[StarState.Upgrade] = [StarState.Upgrade.SHIELD, StarState.Upgrade.PROD]
const TITLES: Array[String] = ["Щит (Q)", "Производство (E)"]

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
		if star.upgrade != StarState.Upgrade.NONE and star.upgrade != KINDS[i]:
			price = "занято другим"
		elif level >= Balance.UPGRADE_COST.size():
			price = "максимум (ур. %d)" % star.upgrade_level
		buttons[i].text = "%s\n%s" % [TITLES[i], price]
		var button_size := buttons[i].size
		buttons[i].position = center + Vector2(-reach - button_size.x if i == 0 else reach, -button_size.y / 2.0)
