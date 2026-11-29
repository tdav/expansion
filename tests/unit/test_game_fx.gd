extends GutTest
## Эффекты обратной связи (§C.4): музыка по ситуации, замедление финала, мигание числа.


func after_each() -> void:
	Engine.time_scale = 1.0


## Звёзды с id 0..n-1 и заданными владельцами; игрок — 1.
func _sim(owners: Array[int]) -> Sim:
	var sim := Sim.new()
	for i: int in owners.size():
		var star := StarState.new()
		star.id = i
		star.owner = owners[i]
		sim.stars.append(star)
	return sim


func test_finale_when_enemy_left_with_one_star() -> void:
	assert_eq(GameFx.music_for(_sim([1, 1, 2, 0]), 1, 2, &"battle"), &"finale")


func test_single_enemy_star_without_enemy_loss_keeps_battle() -> void:
	assert_eq(GameFx.music_for(_sim([1, 2, 0]), 1, 0, &"battle"), &"battle")


func test_battle_returns_when_enemy_regains_stars() -> void:
	assert_eq(GameFx.music_for(_sim([1, 2, 3]), 1, 1, &"finale"), &"battle")


func test_slow_mo_lasts_one_real_second_and_restores_speed() -> void:
	var slow := SlowMo.new()
	add_child_autofree(slow)
	slow.start()
	assert_eq(Engine.time_scale, SlowMo.SCALE)
	# delta приходит уже замедленной: 0.49 с игрового времени = 0.98 с реального
	slow._process(0.49)
	assert_eq(Engine.time_scale, SlowMo.SCALE)
	slow._process(0.02)
	assert_eq(Engine.time_scale, 1.0)


## Замедление — только на последней звезде последнего врага: взятая у одного из нескольких
## противников последняя звезда партию не замедляет.
func test_slow_mo_condition_ignores_one_of_many_enemies() -> void:
	assert_eq(GameFx.enemy_stars(_sim([1, 1, 0, 3, 4, 5]), 1), 3, "враг 2 выбит, остальные живы")
	assert_eq(GameFx.enemy_stars(_sim([1, 1, 0, 1, 1, 1]), 1), 0)


func test_slow_mo_restores_speed_when_removed() -> void:
	var slow := SlowMo.new()
	add_child(slow)
	slow.start()
	slow.free()
	assert_eq(Engine.time_scale, 1.0)


func test_denied_star_number_blinks() -> void:
	var view := StarView.new()
	add_child_autofree(view)
	var star := StarState.new()
	view.bind(star, Palette.new())
	view.blink_number()
	assert_eq(view.blink_left, StarView.BLINK_TIME)


func test_owner_change_starts_colour_transition() -> void:
	var view := StarView.new()
	add_child_autofree(view)
	var star := StarState.new()
	view.bind(star, Palette.new())
	assert_eq(view.shift_left, 0.0)
	star.owner = 1
	view.refresh()
	assert_eq(view.shift_left, StarView.FLASH_TIME)
	assert_eq(view.body_color(), Palette.NEUTRAL, "переход начинается с прежнего цвета")


func test_waypoint_stream_gets_one_label() -> void:
	var sim := _sim([1, 2])
	sim.stars[1].pos = Vector2(600.0, 0.0)
	for i: int in 3:
		var fleet := FleetState.new()
		fleet.id = i
		fleet.owner = 1
		fleet.count = 1
		fleet.path = PackedInt32Array([0, 1])
		fleet.progress = 300.0 - i * 90.0
		sim.fleets.append(fleet)
	var layer := FleetLayer.new()
	add_child_autofree(layer)
	layer.bind(sim)
	assert_eq(layer.labels.size(), 1)
	assert_eq(layer.labels[0]["count"], 3)


func test_clash_fx_spawns_once_per_record() -> void:
	var sim := _sim([1, 2])
	var layer := ClashFx.new()
	add_child_autofree(layer)
	layer.bind(sim, Palette.new())
	sim.recent_clashes.append({"pos": Vector2(40.0, 0.0), "owners": [1, 2], "at": 1.0})
	layer.refresh()
	layer.refresh()
	assert_eq(layer.get_child_count(), 1, "запись из прошлого кадра не повторяется")
	var burst := layer.get_child(0) as Burst
	assert_eq(burst.position, Vector2(40.0, 0.0))
	assert_eq(burst.color, layer.palette.color_of(1))
	assert_eq(burst.other, layer.palette.color_of(2))
	# вторая встреча того же тика: время то же, место другое
	sim.recent_clashes.append({"pos": Vector2(60.0, 0.0), "owners": [1, 2], "at": 1.0})
	layer.refresh()
	assert_eq(layer.get_child_count(), 2)
	# клиент сети каждый снимок получает те же записи новыми объектами
	var copy: Array[Dictionary] = []
	for record: Dictionary in sim.recent_clashes:
		copy.append(record.duplicate(true))
	sim.recent_clashes = copy
	layer.refresh()
	assert_eq(layer.get_child_count(), 2)
