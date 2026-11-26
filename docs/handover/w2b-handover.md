# W2-B → координатор, W3-C, W4-A, W5: передаточная заметка

Ветка `x-/w2b-mapgen-c61687`, коммиты d5fe8c2 и следующий за ним. В master не слито.
`tools/run_checks.ps1`: exit 0 (37/37 тестов, 24 скрипта). Скриншот: `docs/shots/mapgen.png`.

## API
- `MapGen.Params.new()`: seed, star_count=20, player_count=2 (обрезается до 2..4), map_size=1920x1080,
  lane_density=0.5, difficulty=NORMAL, human_players=1.
- `MapGen.generate(p) -> LevelData` (звёзд может быть меньше star_count, если не помещаются; на 800x600 ~12).
- `MapGen.fairness(level, radius_steps=2) -> float` 0..1; константы `MIN_DISTANCE`, `FAIRNESS_TARGET`.
- Игроки с id > human_players — ИИ; Hard ИИ получает prod_bonus 1.1. Старты: L, 30 кораблей. id звёзд = 0..n-1.
- CLI: `--headless --path . -s tools/mapgen_cli.gd -- --out f.json [--seed N --stars K --players P --count C]`.

## Отклонения
- Числа генератора (старт 30/L, гарнизон 5+4*шаги ≤40, веса размеров, отступы) — константы в mapgen.gd,
  а не в balance.gd (чужой файл).
- Режим `-- --mapgen` из дизайна §6 не делался: по плану консоль — `tools/mapgen_cli.gd`.
- W5: для MapGen.exe выставить main scene `res://scenes/mapgen/MapGen.tscn`.
- Кнопка меню «Гарнизон…» — всплывающее поле без кнопок ОК/Отмена.
