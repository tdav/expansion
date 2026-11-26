# Expansion — план реализации

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** RTS «захват звёзд» по графу маршрутов на Godot 4.7.2: кампания 30 уровней, случайная битва, программа MapGen, сетевая игра через SignalR-хост с ИИ.

**Architecture:** Чистое ядро GDScript (`scripts/core`, `RefCounted`, без Node) с GUT-тестами; отображение и ввод читают `Sim`. Хост-сервер — тонкий ASP.NET Core SignalR-ретранслятор; бой считает клиент-создатель комнаты и рассылает снимки. Работа идёт волнами параллельных дочерних сессий, каждая владеет своими файлами; контракты фиксирует волна 1.

**Tech Stack:** Godot 4.7.2 standard, GDScript (строгая типизация), GUT 9.7.1, .NET 10 / ASP.NET Core SignalR, xUnit, MCP `godot-ai`.

**Spec:** `docs/superpowers/specs/2026-11-26-expansion-game-design.md` (дальше — «дизайн»). Числа баланса и экраны — `mydocs/tasks.md` §B.3, §B.4, §C.1–C.4.

## Global Constraints

- Godot: `$env:GODOT`, по умолчанию `D:\Downloads\Godot_v4.7.2-stable_win64.exe\Godot_v4.7.2-stable_win64_console.exe`. В PATH нет.
- `project.godot`: renderer Compatibility; окно 1600×900; stretch `canvas_items` / aspect `expand`; `debug/gdscript/warnings/untyped_declaration = 2` (error).
- GDScript: Godot 4 синтаксис, типы везде, табы. Узлы создаются в коде; `.tscn` минимальные. Не править руками `uid=`, `.import`, `.godot/`. После новых файлов — `--import` и коммит `*.uid`.
- Всё ядро — `scripts/core/*`, `RefCounted`, без `Node`/`SceneTree`; RNG только через seed.
- Баланс — только `scripts/core/balance.gd`.
- Запрещено: название, графика, музыка, звуки, тексты, имена уровней оригинала (Little Stars) и его узнаваемый вид (фото-туманность, пунктирные кольца). Только CC0/CC-BY/своё; лицензии — `assets/CREDITS.md`.
- Интерфейс только на русском.
- Сервер: .NET 10 (`server/global.json` фиксирует SDK 10.0.x — на машине есть и SDK 11), ASP.NET Core SignalR, HTTP без `UseHttpsRedirection`, порт 5080, хаб `/game`; UDP-маячок порт 47800. C#-стиль: без `_` у приватных полей, обращение через `this.`, без private-хелперов без необходимости, комментарии на русском.
- Тесты пишутся без отдельного вопроса (`CLAUDE.md` проекта).
- Git в дочерних сессиях: коммиты на русском с префиксом `W<волна>-<буква>:`; `git add` только по точным путям файлов (не папок, не `-A`, не `.`); в `master` не сливать и не пушить. Свой PID процессов Godot/dotnet запоминать и убивать только его.
- **Живой редактор Godot с MCP — одна сессия на волну** (помечена 🖥). Остальные проверяют через CLI.
- Проверка «готово» = `tools/run_checks.ps1` exit 0 (+ `dotnet test server` для сессий, трогавших `server/`) + артефакт (PNG-скриншот / вывод турнира / лог интеграционного теста), путь в отчёте.

## Review Focus

1. **Путь через звезду, захваченную, пока флот летит** — флот должен остановиться там и биться (дизайн §5.1), а не «пролететь сквозь» врага. Тест: `test_transit_interrupted_when_waypoint_star_captured` в W2-A.
2. **Большой `dt`** (окно перетаскивают, пауза отладчика, скорость 3×) — симуляция не должна «телепортировать» флоты и зависать. `Sim.step` ограничивает число фиксированных шагов за вызов (`MAX_STEPS_PER_CALL = 30`), остаток отбрасывает. Тест: `test_step_clamps_huge_dt` в W2-A.
3. **Битый JSON уровня** (ребро на несуществующую звезду, дубликат id, нет игроков) — `LevelIO` возвращает ошибки, игра и MapGen показывают их, а не падают. Тест: `test_rejects_lane_to_missing_star` в W1.
4. **Обрыв сети**: клиент закрыл игру посреди партии; хост ушёл; несовпадение версии протокола. Ожидание: звёзды ушедшего — ИИ normal; при уходе хоста все видят сообщение и выходят в меню; при версии — понятный отказ. Тесты: `HostLeft_NotifiesRoom`, `VersionMismatch_Rejected` (W2-C), `test_remote_player_left_becomes_ai` (W4-B).
5. **Маячок не дошёл** (брандмауэр Windows, несколько сетевых карт) — экран «Сеть» всё равно даёт ввести `IP[:порт]`; сервер печатает все IPv4 всех активных интерфейсов. Тест: `ManualConnect_WithoutBeacon` — ручной адрес работает при выключенном маячке (W2-C).

## Предусловия (делает пользователь, один раз)

- В Godot: Editor Settings → `godot_ai/auto_configure_clients = false` **до** первого открытия проекта с включённым плагином.
- При первом запуске `Expansion.Server` разрешить его в брандмауэре Windows (частная сеть).

---

## Волны и сессии

