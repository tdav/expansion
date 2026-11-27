class_name GameFx extends Node2D
## Обратная связь партии (§C.4): вспышки захвата и отправки, число у курсора при перетаскивании,
## замедление на последней звезде врага и музыка боя/финала. Только читает Sim.
## Использование: GameFx.new() → добавить в мир → setup(game).

const CAPTURE_SPARKS := 24
const LOSS_SPARKS := 36
const LAUNCH_SPARKS := 8
const FONT_SIZE := 26

var game: Game
var slow_mo: SlowMo = SlowMo.new()
var music: StringName = &"battle"


## Трек после захвата: финальный, пока у всех врагов вместе осталась одна звезда или меньше.
## Начинает его только потеря звезды врагом: на карте 1×1 враг с одной звездой — это ещё начало боя.
static func music_for(sim: Sim, local_id: int, old_owner: int, current: StringName) -> StringName:
	if enemy_stars(sim, local_id) > 1:
		return &"battle"
	var enemy_lost := old_owner != 0 and not sim.friendly(old_owner, local_id)
	return &"finale" if enemy_lost else current


static func enemy_stars(sim: Sim, local_id: int) -> int:
	var count := 0
	for star: StarState in sim.stars:
		if star.owner != 0 and not sim.friendly(star.owner, local_id):
			count += 1
	return count


func _init() -> void:
	add_child(slow_mo)


func setup(owner_game: Game) -> void:
	game = owner_game
	game.sim.star_captured.connect(_on_star_captured)
	game.sim.fleet_launched.connect(_on_fleet_launched)
	game.state_changed.connect(_on_state_changed)


func _on_star_captured(star_id: int, old_owner: int, new_owner: int) -> void:
	var star := game.sim.star_by_id(star_id)
	var lost := old_owner == game.local_player_id
	var tint := Game.LOSS_COLOR if lost else game.palette.color_of(new_owner)
	if game.fog == null or game.fog.is_visible(star_id) or lost or new_owner == game.local_player_id:
		add_child(Burst.new(star.pos, tint, StarView.RADII[star.size], LOSS_SPARKS if lost else CAPTURE_SPARKS))
	# последняя звезда врага взята нами
	if new_owner == game.local_player_id and old_owner != 0 and enemy_stars(game.sim, game.local_player_id) == 0:
		slow_mo.start()
	music = music_for(game.sim, game.local_player_id, old_owner, music)
	AudioService.play_music(music)


func _on_fleet_launched(fleet_id: int) -> void:
	# вейпоинты шлют по кораблю на каждом шаге — без эффекта
	if game.stepping:
		return
	for fleet: FleetState in game.sim.fleets:
		if fleet.id == fleet_id and fleet.owner == game.local_player_id:
			var star := game.sim.star_by_id(fleet.path[0])
			add_child(Burst.new(star.pos, game.palette.color_of(fleet.owner), StarView.RADII[star.size], LAUNCH_SPARKS))
			return


func _on_state_changed(new_state: Game.State) -> void:
	if new_state == Game.State.VICTORY:
		music = &"finale"
		AudioService.play_music(music)


func _process(_delta: float) -> void:
	queue_redraw()


## Тянут к пустому месту: у курсора видно, сколько кораблей уйдёт (над звездой число рисует Overlay).
func _draw() -> void:
	if game == null or game.state != Game.State.PLAYING:
		return
	var controller := game.input_controller
	if not controller.dragging or controller.press_action != &"select" or controller.hovered != -1:
		return
	var ships := 0
	var sources := controller.preview_sources()
	for id: int in sources:
		ships += floori(game.sim.star_by_id(id).ships * game.send_pct)
	if sources.is_empty():
		return
	var text := str(ships)
	var font := game.palette.font
	var at := game.camera.screen_to_world(controller.mouse_pos) + Vector2(18.0, -14.0)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE, 6, GameOverlay.OUTLINE)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, FONT_SIZE,
			game.palette.color_of(game.local_player_id).lightened(0.5))
