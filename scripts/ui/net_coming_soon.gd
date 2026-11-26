extends MenuScreen
## Заглушка сетевой игры до волны 4 (там появится scenes/menus/net/NetLobby.tscn).


func _init() -> void:
	super()
	title = "Сеть"


func build() -> void:
	var column := panel_column(560.0)
	var label := Label.new()
	label.text = "Сетевая игра — скоро"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(label)