| Волна | Сессия | Модель | Владеет | Зависит от |
|---|---|---|---|---|
| 1 | W1 Каркас и контракты | sonnet | всё начальное (см. ниже) | — |
| 2 | W2-A Ядро симуляции | sonnet | `scripts/core/sim.gd`, `battle.gd`, `tests/unit/test_sim*.gd`, `test_battle.gd` | W1 |
| 2 | W2-B Генератор и MapGen | sonnet | `scripts/core/mapgen.gd`, `scripts/mapgen/**`, `scenes/mapgen/**`, `tools/mapgen_cli.gd`, `tests/unit/test_mapgen.gd` | W1 |
| 2 | W2-C Сервер и сетевой клиент | sonnet | `server/**`, `scripts/net/signalr_client.gd`, `scripts/net/lan_discovery.gd`, `tests/integration/test_signalr*.gd` | W1 |
| 2 | W2-D Звук | sonnet | `assets/sfx/**`, `assets/music/**`, `assets/CREDITS.md`, `scripts/autoload/audio_service.gd`, `default_bus_layout.tres` | W1 |
| 2 | W2-E Визуальный стиль 🖥 | sonnet | `assets/shaders/**`, `assets/fonts/**`, `scripts/game/views/**`, `scenes/dev/**`, `scripts/core/skins.gd` | W1 |
| 3 | W3-A Игровая сцена 🖥 | sonnet | `scenes/game/**`, `scripts/game/*.gd` (не `views/`) | W2-A, W2-E |
| 3 | W3-B ИИ | sonnet | `scripts/core/ai.gd`, `tools/ai_tournament.gd`, `tests/unit/test_ai.gd` | W2-A |
| 3 | W3-C Меню, сохранения, настройки | sonnet | `scenes/menus/**` (кроме сети), `scripts/ui/**`, `save_service.gd`, `settings_service.gd`, `scene_router.gd` | W2-B (API mapgen) |
| — | **Плейтест 1** (пользователь) | | | W3 |
| 4 | W4-A Кампания 30 уровней | sonnet | `data/levels/campaign/**`, `tests/unit/test_campaign.gd` | W3 |
| 4 | W4-B Сетевая партия | sonnet | `scripts/net/net_session.gd`, `scripts/net/net_game_controller.gd`, `scenes/menus/net/**`, `tests/integration/test_net_match.gd` | W2-C, W3 |
| 4 | W4-C Аномалии, скины, пропуски, туториал | sonnet | аномалии в `scripts/core/anomaly.gd`, `scripts/game/views/anomaly_view.gd`, `scenes/tutorial/**`, `data/tutorial/**` | W3 |
| 4 | W4-D Полировка 🖥 | sonnet | `scripts/game/fx/**`, правки `scripts/game/views/*` (кроме anomaly_view), `assets/**` (кроме sfx/music) | W3 |
| — | **Плейтест 2** (пользователь) | | | W4 |
| 5 | W5 Экспорт | haiku | `export_presets.cfg`, `tools/build_all.ps1`, `assets/icon.svg` | W4 |
| 5 | Финальное ревью | opus | read-only | W5 |

Каждая сессия начинает с чтения дизайна, этого плана (свой раздел + Global Constraints + Review Focus) и `CLAUDE.md`; внутри своего раздела работает TDD: тест → падение → код → зелёный → коммит. Свою работу дробит на коммиты сама.

Координатор после каждой волны: сливает ветки в `master` по одной, после каждой — `tools/run_checks.ps1` (+`dotnet test server`), красное чинит отдельной сессией до следующей волны.

---

## Волна 1

### W1: Каркас проекта и контракты ядра

**Files (создать):**
- `project.godot`, `icon.svg` (временная), `.gitignore` (дописать: `.godot/`, `build/`, `server/**/bin/`, `server/**/obj/`)
- `addons/gut/**` — GUT **9.7.1** из релиза `bitwes/Gut` на GitHub (только из этого источника)
- `scripts/autoload/events.gd`, `save_service.gd`, `settings_service.gd`, `audio_service.gd`, `scene_router.gd` — зарегистрировать автолоадами `Events`, `SaveService`, `SettingsService`, `AudioService`, `SceneRouter`
- `scripts/core/balance.gd`, `star_state.gd`, `fleet_state.gd`, `player_state.gd`, `star_graph.gd`, `level_data.gd`, `level_io.gd`, `sim.gd` (только API-заглушки, см. ниже)
- `data/levels/test/duel.json` — 2 игрока, 7 звёзд, 8 рёбер
- `tools/run_checks.ps1`, `tools/screenshot.gd`, `tools/bot_run.gd`
- `tests/unit/test_star_graph.gd`, `tests/unit/test_level_io.gd`, `tests/unit/test_smoke.gd`
- Дописать `CLAUDE.md` проекта: правила из Global Constraints (кратко, ≤ 60 строк), команды проверки.
- В `project.godot` включить плагины `godot_ai`, `godot_omni`, `gut`.

**Interfaces — Produces (контракт для всех волн; расширять можно, менять нельзя):**

