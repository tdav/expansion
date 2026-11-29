extends GutTest
## Рой флотов (W23): точка на SHIPS_PER_DOT кораблей, отсечение по камере, общий потолок точек.


## Две звезды на (0, 0) и (600, 0), флоты игрока 1 по ребру 0 → 1.
func _sim(counts: Array[int]) -> Sim:
	var sim := Sim.new()
	for i: int in 2:
		var star := StarState.new()
		star.id = i
		star.owner = 1
		star.pos = Vector2(600.0 * i, 0.0)
		sim.stars.append(star)
	for i: int in counts.size():
		var fleet := FleetState.new()
		fleet.id = i
		fleet.owner = 1
		fleet.count = counts[i]
		fleet.path = PackedInt32Array([0, 1])
		fleet.progress = 300.0
		sim.fleets.append(fleet)
	return sim


func _layer(sim: Sim, camera: CameraRig = null) -> FleetLayer:
	var layer := FleetLayer.new()
	layer.camera = camera
	add_child_autofree(layer)
	layer.bind(sim)
	return layer


func _camera(at: Vector2) -> CameraRig:
	var camera := CameraRig.new()
	add_child_autofree(camera)
	camera.zoom = Vector2.ONE
	camera.position = at
	camera.target_position = at
	return camera


## Центр точки i из буфера MultiMesh: Transform2D — 8 float построчно, origin — 3-й и 7-й.
## Читаем буфер, а не get_instance_transform_2d: заглушка рендера в headless трансформы не хранит.
func _dot(mesh: MultiMesh, i: int) -> Vector2:
	return Vector2(mesh.buffer[i * 8 + 3], mesh.buffer[i * 8 + 7])


func test_one_dot_per_ten_ships_rounded_up() -> void:
	var cases := {1: 1, 9: 1, 10: 1, 95: 10, 900: 90}
	for ships: int in cases:
		var layer := _layer(_sim([ships]))
		assert_eq(layer.dots_drawn, cases[ships], "кораблей %d" % ships)
		assert_eq(layer.labels[0]["count"], ships, "число у головы — полный размер")


func test_dots_go_to_multimesh_on_the_edge() -> void:
	var layer := _layer(_sim([95]))
	var mesh: MultiMesh = (layer.swarms[1] as MultiMeshInstance2D).multimesh
	assert_eq(mesh.visible_instance_count, 10)
	for i: int in 10:
		assert_eq([mesh.buffer[i * 8], mesh.buffer[i * 8 + 5]], [1.0, 1.0], "без поворота и масштаба")
		var dot := _dot(mesh, i)
		assert_between(dot.x, 300.0 - FleetLayer.SWARM_LENGTH - 5.0, 305.0, "точка %d на хвосте" % i)
		assert_between(dot.y, -FleetLayer.SWARM_WIDTH, FleetLayer.SWARM_WIDTH)


func test_fleet_outside_camera_gets_no_dots_and_no_label() -> void:
	var layer := _layer(_sim([50]), _camera(Vector2(100000.0, 100000.0)))
	assert_eq(layer.dots_drawn, 0)
	assert_eq(layer.labels.size(), 0)


func test_fleet_partly_in_camera_is_drawn() -> void:
	# голова (300, 0) — у левого края вида, хвост — за краем
	var camera := _camera(Vector2.ZERO)
	camera.position = Vector2(300.0 + camera.view_size().x / 2.0 - 4.0, 0.0)
	var layer := _layer(_sim([50]), camera)
	assert_eq(layer.dots_drawn, 5)
	assert_eq(layer.labels.size(), 1)


func test_dot_cap_thins_all_fleets_but_keeps_each_visible() -> void:
	var counts: Array[int] = [1]
	for i: int in 20:
		counts.append(3000)
	var sim := _sim(counts)
	# крупные флоты — на вертикальных рёбрах, чтобы подписи не слились; одиночный остаётся на 0 → 1
	for i: int in range(1, counts.size()):
		var star := StarState.new()
		star.id = sim.stars.size()
		star.pos = Vector2(0.0, 60.0 * (i + 1))
		sim.stars.append(star)
		sim.fleets[i].path = PackedInt32Array([0, star.id])
		sim.fleets[i].progress = 40.0 * (i + 1)
	var layer := _layer(sim)
	assert_lte(layer.dots_drawn, FleetLayer.MAX_DOTS)
	assert_gt(layer.dots_drawn, FleetLayer.MAX_DOTS - counts.size(), "потолок не срезан слишком сильно")
	assert_eq(layer.labels.size(), counts.size())
	var mesh: MultiMesh = (layer.swarms[1] as MultiMeshInstance2D).multimesh
	assert_eq(mesh.visible_instance_count, layer.dots_drawn)
	assert_eq(mesh.buffer.size(), mesh.instance_count * 8)
	# у флота из одного корабля точка осталась: первая точка буфера — на его горизонтальном ребре
	assert_between(_dot(mesh, 0).x, 300.0 - FleetLayer.SWARM_LENGTH - 5.0, 305.0)
	assert_between(_dot(mesh, 0).y, -FleetLayer.SWARM_WIDTH, FleetLayer.SWARM_WIDTH)
