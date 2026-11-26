class_name Skins
## Стили отрисовки звёзд игрока; открываются по сумме ★ кампании.

const ALL := [&"default", &"hex", &"ring", &"spark", &"core"]

## stars — сколько ★ нужно; sides — углы внешнего контура (0 = круг);
## inner_sides — углы внутренней фигуры (0 = круг); inner — её размер в долях радиуса;
## spike — впадины контура (1.0 = правильный многоугольник, меньше — лучи); dot — яркое ядро.
const PARAMS := {
	&"default": {"stars": 0, "sides": 0, "inner_sides": 6, "inner": 0.76, "spike": 1.0, "dot": false},
	&"hex": {"stars": 10, "sides": 6, "inner_sides": 6, "inner": 0.72, "spike": 1.0, "dot": false},
	&"ring": {"stars": 25, "sides": 0, "inner_sides": 0, "inner": 0.64, "spike": 1.0, "dot": true},
	&"spark": {"stars": 45, "sides": 8, "inner_sides": 0, "inner": 0.62, "spike": 0.8, "dot": false},
	&"core": {"stars": 70, "sides": 4, "inner_sides": 4, "inner": 0.66, "spike": 1.0, "dot": true},
}


## Неизвестный id (старое или битое сохранение) даёт стиль default.
static func params(id: StringName) -> Dictionary:
	return PARAMS.get(id, PARAMS[&"default"])


static func required_stars(id: StringName) -> int:
	return params(id)["stars"]