```gdscript
class_name Balance  # только const и static func
const PROD := {StarState.Size.S: 0.5, StarState.Size.M: 1.0, StarState.Size.L: 1.5, StarState.Size.XL: 2.0}
const CAP_PER_SIZE := 50           # cap = 50 * (size + 1)
const FLEET_SPEED := 90.0          # px/с
const SHIELD_MULT := [1.0, 1.5, 2.0]
const PROD_MULT := [1.0, 1.5, 2.0]
const UPGRADE_COST := [0, 20, 40]  # цена уровня i
const GAME_SPEED_MIN := 0.5
const GAME_SPEED_MAX := 3.0
const GAME_SPEED_STEP := 0.25
const SEND_PCTS := [0.25, 0.5, 0.75, 1.0]
const FIXED_DT := 1.0 / 60.0
const MAX_STEPS_PER_CALL := 30
static func cap(star: StarState) -> float
static func production(star: StarState, prod_bonus: float = 1.0) -> float   # 0 у нейтрала (owner 0); prod_bonus — из PlayerState
static func shield_mult(star: StarState) -> float

class_name StarState extends RefCounted
enum Size { S, M, L, XL }
enum Upgrade { NONE, SHIELD, PROD }
var id: int; var pos: Vector2; var size: Size; var owner: int  # 0 = нейтрал, 1..4
var ships: float; var upgrade: Upgrade; var upgrade_level: int; var waypoint_target: int = -1; var name: String
func to_dict() -> Dictionary; static func from_dict(d: Dictionary) -> StarState

class_name FleetState extends RefCounted
var id: int; var owner: int; var count: int
var path: PackedInt32Array   # id звёзд; path[0] — источник, path[-1] — цель
var leg: int                 # индекс начала текущего ребра в path
var progress: float          # пройдено px по текущему ребру
func to_dict() -> Dictionary; static func from_dict(d: Dictionary) -> FleetState

class_name PlayerState extends RefCounted
enum Difficulty { EASY, NORMAL, HARD }
var id: int; var color: Color; var is_ai: bool; var difficulty: Difficulty; var aggression: float = 0.5
var is_remote: bool          # сетевой человек
var prod_bonus: float = 1.0  # Hard ИИ = 1.1
func to_dict() -> Dictionary; static func from_dict(d: Dictionary) -> PlayerState

class_name StarGraph extends RefCounted
func add_lane(a: int, b: int) -> void
func has_lane(a: int, b: int) -> bool
func neighbors(id: int) -> PackedInt32Array
func lanes() -> Array[Vector2i]                       # a < b
# Дейкстра по длине рёбер; промежуточные узлы — только где passable(id) == true; цель может быть любой.
func shortest_path(from: int, to: int, positions: Dictionary, passable: Callable) -> PackedInt32Array  # пусто, если нет
func is_connected_graph(ids: PackedInt32Array) -> bool

class_name LevelData extends RefCounted
var id: String; var name: String; var size: Vector2i; var seed: int
var players: Array[PlayerState]; var stars: Array[StarState]; var lanes: Array[Vector2i]
var anomalies: Array[Dictionary]   # {"pos":[x,y],"spawn_at":s,"duration":s,"effect":"bonus_ships","amount":n}
var challenges: Dictionary         # {"time_s": int, "max_moves": int}

class_name LevelIO
static func parse(text: String) -> Dictionary      # {"ok": bool, "level": LevelData|null, "errors": PackedStringArray}
static func load_file(path: String) -> Dictionary  # то же
static func to_json(level: LevelData) -> String
static func save_file(level: LevelData, path: String) -> Error

class_name Sim extends RefCounted   # W1 — сигнатуры с пустыми телами; реализует W2-A
signal star_captured(star_id: int, old_owner: int, new_owner: int)
signal fleet_launched(fleet_id: int)
signal game_over(winner_id: int)        # -1 = нет победителя (все проиграли)
var stars: Array[StarState]; var fleets: Array[FleetState]; var players: Array[PlayerState]; var graph: StarGraph
var game_speed: float = 1.0; var paused: bool = false; var elapsed: float = 0.0
static func from_level(level: LevelData) -> Sim
func step(dt: float) -> void
func cmd_send(player_id: int, src_ids: PackedInt32Array, dst: int, pct: float) -> bool
func cmd_set_waypoint(player_id: int, src: int, dst: int) -> bool
func cmd_clear_waypoint(player_id: int, src: int) -> bool
func cmd_upgrade(player_id: int, star_id: int, kind: StarState.Upgrade) -> bool
func apply_command(cmd: Dictionary) -> bool   # {"t":"send","p":1,"src":[..],"dst":3,"pct":1.0} | {"t":"wp",...} | {"t":"wpc",...} | {"t":"up","p":1,"s":2,"k":1}
func path_for(player_id: int, src: int, dst: int) -> PackedInt32Array
func moves_of(player_id: int) -> int
func is_alive(player_id: int) -> bool          # есть звёзды или флоты
func winner() -> int                           # -1 пока идёт
func to_snapshot() -> Dictionary               # {"v":1,"t":elapsed,"stars":[...],"fleets":[...],"players":[...],"moves":{}}
func apply_snapshot(s: Dictionary) -> void

# Events (autoload)
signal star_captured(star_id: int, old_owner: int, new_owner: int)
signal fleet_sent(owner: int, count: int)
signal game_over(winner_id: int)
signal ui_click
signal deny

# SceneRouter (autoload)
enum Mode { CAMPAIGN, RANDOM, NETWORK, TUTORIAL }
func goto_menu() -> void
func goto_game(level: LevelData, mode: Mode, options: Dictionary = {}) -> void   # options: {"net_role": "host"|"client", ...}
func goto_scene(path: String) -> void

# SettingsService (autoload) — W1 заглушка, реализует W3-C
var local_player_id: int = 1

# AudioService (autoload) — W1 заглушки
func play_sfx(name: StringName) -> void   # "select","send","capture","lose","deny","victory","defeat","click"
func play_music(name: StringName) -> void
```

JSON уровня — формат из `mydocs/tasks.md` §D.5 плюс `"lanes": [[0,2],[2,1]]`. Размеры звёзд в JSON — строки `"S"|"M"|"L"|"XL"`.

