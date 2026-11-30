class_name InputController extends Node
## Мышь и клавиатура → команды Sim (mydocs/tasks.md §C.2). Все действия берутся из InputMap.
##
## ЛКМ по своей звезде — выбрать (Shift — добавить/убрать), по чужой при выделении — отправить.
## Drag от своей звезды к любой цели — отправить (так шлют подкрепление своей).
## ПКМ-щелчок по звезде при выделении — вейпоинт на неё всем выделенным, повторный — снять у всех.
## ПКМ-drag от своей звезды — вейпоинт ей, от выделенной — всему выделению.
## ПКМ-щелчок по своей звезде без других выделенных — снять её вейпоинт.

const DRAG_THRESHOLD := 8.0  # px экрана
const CLICK_MARGIN := 6.0  # px мира вокруг радиуса звезды
const PCT_ACTIONS: Array[StringName] = [&"pct_1", &"pct_2", &"pct_3", &"pct_4"]

var game: Game
var selection: Array[int] = []
var hovered: int = -1
var mouse_pos: Vector2 = Vector2(-100000.0, -100000.0)  # экран
var press_action: StringName = &""  # &"select" / &"waypoint", пока кнопка зажата
var press_star: int = -1
var press_pos: Vector2 = Vector2.ZERO
var dragging: bool = false


func _unhandled_input(event: InputEvent) -> void:
	if handle(event):
		get_viewport().set_input_as_handled()


## true — событие использовано.
func handle(event: InputEvent) -> bool:
	var camera := game.camera
	if event is InputEventMouseMotion:
		var motion: InputEventMouseMotion = event
		mouse_pos = motion.position
		if motion.button_mask & MOUSE_BUTTON_MASK_MIDDLE:
			camera.pan(-motion.relative / camera.zoom.x)
		if press_action != &"" and mouse_pos.distance_to(press_pos) > DRAG_THRESHOLD:
			dragging = true
		hovered = _star_under(mouse_pos)
		return false
	if event.is_action_pressed(&"toggle_fullscreen"):
		SettingsService.fullscreen = not SettingsService.fullscreen
		SettingsService.apply()
		SettingsService.save()
		return true
	if event.is_action_pressed(&"camera_home"):
		camera.fly_to_fit()
		return true
	if event is InputEventMagnifyGesture:
		var pinch: InputEventMagnifyGesture = event
		camera.zoom_at(pinch.position, pinch.factor)
		return true
	for direction: int in [1, -1]:
		if event.is_action_pressed(&"zoom_in" if direction > 0 else &"zoom_out"):
			var wheel: InputEventMouseButton = event as InputEventMouseButton
			if wheel != null and wheel.shift_pressed:
				var index := clampi(Balance.SEND_PCTS.find(game.send_pct) + direction, 0, Balance.SEND_PCTS.size() - 1)
				game.send_pct = Balance.SEND_PCTS[index]
			else:
				var cursor := wheel.position if wheel != null else mouse_pos
				camera.zoom_at(cursor, pow(CameraRig.ZOOM_STEP, direction))
			return true
	if game.state != Game.State.PLAYING and game.state != Game.State.PAUSED:
		return false

	if event.is_action_pressed(&"pause_menu"):
		if game.upgrade_menu.star_id != -1:
			game.upgrade_menu.close()
		else:
			game.set_paused(not game.pause_menu.visible, true)
		return true
	if event.is_action_pressed(&"pause"):
		game.set_paused(game.state == Game.State.PLAYING)
		return true
	for i: int in PCT_ACTIONS.size():
		if event.is_action_pressed(PCT_ACTIONS[i]):
			game.send_pct = Balance.SEND_PCTS[i]
			return true
	if game.state != Game.State.PLAYING:
		return false

	if event.is_action_pressed(&"select_all", false, true):
		var own: Array[int] = []
		for star: StarState in game.sim.stars:
			if star.owner == game.local_player_id:
				own.append(star.id)
		select(own)
		return true
	for kind: StarState.Upgrade in [StarState.Upgrade.SHIELD, StarState.Upgrade.PROD]:
		if event.is_action_pressed(&"upgrade_shield" if kind == StarState.Upgrade.SHIELD else &"upgrade_prod"):
			# звезда под курсором важнее выделения
			var targets: Array[int] = selection.duplicate()
			if _is_own(hovered):
				targets = [hovered]
			for id: int in targets:
				game.upgrade(id, kind, targets.size() == 1)
			game.upgrade_menu.close()
			return true

	var mouse := event as InputEventMouseButton
	if mouse == null:
		return false
	for action: StringName in [&"select", &"waypoint"]:
		if not event.is_action(action):
			continue
		mouse_pos = mouse.position
		var under := _star_under(mouse_pos)
		hovered = under
		if mouse.pressed:
			game.upgrade_menu.close()
			# двойной клик по пустому месту — перелёт ко всему открытому
			if action == &"select" and mouse.double_click and under == -1:
				camera.fly_to_fit()
				cancel_drag()
				return true
			if action == &"select" and mouse.double_click and _is_own(under):
				select([under])
				game.upgrade_menu.open(under)
				cancel_drag()
				return true
			press_action = action
			press_star = under
			press_pos = mouse_pos
			dragging = false
		elif press_action == action:
			_release(under, mouse.shift_pressed)
			cancel_drag()
		return true
	return false


