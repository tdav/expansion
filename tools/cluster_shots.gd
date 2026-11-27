extends Node
## Скриншоты кластеров (нужен рендер): карта на 200 звёзд с тремя кластерами — обычная и в режиме
## для дальтоников, кластер с действующим бонусом и тултипом. Пишет docs/shots/clusters_*.png.
##   godot --path . -s tools/run_node.gd -- res://tools/cluster_shots.gd

const DIR := "res://docs/shots/"

var game: Game


func _ready() -> void:
	var params := MapGen.Params.new()
	params.seed = 3
	params.star_count = Balance.MAX_STARS
	params.player_count = Balance.MAX_PLAYERS
	params.human_players = 0
	params.map_size = MapGen.SIZES[MapGen.size_for(Balance.MAX_STARS)]
	var level := MapGen.generate(params)
	var was: bool = SettingsService.colorblind
	for colorblind: bool in [false, true]:
		SettingsService.colorblind = colorblind  # без save: настройки пользователя не меняются
		if game != null:
			game.queue_free()
		game = (load("res://scenes/game/Game.tscn") as PackedScene).instantiate()
		add_child(game)
		game.setup(level, SceneRouter.Mode.RANDOM, {"fog": Visibility.Mode.OFF})
		game.controllers.process_mode = Node.PROCESS_MODE_DISABLED
		game.set_process(false)
		# первый кластер целиком у игрока 1, второй — у игрока 2, третий — без одной звезды
		for i: int in game.sim.clusters.size():
			var ids := game.sim.clusters[i].stars
			for k: int in ids.size():
				if i < 2 or k > 0:
					game.sim.star_by_id(ids[k]).owner = i + 1
		game.camera.fit()
		await _save("clusters_colorblind.png" if colorblind else "clusters_map.png")
		var suffix := "_colorblind" if colorblind else ""
		var cluster := game.sim.clusters[0]
		var middle := Vector2.ZERO
		for id: int in cluster.stars:
			middle += game.sim.star_by_id(id).pos / cluster.stars.size()
		game.camera.zoom = Vector2.ONE * 0.85
		game.camera.position = middle
		game.input_controller.mouse_pos = game.camera.world_to_screen(game.sim.star_by_id(cluster.stars[0]).pos)
		await _save("clusters_bonus%s.png" % suffix)
	SettingsService.colorblind = was
	get_tree().quit()


## Два кадра: виды успевают обновиться и перерисоваться.
func _save(file: String) -> void:
	for i: int in 3:
		game.refresh_views()
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(DIR + file)
