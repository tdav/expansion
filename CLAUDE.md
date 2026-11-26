- Для этого проекта тесты (GUT, xUnit, бот-прогоны, турнир ИИ) дочерние сессии пишут и меняют без отдельного вопроса — в рамках §8 дизайна docs/superpowers/specs/2026-11-26-expansion-game-design.md.

# Expansion — правила проекта

Дизайн: `docs/superpowers/specs/2026-11-26-expansion-game-design.md`; план по волнам: `docs/superpowers/plans/2026-11-26-expansion-game.md` (контракты — раздел W1).

## Проверка («готово» = всё зелёное + артефакт, путь к нему в отчёте)

- `pwsh tools/run_checks.ps1` — импорт, `--check-only` всех `.gd`, GUT, бот-прогон; лог `build/run_checks.log`.
- Трогал `server/` — ещё `dotnet test server`.
- Скриншот (с рендером, не headless): `& $env:GODOT --path . -s tools/screenshot.gd -- res://<сцена> <out.png>`.
- Godot: `$env:GODOT`, по умолчанию `D:\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe` (в PATH нет).
- Godot часто выходит с кодом 0 после `SCRIPT ERROR` — всегда смотри лог.

## GDScript

- Godot 4.7.2, типы везде (`untyped_declaration` = ошибка), отступы табами.
- Узлы создаются в коде, `.tscn` минимальные. Не править руками `uid=`, `.import`, `.godot/`.
- После новых файлов — `--import` и коммит `*.uid`.
- Ядро `scripts/core/*` — `RefCounted`, без `Node`/`SceneTree`; случайность только через seed.
- Числа баланса — только в `scripts/core/balance.gd`.
- Автолоады не объявляют `class_name`; их enum доступен как `SceneRouter.Mode`.
- Контракты (сигнатуры, форматы уровня, команд и снимка — см. шапки `level_io.gd`, `sim.gd`) расширять можно, менять нельзя.

## Ограничения

- Запрещены название, графика, музыка, звуки, тексты, имена уровней оригинала (Little Stars) и его узнаваемый вид (фото-туманность, пунктирные кольца). Только CC0/CC-BY/своё; лицензии — `assets/CREDITS.md`.
- Интерфейс только на русском.
- Сервер: .NET 10 (`server/global.json`), ASP.NET Core SignalR, HTTP без `UseHttpsRedirection`, порт 5080, хаб `/game`; UDP-маячок 47800.
- C#: без `_` у приватных полей, обращение через `this.`, без лишних private-хелперов, комментарии на русском.

## Git и процессы

- Коммиты на русском с префиксом `W<волна>-<буква>:`; `git add` только по точным путям файлов (не папки, не `-A`, не `.`).
- В `master`/`main` не сливать и не пушить — это делает координатор.
- Свой PID Godot/dotnet запоминать и завершать только его.
- Живой редактор Godot с MCP — одна сессия на волну; перед первым открытием `godot_ai/auto_configure_clients = false`.
