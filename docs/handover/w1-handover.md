# W1 → волна 2: передаточная заметка

Ветка `x-/w1-scaffold-9f441a`, коммиты a624c66, eb32219, f933cf5. В master не слито.
`tools/run_checks.ps1`: exit 0 в worktree и на чистом клоне (22/22 теста, 19 скриптов, BOT RUN OK).
Искусственные ошибки (синтаксис в test_smoke.gd; нетипизированная переменная в balance.gd) → exit 1, откатаны.

## До запуска волны 2
1. Пользователю: Godot → Editor Settings → `godot_ai/auto_configure_clients = false` ДО первого открытия проекта в редакторе (W2-E).
   В `editor_settings-4.7.tres` этой настройки сейчас нет.
2. Сначала слить W1 в main: волна 2 стартует от него.

## Что учесть сессиям
- `Sim`: реализован только `from_level` (копия звёзд, игроков, граф). Остальное — заглушки (W2-A).
  W2-E: флоты в testbed добавлять в `sim.fleets` вручную, путь брать из `sim.graph.shortest_path` (`path_for` пуст).
- Форматы — в шапках `scripts/core/level_io.gd` и `sim.gd`. Команды: `{"t":"wp","p","src":int,"dst":int}`, `{"t":"wpc","p","src":int}`,
  у `send` поле `src` — массив. В словарях size/upgrade/difficulty — строки; в команде `k` — int. Ключи игрока: `ai`, `remote`.
  В снимке ключи `moves` строковые. После JSON числа — float.
- `JSON.stringify` по умолчанию может округлять float: для точного round-trip снимка — `full_precision=true` (W2-A).
- `--check-only -s` не видит автолоады → вместо него `tools/check_scripts.gd`.
- `run_checks` гоняет GUT по всему `res://tests`: интеграционные тесты W2-C должны сами поднимать и гасить сервер.
- Автолоады без `class_name`.

## project.godot (общий файл)
- Первое открытие в редакторе: godot_ai сам допишет автолоад `_mcp_game_helper` (W2-E увидит дифф).
- Позже его правят: W3-A (InputMap), W3-C (`run/main_scene`), W4-B (автолоад NetSession).
- W5: в экспорт добавить фильтр `*.json`.
