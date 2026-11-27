class_name ClashFx extends Node2D
## Вспышки встречных боёв: читает Sim.recent_clashes каждый кадр. Не сигнал: у сетевого клиента
## Sim не считается, а записи приходят в снимке.

const LIFE := 0.4  # с
const RADIUS := 12.0
const SPARKS := 12
const REACH := 0.4  # разлёт искр относительно вспышки у звезды

var sim: Sim
var fog: FogOfWar
var palette: Palette
var shown: Dictionary = {}  # ключи записей, уже получивших вспышку


func bind(game_sim: Sim, game_palette: Palette) -> void:
	sim = game_sim
	palette = game_palette


func refresh() -> void:
	var current: Dictionary = {}  # забытые партией записи забываются и здесь
	for record: Dictionary in sim.recent_clashes:
		var owners: Array = record["owners"]
		var key := [record["at"], record["pos"], owners[0], owners[1]]
		if not shown.has(key) and (fog == null or fog.sees_point(record["pos"])):
			var burst := Burst.new(record["pos"], palette.color_of(owners[0]), RADIUS, SPARKS)
			burst.other = palette.color_of(owners[1])
			burst.life = LIFE
			burst.reach = REACH
			add_child(burst)
		current[key] = true
	shown = current


func _process(_delta: float) -> void:
	if sim != null:
		refresh()
