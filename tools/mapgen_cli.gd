extends SceneTree
## Массовая генерация карт:
##   godot --headless --path . -s tools/mapgen_cli.gd -- --seed N --stars K --players P --out file.json [--count C] [--special none|few|many] [--clusters N]
## Без --clusters их число следует из числа звёзд. При --count C пишет file_001.json … file_00C.json с seed N, N+1, …
## Относительный путь считается от папки проекта.

const USAGE := "использование: -- --out file.json [--seed N] [--stars K (до 200)] [--players 2..6] [--count C] [--special none|few|many] [--clusters 0..%d]"
const SPECIAL_NAMES: Array[String] = ["none", "few", "many"]  # по порядку MapGen.Specials


func _initialize() -> void:
	var options: Dictionary = {"--seed": "1", "--stars": "", "--players": "2", "--count": "", "--out": "", "--special": "none", "--clusters": ""}
	var args := OS.get_cmdline_user_args()
	for i: int in range(0, args.size(), 2):
		var key := args[i]
		var numeric := key != "--out" and key != "--special"
		if not options.has(key) or i + 1 >= args.size() or (numeric and not args[i + 1].is_valid_int()):
			_fail("неверный аргумент %s\n%s" % [key, USAGE % Balance.CLUSTER_MAX])
			return
		options[key] = args[i + 1]
	var out: String = options["--out"]
	var players := int(options["--players"] as String)
	# без --stars число звёзд растёт с числом игроков
	var stars := int(options["--stars"] as String) if options["--stars"] != "" \
			else int(Balance.DEFAULT_STARS.get(players, 0))
	var batch: bool = options["--count"] != ""
	var count := int(options["--count"] as String) if batch else 1
	var special := SPECIAL_NAMES.find(options["--special"] as String)
	if special == -1 or out.is_empty() or players < 2 or players > Balance.MAX_PLAYERS or stars < players or stars > Balance.MAX_STARS or count < 1:
		_fail(USAGE % Balance.CLUSTER_MAX)
		return
	var clusters := int(options["--clusters"] as String) if options["--clusters"] != "" else -1
	if clusters > Balance.CLUSTER_MAX or (options["--clusters"] != "" and clusters < 0):
		_fail(USAGE % Balance.CLUSTER_MAX)
		return
	var directory := out.get_base_dir()
	if not directory.is_empty():
		DirAccess.make_dir_recursive_absolute(directory)

	for i: int in count:
		var p := MapGen.Params.new()
		p.seed = int(options["--seed"] as String) + i
		p.star_count = stars
		p.player_count = players
		p.map_size = MapGen.SIZES[maxi(Balance.DEFAULT_MAP_SIZE[players], MapGen.size_for(stars))]
		p.special_stars = special
		p.cluster_count = clusters
		var level := MapGen.generate(p)
		var path := out
		if batch:
			path = "%s_%03d.%s" % [out.get_basename(), i + 1, "json" if out.get_extension().is_empty() else out.get_extension()]
		var errors: PackedStringArray = LevelIO.parse(LevelIO.to_json(level))["errors"]
		if not errors.is_empty():
			_fail("seed %d: %s" % [p.seed, "; ".join(errors)])
			return
		var error := LevelIO.save_file(level, path)
		if error != OK:
			_fail("не удалось сохранить %s: %s" % [path, error_string(error)])
			return
		var specials := level.stars.filter(func(s: StarState) -> bool: return s.kind != StarState.Kind.NORMAL).size()
		print("%s: seed %d, звёзд %d (особых %d, кластеров %d), разница стартов %.1f %%" % [path, p.seed, level.stars.size(),
				specials, level.clusters.size(), MapGen.fairness(level) * 100.0])
		if level.stars.size() < stars:
			print("  внимание: поместилось только %d звёзд из %d" % [level.stars.size(), stars])
	quit(0)


func _fail(message: String) -> void:
	printerr(message)
	quit(1)
