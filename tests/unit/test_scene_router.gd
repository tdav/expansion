extends GutTest
## Роутер на сцене-заглушке: настоящую Game.tscn пишет W3-A.

const STUB := "res://tests/unit/router_stub/GameStub.tscn"


func after_each() -> void:
	SceneRouter.game_scene = SceneRouter.GAME_SCENE
	if get_tree().current_scene != null:
		get_tree().current_scene.free()


func test_goto_game_calls_setup_on_new_scene() -> void:
	SceneRouter.game_scene = STUB
	var level := LevelData.new()
	get_tree().paused = true
	SceneRouter.goto_game(level, SceneRouter.Mode.RANDOM, {"net_role": "host"})
	assert_false(get_tree().paused, "переход снимает паузу")
	# Не wait_for_signal: наблюдатель GUT за SceneTree ловит и process_frame и сообщает об ошибке.
	await wait_process_frames(5)
	var scene := get_tree().current_scene
	assert_not_null(scene)
	assert_eq(scene.scene_file_path, STUB)
	assert_eq(scene.get("calls"), 1)
	assert_true(scene.get("ready_before_setup"), "setup вызывается после _ready")
	assert_same(scene.get("level"), level)
	assert_eq(scene.get("mode"), SceneRouter.Mode.RANDOM)
	assert_eq(scene.get("options"), {"net_role": "host"})
