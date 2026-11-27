class_name PulseFx extends Node2D
## Вспышки импульсов пульсаров: читает Sim.recent_pulses каждый кадр. Не сигнал: у сетевого клиента
## Sim не считается, а записи приходят в снимке.

const SPARKS := 32
# кольцо Burst расходится до 2.6 радиуса — так вспышка кончается ровно на границе поражения
const RADIUS := Balance.PULSAR_RADIUS / 2.6

var sim: Sim
var fog: FogOfWar
var shown: Dictionary = {}  # ключи записей, уже получивших вспышку


func bind(game_sim: Sim) -> void:
	sim = game_sim


func refresh() -> void:
	var current: Dictionary = {}  # забытые партией записи забываются и здесь
	for record: Dictionary in sim.recent_pulses:
		var key := [record["star"], record["at"]]
		if not shown.has(key):
			var star := sim.star_by_id(record["star"])
			if star != null and (fog == null or fog.is_visible(star.id)):
				add_child(Burst.new(star.pos, Palette.KIND_COLORS[StarState.Kind.PULSAR], RADIUS, SPARKS))
		current[key] = true
	shown = current


func _process(_delta: float) -> void:
	if sim != null:
		refresh()