- [ ] **Step 1: каркас.** Создать `project.godot` с настройками из Global Constraints, автолоады, папки, `.gitignore`; поставить GUT 9.7.1.
- [ ] **Step 2: `tools/run_checks.ps1`.** Последовательно: `--headless --path . --import`; `--headless --path . --check-only -s <file>` для каждого `.gd` вне `addons/`; GUT `--headless -s addons/gut/gut_cmdln.gd -gdir=res://tests -ginclude_subdirs -gexit`; `tools/bot_run.gd` (60 с симуляции `duel.json` на скорости 1×, падение — exit 1). Весь вывод в лог; exit 1, если код любого шага ≠ 0 **или** в логе есть `SCRIPT ERROR|Parse Error|Failed to load`. Проверить: искусственная синтаксическая ошибка в `test_smoke.gd` даёт exit 1, без неё — 0.
- [ ] **Step 3: тесты StarGraph (падают).** `test_star_graph.gd`: `test_neighbors_symmetric`; `test_shortest_path_prefers_shorter_total_length` (треугольник 0-1-2 с длинным ребром 0-2 → путь `[0,1,2]`); `test_shortest_path_respects_passable` (средний узел непроходим → пусто); `test_target_need_not_be_passable`; `test_is_connected_graph_false_for_island`.
- [ ] **Step 4: реализовать `StarGraph`**, тесты зелёные.
- [ ] **Step 5: тесты LevelIO (падают).** `test_parse_duel_roundtrip` (load → to_json → parse даёт те же звёзды/рёбра); `test_rejects_lane_to_missing_star` (`ok == false`, ошибка содержит id); `test_rejects_duplicate_star_id`; `test_rejects_no_players`; `test_rejects_unknown_size`.
- [ ] **Step 6: реализовать `LevelData`, `LevelIO`, `to_dict/from_dict` состояний**, тесты зелёные.
- [ ] **Step 7: `Sim`-заглушка, `Balance`, автолоады с сигнатурами**; `tools/screenshot.gd` (запуск с рендером, не headless: `--path . -s tools/screenshot.gd -- <scene> <out.png>`, ждёт 3 кадра, сохраняет `get_viewport().get_texture().get_image()`).
- [ ] **Step 8: `run_checks.ps1` зелёный; коммит** `W1: каркас проекта и контракты ядра`.

---

## Волна 2 (параллельно, 5 сессий)

### W2-A: Ядро симуляции и бой

**Files:** `scripts/core/sim.gd` (тела), `scripts/core/battle.gd`, `tests/unit/test_battle.gd`, `tests/unit/test_sim.gd`, `tests/unit/test_sim_snapshot.gd`.
**Consumes:** контракт W1. **Produces:** рабочий `Sim` по контракту; `class_name Battle` `static func arrive(star: StarState, owner: int, ships: int) -> void` (формула — `mydocs/tasks.md` §B.3, сброс апгрейда и вейпоинта при захвате).

Правила (дизайн §5.1–5.2): производство `Balance.production(star, owner_player.prod_bonus)` до `cap` только у владельцев; отправка `floor(ships * pct)` по `path_for` (промежуточные — свои звёзды); флот летит `FLEET_SPEED * game_speed`; транзит через свою звезду не сливается; если промежуточная звезда сменила владельца — флот прибывает туда и бьётся (`Battle.arrive`); вейпоинт пересылает каждый целый произведённый корабль; апгрейд списывает `UPGRADE_COST[level+1]`, максимум ур. 2; `moves_of` += 1 за каждый успешный `cmd_send` и `cmd_set_waypoint`; победа — у всех остальных нет звёзд; `is_alive` = звёзды или флоты.

- [ ] Тесты (сначала падают), минимум: `test_production_stops_at_cap`, `test_neutral_does_not_produce`, `test_equal_forces_defender_keeps_star_with_zero`, `test_capture_leaves_remainder` (20 против 10 → 10), `test_shield_lvl1_multiplies_defense` (15 против 10 с щитом 1 → защитник держит 0), `test_capture_resets_upgrade_and_waypoint`, `test_send_to_unreachable_returns_false`, `test_send_path_goes_through_own_stars`, `test_transit_interrupted_when_waypoint_star_captured`, `test_waypoint_forwards_only_new_ships`, `test_upgrade_cost_deducted_and_max_level_2`, `test_upgrade_denied_when_not_enough_ships`, `test_moves_counted_for_send_and_waypoint`, `test_victory_when_enemies_have_no_stars_even_with_fleets_in_flight`, `test_step_clamps_huge_dt` (`step(100.0)` выполняет ≤ 30 фиксированных шагов), `test_game_speed_scales_travel`, `test_paused_does_not_advance`, `test_snapshot_roundtrip_equal_state`, `test_apply_command_matches_cmd_methods`.
- [ ] Реализация, все тесты зелёные; `tools/bot_run.gd` дополнить двумя тупыми ботами (каждые 2 с шлют 100 % с сильнейшей звезды в ближайшую чужую), прогон `duel.json` до победы < 600 с игрового времени.
- [ ] `run_checks` зелёный, коммит `W2-A: ядро симуляции и бой`.

### W2-B: Генератор карт и MapGen