func cancel_drag() -> void:
	press_action = &""
	press_star = -1
	dragging = false


func select(ids: Array[int]) -> void:
	var added := ids.any(func(id: int) -> bool: return not selection.has(id))
	for id: int in game.star_views:
		var view: StarView = game.star_views[id]
		if view.selected != ids.has(id):
			view.set_selected(ids.has(id))
	selection.assign(ids)
	if added:
		AudioService.play_sfx(&"select")


## Источники отправки или вейпоинта, который сейчас предпросматривается.
func preview_sources() -> Array[int]:
	if game.upgrade_menu.star_id != -1:
		return []
	if press_action == &"waypoint":
		var sources := _waypoint_sources(hovered)
		# щелчок, который снимет вейпоинты, путь не обещает
		return [] if hovered == press_star and _all_aim_at(sources, hovered) else sources
	if dragging:
		if not _is_own(press_star):
			return []
		if selection.has(press_star):
			return selection
		return [press_star]
	# по своей звезде клик выбирает, а не отправляет — путь не показываем
	if press_action == &"" and not _is_own(hovered):
		return selection
	return []


## id звезды под точкой мира или -1.
func star_at(world_pos: Vector2) -> int:
	for star: StarState in game.sim.stars:
		if game.fog != null and not game.fog.is_seen(star.id):
			continue
		if star.pos.distance_to(world_pos) <= StarView.RADII[star.size] + CLICK_MARGIN:
			return star.id
	return -1


## То же для точки экрана; под боевой панелью звёзд нет.
func _star_under(screen: Vector2) -> int:
	return -1 if game.hud.covers(screen) else star_at(game.camera.screen_to_world(screen))


## Раз в кадр: потерянные звёзды, наведение и подсветка пути.
func refresh() -> void:
	if selection.any(func(id: int) -> bool: return not _is_own(id)):
		var kept: Array[int] = []
		kept.assign(selection.filter(_is_own))
		select(kept)
	hovered = _star_under(mouse_pos)
	for id: int in game.star_views:
		var view: StarView = game.star_views[id]
		if view.hovered != (id == hovered):
			view.set_hovered(id == hovered)
	var path := PackedInt32Array()
	if hovered != -1 and game.state == Game.State.PLAYING:
		for src: int in preview_sources():
			if src != hovered:
				path = game.sim.path_for(game.local_player_id, src, hovered)
				if not path.is_empty():
					break
	if path != game.lane_view.path:
		game.lane_view.highlight_path(path, game.palette.color_of(game.local_player_id))