**Files:** `scripts/core/mapgen.gd`, `scripts/mapgen/mapgen_app.gd`, `scripts/mapgen/preview.gd`, `scenes/mapgen/MapGen.tscn`, `tools/mapgen_cli.gd`, `tests/unit/test_mapgen.gd`.
**Produces:**
```gdscript
class_name MapGen
class Params: var seed: int; var star_count: int = 20; var player_count: int = 2; var map_size: Vector2i = Vector2i(1920,1080)
	var lane_density: float = 0.5   # 0 = остов RNG, 1 = почти Delaunay
	var difficulty: PlayerState.Difficulty = PlayerState.Difficulty.NORMAL; var human_players: int = 1
static func generate(p: MapGen.Params) -> LevelData
static func fairness(level: LevelData, radius_steps: int = 2) -> float   # макс. относительная разница «ценности» у стартов, 0..1
```
Алгоритм — дизайн §6 (Poisson-disk 140 px → Relative Neighborhood Graph, затем добавлять рёбра Delaunay по `lane_density` → связность → старты максимально удалены по длине пути → гарнизон нейтралов `5 + dist_steps_to_nearest_start * 4`, ≤ 40).
- [ ] Тесты: `test_same_seed_same_level`, `test_graph_connected_100_seeds`, `test_min_distance_respected`, `test_fairness_within_10pct_100_seeds` (2 и 3 игрока), `test_neutral_garrison_in_range`, `test_level_passes_levelio_validation`.
- [ ] `MapGen.generate` зелёный.
- [ ] Окно MapGen: предпросмотр (звёзды цветом владельца, рёбра, гарнизоны), панель параметров, кнопки «NEW», «Сохранить как…», «Открыть»; ручная правка: перетащить звезду, ПКМ по звезде — меню (размер / владелец / гарнизон / удалить), Shift+клик по двум звёздам — добавить/удалить ребро. Показывать ошибки `LevelIO` и значение `fairness`.
- [ ] CLI: `--headless --path . -s tools/mapgen_cli.gd -- --seed N --stars K --players P --out file.json [--count C]` (при `--count` — файлы `file_001.json`…).
- [ ] Скриншот окна (`tools/screenshot.gd -- res://scenes/mapgen/MapGen.tscn docs/shots/mapgen.png`), `run_checks` зелёный, коммит `W2-B: генератор карт и MapGen`.

### W2-C: Хост-сервер SignalR, клиент GDScript, обнаружение в LAN

**Files:** `server/global.json`, `server/Expansion.Server/**`, `server/Expansion.Server.Tests/**`, `server/Expansion.sln`, `scripts/net/signalr_client.gd`, `scripts/net/lan_discovery.gd`, `tests/integration/test_signalr_client.gd`, `tools/start_test_server.ps1`.
**Produces — хаб `/game` (методы сервера):**
```
JoinLobby(name: string, protocolVersion: int) -> LobbyInfo { playerId: string, rooms: RoomInfo[] }  | отказ при версии ≠ 1
CreateRoom(roomName: string) -> RoomInfo        # вызывающий становится хостом
JoinRoom(roomId: string) -> RoomInfo
LeaveRoom() -> void
SendToHost(payload: string) -> void             # клиент → хост комнаты (команды)
Broadcast(payload: string) -> void              # только хост: → все в комнате (снимки, старт, конец)
```
Методы клиента: `RoomUpdated(RoomInfo)`, `FromClient(senderId, payload)` (у хоста), `FromHost(payload)`, `MemberLeft(playerId)`, `HostLeft()`. `RoomInfo { id, name, hostId, members: {id,name}[] }`. `payload` — строка JSON, сервер её не разбирает.
**GDScript:**
```gdscript
class_name SignalRClient extends Node
signal connected; signal disconnected(reason: String); signal message(target: String, args: Array)
func connect_to(url: String) -> Error         # ws://host:5080/game, без negotiate; handshake {"protocol":"json","version":1}␞
func invoke(target: String, args: Array) -> int          # invocationId; ответ — сигнал completion(id, result, error)
signal completion(invocation_id: int, result: Variant, error: String)
func send(target: String, args: Array) -> void           # без ожидания ответа
class_name LanDiscovery extends Node
signal server_found(name: String, address: String, port: int)
func start_listening(port: int = 47800) -> Error; func stop() -> void
```
Протокол кадров — проверить по `dotnet/aspnetcore` `src/SignalR/docs/specs/HubProtocol.md` (JSON, терминатор `0x1E`, типы Invocation/Completion/Ping/Close); пинговать сервер раз в 15 с.
- [ ] xUnit (через `WebApplicationFactory` + `Microsoft.AspNetCore.SignalR.Client`): `JoinLobby_ReturnsRooms`, `VersionMismatch_Rejected`, `CreateRoom_CallerIsHost`, `SendToHost_DeliveredOnlyToHost`, `Broadcast_FromNonHost_Rejected`, `MemberLeft_NotifiesHost`, `HostLeft_NotifiesRoom`.
- [ ] Сервер: печать при старте всех IPv4 активных интерфейсов + порт; UDP-маячок каждую 1 с на 255.255.255.255:47800 `{"name":<машина>,"port":5080,"version":1}`; `--port`, `--no-beacon`.
- [ ] GDScript-интеграция (поднимает сервер через `tools/start_test_server.ps1`, запоминает PID, гасит его в конце): `test_handshake_and_join_lobby`, `test_two_clients_host_relay` (клиент B → `SendToHost` → хост A получает `FromClient`; A `Broadcast` → B получает `FromHost`), `test_beacon_received`, `ManualConnect_WithoutBeacon` (сервер с `--no-beacon`, подключение по адресу работает), `test_ping_keeps_connection_30s`.
- [ ] `dotnet test server` и `run_checks` зелёные, коммит `W2-C: хост-сервер SignalR и сетевой клиент`.

### W2-D: Звук

**Files:** `assets/sfx/*.ogg|wav`, `assets/music/*.ogg`, `assets/CREDITS.md`, `scripts/autoload/audio_service.gd`, `default_bus_layout.tres`, `tests/unit/test_audio_service.gd`, `tools/sfx_gen/**` (если генерируем).
- [ ] Найти CC0/CC-BY: SFX `select, send, capture, lose, deny, victory, defeat, click` и 2–3 эмбиент-электронных трека (меню, бой, финал). Источники: Kenney (CC0), OpenGameArt, freesound (CC0/CC-BY). Перед загрузкой назвать файл, источник, лицензию. Чего нет — сгенерировать (sfxr-подобный генератор скриптом в `tools/sfx_gen/` или процедурный синтез), записать в CREDITS как «сгенерировано».
- [ ] Шины Master/Music/SFX; `AudioService`: `play_sfx`, `play_music` с кроссфейдом 1.5 с, `set_bus_volume_db(bus, db)`; подписка на `Events.star_captured/fleet_sent/game_over/ui_click/deny` → соответствующий SFX (захват своим игроком — `capture`, потеря — `lose`; «свой» = `SettingsService.local_player_id`, по умолчанию 1).
- [ ] Тесты: `test_every_sfx_name_has_stream`, `test_unknown_sfx_name_is_ignored_without_error`, `test_bus_layout_has_music_and_sfx`.
- [ ] `CREDITS.md` с лицензией у каждого файла; `run_checks` зелёный; коммит `W2-D: звуки и музыка`.

### W2-E: Визуальный стиль 🖥

**Files:** `assets/shaders/star_glow.gdshader`, `assets/shaders/background.gdshader`, `assets/fonts/Exo2-*.ttf` (+ OFL.txt), `scripts/game/views/star_view.gd`, `lane_view.gd`, `fleet_layer.gd`, `background.gd`, `scripts/core/skins.gd`, `scenes/dev/VisualTestbed.tscn`, `scripts/dev/visual_testbed.gd`.
**Produces:**
```gdscript
class_name StarView extends Node2D
func bind(star: StarState, palette: Palette) -> void; func refresh() -> void
func set_selected(on: bool) -> void; func set_hovered(on: bool) -> void; func flash(color: Color) -> void
class_name LaneView extends Node2D        # все рёбра одним _draw()
func bind(sim: Sim) -> void; func highlight_path(path: PackedInt32Array, color: Color) -> void; func clear_highlight() -> void
class_name FleetLayer extends Node2D      # MultiMeshInstance2D на игрока; рой точек + число у головы
func bind(sim: Sim) -> void; func refresh() -> void
class_name Skins   # static; id -> параметры отрисовки звезды игрока
const ALL := [&"default", &"hex", &"ring", &"spark", &"core"]; static func required_stars(id: StringName) -> int
class_name Palette extends RefCounted     # в star_view.gd или отдельном файле views/palette.gd
var colors: Dictionary   # owner -> Color; дизайн §5.5; colorblind: bool добавляет метки-формы
```
Стиль — дизайн §5.5 (неоновая геометрия, свечение цвета владельца, тонкие рёбра, светящиеся точки флотов, тёмный градиент + 2–3 слоя звёздной пыли с параллаксом). Без фото-туманностей и пунктирных колец.
- [ ] `VisualTestbed`: статичный `Sim` из `duel.json` + 3 летящих флота, все размеры звёзд, все владельцы, выделение, ховер, подсветка пути, щит/производство ур.1–2.
- [ ] Скриншоты через MCP `editor_screenshot` или `tools/screenshot.gd`: `docs/shots/visual_default.png`, `docs/shots/visual_colorblind.png`; 3000 точек флота держат 60 FPS (`Performance.TIME_FPS` в testbed ≥ 58 в течение 5 с, вывод в лог).
- [ ] `run_checks` зелёный, коммит `W2-E: визуальный стиль`.

---

## Волна 3 (параллельно, 3 сессии)

### W3-A: Игровая сцена, ввод, камера, HUD 🖥

**Files:** `scenes/game/Game.tscn`, `scripts/game/game.gd`, `input_controller.gd`, `camera_rig.gd`, `hud.gd`, `result_panel.gd`, `pause_menu.gd`, `tests/integration/test_game_scene.gd`.
**Consumes:** `Sim` (W2-A), views (W2-E), `SceneRouter.goto_game` options.
**Produces:**
```gdscript
class_name Game extends Node2D
enum State { LOADING, PLAYING, PAUSED, VICTORY, DEFEAT }
var sim: Sim; var local_player_id: int = 1
func setup(level: LevelData, mode: SceneRouter.Mode, options: Dictionary) -> void
func add_controller(node: Node) -> void      # точка расширения: ИИ-драйвер, сетевой контроллер, туториал — дочерние узлы $Controllers
signal command_issued(cmd: Dictionary)       # каждая команда игрока (формат apply_command); локально — сразу sim.apply_command
var command_sink: Callable                   # по умолчанию sim.apply_command; сеть подменяет
```
Управление — `mydocs/tasks.md` §C.2 с поправками: ЛКМ по цели — отправка по пути (путь подсвечивается при наведении; недостижимая — красный крест и `Events.deny`); ПКМ-drag — вейпоинт; двойной клик — радиальное меню Щит/Произв., `Q`/`E`; `1–4` — процент; `Space` — пауза; `+`/`-`/`F` — скорость; колесо — зум к курсору 0.5–2.0; СКМ/WASD — pan; `Home`; `Esc` — пауза-меню. Все через `InputMap`. HUD — wireframe §C.3 (таймер, уровень, цели ★, проценты, ходы, бар сил, скорость). Победа/поражение — окно со ★ по очереди (§C.3).
- [ ] Встроенный ИИ-драйвер не делать — его даёт W3-B через `add_controller`; до этого для теста — тупой бот из `tools/bot_run.gd`.
- [ ] Тест (headless, без кликов): `test_setup_builds_views_for_all_stars`, `test_command_issued_reaches_sim`, `test_victory_state_on_sim_game_over`.
- [ ] Ручная проверка через MCP: запустить `project_run`, сыграть `duel.json` мышью (MCP-ввод), скриншоты `docs/shots/game_start.png`, `game_mid.png`, `game_victory.png`.
- [ ] `run_checks` зелёный, коммит `W3-A: игровая сцена, ввод и HUD`.

### W3-B: ИИ