func _release(under: int, shift: bool) -> void:
	if press_action == &"waypoint":
		if press_star == -1 or under == -1:
			return
		var sources := _waypoint_sources(under)
		if sources.is_empty():
			if under == press_star and _is_own(under) and game.sim.star_by_id(under).waypoint_target != -1:
				_clear_waypoint(under)
		elif under == press_star and _all_aim_at(sources, under):
			for id: int in sources:
				_clear_waypoint(id)
		else:
			_set_waypoints(sources, under)
		return

	# вернулись на ту же звезду — дрогнувшая мышь, а не drag: обрабатываем как клик
	if dragging and (press_star == -1 or under != press_star):
		if press_star == -1:
			var rect := Rect2(game.camera.screen_to_world(press_pos), Vector2.ZERO) \
				.expand(game.camera.screen_to_world(mouse_pos))
			var boxed: Array[int] = []
			if shift:
				boxed.assign(selection)
			for star: StarState in game.sim.stars:
				if star.owner == game.local_player_id and rect.has_point(star.pos) and not boxed.has(star.id):
					boxed.append(star.id)
			select(boxed)
		elif _is_own(press_star) and under != -1 and under != press_star:
			var from: Array[int] = [press_star]
			if selection.has(press_star):
				from.assign(selection)
			_send(from, under)
		return

	if under == -1:
		if not shift:
			select([])
	elif _is_own(under):
		var next: Array[int] = [under]
		if shift:
			next.assign(selection)
			if next.has(under):
				next.erase(under)
			else:
				next.append(under)
		select(next)
	elif not selection.is_empty():
		_send(selection, under)


func _send(sources: Array[int], dst: int) -> void:
	var src: Array = sources.filter(func(id: int) -> bool: return id != dst)
	if not game.issue({"t": "send", "p": game.local_player_id, "src": src, "dst": dst, "pct": game.send_pct}):
		_refuse(dst)


## Кому поставит вейпоинт ПКМ, отпущенная над under: щелчок — выделению, drag — звезде или её выделению.
func _waypoint_sources(under: int) -> Array[int]:
	var sources: Array[int] = []
	if press_star == -1:
		return sources
	if under == press_star or selection.has(press_star):
		sources.assign(selection)
	else:
		sources.append(press_star)
	# drag считается от своей звезды: потеряли её, пока тянули, — команды нет
	if under != press_star and not _is_own(press_star):
		sources.clear()
	sources.assign(sources.filter(func(id: int) -> bool: return id != under and _is_own(id)))
	return sources


func _all_aim_at(ids: Array[int], target: int) -> bool:
	return not ids.is_empty() and ids.all(
			func(id: int) -> bool: return game.sim.star_by_id(id).waypoint_target == target)


## Вейпоинт всем sources, кому есть путь. Последняя команда побеждает петлю: если цепочка вейпоинтов
## dst через свои звёзды ведёт к звезде, которой его только что поставили, у dst он снимается —
## иначе не слал бы никто в петле.
func _set_waypoints(sources: Array[int], dst: int) -> void:
	var accepted: Dictionary = {}
	for src: int in sources:
		if game.issue({"t": "wp", "p": game.local_player_id, "src": src, "dst": dst}):
			accepted[src] = true
	if accepted.is_empty():
		_refuse(dst)
		return
	var seen: Dictionary = {}
	var id := dst
	while _is_own(id) and not seen.has(id):
		seen[id] = true
		id = game.sim.star_by_id(id).waypoint_target
		if accepted.has(id):
			_clear_waypoint(dst)
			return


func _clear_waypoint(id: int) -> void:
	game.issue({"t": "wpc", "p": game.local_player_id, "src": id})


func _refuse(target: int) -> void:
	game.overlay.show_cross(game.sim.star_by_id(target).pos)
	Events.deny.emit()


func _is_own(star_id: int) -> bool:
	var star := game.sim.star_by_id(star_id)
	return star != null and star.owner == game.local_player_id