**Files:** `scripts/core/ai.gd`, `scripts/game/ai_driver.gd`, `tools/ai_tournament.gd`, `tests/unit/test_ai.gd`.
**Produces:**
```gdscript
class_name AI extends RefCounted
func _init(player_id: int, difficulty: PlayerState.Difficulty, aggression: float, seed: int)
func think(sim: Sim, dt: float) -> Array[Dictionary]   # команды в формате apply_command; учитывает свой тик
class_name AIDriver extends Node   # добавляется в Game.add_controller; в сети работает только у хоста
func setup(game: Game) -> void
```
Логика — `mydocs/tasks.md` §B.4 с графом: цели только достижимые (`sim.path_for`), фронт = своя звезда со смежным чужим, тыл → подкрепление фронта по пути; Hard координирует атаку с 2 звёзд, бонус производства ×1.1 (выставить `PlayerState.prod_bonus = 1.1` у Hard-игроков при создании `AI`; `Sim` уже учитывает его — W2-A).
- [ ] Тесты: `test_easy_never_upgrades`, `test_targets_only_reachable_stars`, `test_rear_reinforces_front`, `test_does_not_send_below_reserve`.
- [ ] Турнир: `--headless -s tools/ai_tournament.gd -- --a hard --b easy --seeds 1..50` на картах `MapGen` (20 звёзд, 2 игрока), лимит 900 с игрового времени, ничья = не победа Hard. Печать winrate, exit 1 при < 90 %. Также `normal vs easy ≥ 70 %`.
- [ ] `run_checks` зелёный, вывод турнира в отчёте, коммит `W3-B: ИИ трёх сложностей`.

### W3-C: Меню, сохранения, настройки, случайная битва

**Files:** `scenes/main/Main.tscn` (главная сцена проекта), `scenes/menus/MainMenu.tscn`, `LevelSelect.tscn`, `RandomBattle.tscn`, `Settings.tscn`, `HowToPlay.tscn` (заглушка-ссылка на туториал W4-C), `scripts/ui/*.gd`, `scripts/autoload/save_service.gd`, `settings_service.gd`, `scene_router.gd`, `tests/unit/test_save_service.gd`, `tests/unit/test_settings_service.gd`.
**Produces:**
```gdscript
# SaveService
const VERSION := 1   # user://save.json
func level_result(level_id: String) -> Dictionary   # {"stars":0..3,"best_time":float,"best_moves":int}
func record_result(level_id: String, won: bool, time_s: float, moves: int, challenges: Dictionary) -> int  # → звёзды 0..3
func total_stars() -> int; func skips() -> int; func use_skip(level_id: String) -> bool; func is_unlocked(level_id: String) -> bool
func unlocked_skins() -> Array[StringName]; func reset_progress() -> void
# SettingsService — user://settings.cfg: volumes, fullscreen, vsync, ui_scale(1.0–1.5), colorblind, skin, player_name, last_server
var local_player_id: int = 1
```
Флоу — §C.1 без хотсита, с пунктом «Сеть» (кнопка ведёт на `scenes/menus/net/NetLobby.tscn`, до W4-B — заглушка «скоро»). «Случайная битва»: параметры `MapGen.Params` (звёзды, игроки 2–4, сложность, размер, seed, «NEW» с предпросмотром) → `SceneRouter.goto_game(level, Mode.RANDOM)`. LevelSelect: сетка 6×5 по `data/levels/campaign/*.json` (пока пусто — показывать «уровней пока нет»), ★, замки, «Пропусков: N». Фон главного меню — демо-бой двух ИИ (через `AIDriver`, если уже слит; иначе статичная карта).
- [ ] Тесты: `test_save_roundtrip_survives_reload`, `test_three_stars_when_time_and_moves_met`, `test_skip_token_granted_per_three_stars`, `test_migrates_save_without_version_field`, `test_settings_roundtrip`, `test_corrupted_save_resets_with_backup` (битый JSON → `save.json.bak`, чистый прогресс).
- [ ] Скриншоты всех меню через `tools/screenshot.gd` в `docs/shots/menu_*.png`; `run_checks` зелёный; коммит `W3-C: меню, сохранения, настройки, случайная битва`.

### После волны 3 — Плейтест 1

Координатор сливает W3, `run_checks` зелёный, собирает отладочный запуск. Пользователь: 10 минут случайной битвы (Normal и Hard). Замечания → задачи на исправление до волны 4.

---

## Волна 4 (параллельно, 4 сессии)

### W4-A: Кампания 30 уровней

**Files:** `data/levels/campaign/c01.json … c30.json`, `tools/campaign_check.gd`, `tests/unit/test_campaign.gd`.
- [ ] Уровни сделаны через MapGen (CLI для черновиков + правка) с растущей сложностью: c01–c05 обучающие (5–8 звёзд, 1 Easy), c06–c15 (Normal, 2 врага к c12), c16–c25 (Hard, 2–3 врага, аномалии с c18), c26–c30 (Hard, 3 врага, 30–45 звёзд). Свои названия на русском. `challenges` — по результатам бот-прогона: `time_s` = 1.3 × время победы Hard-бота за игрока, `max_moves` = 1.3 × его ходы.
- [ ] `tools/campaign_check.gd`: для каждого уровня Hard-бот за игрока побеждает (seed 1..5, ≥ 3 из 5), сложность монотонна по медиане времени победы (допуск 15 %).
- [ ] Тесты: `test_all_campaign_levels_valid`, `test_campaign_ids_sequential_c01_c30`, `test_names_unique_and_russian`.
- [ ] `run_checks` зелёный, отчёт `campaign_check`, коммит `W4-A: кампания 30 уровней`.

### W4-B: Сетевая партия

**Files:** `scripts/net/net_session.gd` (autoload `NetSession`), `scripts/net/net_game_controller.gd`, `scenes/menus/net/NetLobby.tscn`, `scripts/ui/net_lobby.gd`, `tests/integration/test_net_match.gd`.
**Consumes:** `SignalRClient`, `LanDiscovery` (W2-C), `Game.add_controller`, `Game.command_sink`, `Sim.to_snapshot/apply_snapshot`, `AIDriver`.
- [ ] Лобби: список найденных серверов (маячок) + поле `IP[:порт]` (запоминается в `SettingsService.last_server`), имя игрока, список комнат, «Создать», «Войти». В комнате хост выбирает карту (параметры `MapGen` или файл уровня) и слоты: человек / ИИ (сложность); «Старт» доступен хосту.
- [ ] Хост: `Sim` + `AIDriver` для ИИ-слотов; команды клиентов (`FromClient`) → `sim.apply_command` после проверки, что `p` = слот отправителя; снимок `Broadcast` каждые 0.1 с; события конца партии.
- [ ] Клиент: `command_sink` = отправка `SendToHost`; `apply_snapshot` при каждом `FromHost`; отрисовка флотов интерполирует между двумя последними снимками.
- [ ] `MemberLeft` → слот становится ИИ normal; `HostLeft` → сообщение «Хост покинул игру» и выход в меню.
- [ ] Интеграционный тест (сервер + 2 headless-экземпляра: хост с ИИ Hard против клиента-бота): `test_net_match_completes_with_winner` (≤ 900 с игрового времени), `test_client_command_rejected_for_foreign_player`, `test_remote_player_left_becomes_ai`, `test_host_left_returns_clients_to_menu`.
- [ ] `run_checks`, `dotnet test server` зелёные, коммит `W4-B: сетевая партия`.

### W4-C: Аномалии, скины, пропуски, туториал

**Files:** `scripts/core/anomaly.gd`, хуки в `scripts/core/sim.gd` (только вызов `Anomaly.tick` и проверка прохода флота — минимальный дифф), `scripts/game/views/anomaly_view.gd`, `scenes/tutorial/Tutorial.tscn`, `scripts/tutorial/*.gd`, `data/tutorial/step_*.json`, `scenes/menus/Skins.tscn`, `tests/unit/test_anomaly.gd`.
- [ ] Аномалия (дизайн §5.3): появляется в `spawn_at`, живёт `duration`, стоит на ребре; первый флот, проходящий ребро, получает `amount` кораблей; видимый таймер. Тесты: `test_anomaly_spawns_and_expires`, `test_first_fleet_through_gets_bonus_once`, `test_anomaly_in_snapshot`.
- [ ] Скины: экран выбора, открытие по `SaveService.total_stars() >= Skins.required_stars(id)`; выбранный применяется к звёздам локального игрока.
- [ ] Туториал 5 шагов (выделить → отправить → вейпоинт → апгрейд → скорость/пауза), каждый шаг ждёт действие игрока, текст на русском; проходится без подсказок. `HowToPlay` ведёт сюда.
- [ ] `run_checks` зелёный, коммит `W4-C: аномалии, скины, туториал`.

### W4-D: Полировка 🖥

**Files:** `scripts/game/fx/**` (частицы, тряска, slow-mo, вспышки), правки `scripts/game/views/star_view.gd`, `lane_view.gd`, `fleet_layer.gd`, `background.gd`, анимации UI в `scripts/ui/*` (только визуальные твины — согласовать: W4-B трогает только `net_lobby.gd`).
- [ ] Чек-лист обратной связи §C.4 целиком: ховер-подсказка, пульс выделения, превью отправки с числом, вспышка+смена цвета 0.3 с при захвате, красная вспышка + тряска 2 px при потере, мигание при нехватке, slow-mo 0.5× на 1 с при последней звезде врага. Музыка: меню → бой → финал с кроссфейдом.
- [ ] Видео/скриншоты через MCP: `docs/shots/polish_*.png`; FPS ≥ 58 при 60 звёздах / 3000 кораблей (бот-прогон на карте `MapGen` 60 звёзд, 4 Hard ИИ, лог `Performance`).
- [ ] `run_checks` зелёный, коммит `W4-D: полировка`.

### После волны 4 — Плейтест 2

Пользователь проходит c01–c10 и одну сетевую партию (2 ПК или 2 экземпляра на одном ПК). Замечания → исправления.

---

## Волна 5

### W5: Экспорт
**Files:** `export_presets.cfg`, `tools/build_all.ps1`, `assets/icon.svg`, `server/Expansion.Server/Properties/PublishProfiles/win-x64.pubxml`.
- [ ] Пресеты: «Expansion (Windows)» → `build/Expansion.exe` (главная сцена `Main.tscn`), «MapGen (Windows)» → `build/MapGen.exe` (главная сцена `MapGen.tscn` через override `application/run/main_scene` в пресете), шаблоны экспорта 4.7.2 (если нет — сообщить пользователю, откуда взять, не ставить самому).
- [ ] Сервер: `dotnet publish -c Release -r win-x64 --self-contained -p:PublishSingleFile=true` → `build/Expansion.Server.exe`.
- [ ] `tools/build_all.ps1` собирает все три; проверка: каждый exe стартует и живёт 10 с без ошибок в логе (игра и MapGen — с `--quit-after`, сервер — печатает IP и закрывается по таймауту теста).
- [ ] Коммит `W5: экспорт трёх программ`.

### Финальное ревью (opus, read-only)
Ревьюер получает дизайн, план и `git diff <первый коммит>..master`. Конкретные риски: утечка данных между подсистемами (снимок содержит то, чего клиент не должен менять; сеть доверяет `player_id` из payload — должен проверять хост), рассинхрон контракта `apply_command` между W2-A, W3-A, W4-B, ассеты без записи в `CREDITS.md`, следы оригинала (имена, цвета-копии фона). Разрешено смотреть смежные файлы; конец хунка ≠ конец файла.
