# Особые звёзды и 3-й уровень апгрейда — план

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans (или subagent-driven-development). Steps use `- [ ]`.

**Goal:** четыре типа особых звёзд (пульсар, телепорт, ловушка, блокиратор) и 3-й уровень апгрейда — в ядре, ИИ, генераторе, виде, туториале и кампании.
**Spec:** `docs/superpowers/specs/2026-11-26-special-stars-design.md` (включая раздел «Уточнения»).
**Base:** master после слияния встречного боя (`recent_clashes` есть).

## Global Constraints
- Всё из Global Constraints основного плана `docs/superpowers/plans/2026-11-26-expansion-game.md` и `CLAUDE.md` проекта.
- Числа — только в `balance.gd`, значения из дизайна; менять их нельзя без пользователя.
- Контракт `Sim` и формат уровня только расширяются; старые уровни (без `kind`) и старые снимки грузятся как раньше.
- Если открываешь редактор: не коммитить `_mcp_game_helper` в `project.godot`, проверить, что не пропал `buses/default_bus_layout`.

## Review Focus
1. Телепорт с одним своим концом не даёт прохода — `test_teleport_needs_both_ends_own`.
2. Пульсар бьёт и владельца, и флоты только на своих рёбрах в радиусе — `test_pulsar_hits_owner_and_nearby_fleets_only`.
3. Закрытие блокиратора в полёте: транзитный флот остаётся на своей звезде перед закрытым ребром — `test_transit_stops_before_closed_blocker`.
4. Ловушка меняет время пути и `path_time` ИИ согласованно — `test_trap_lane_half_speed`, `test_ai_path_time_accounts_trap`.
5. Снимок переносит `kind/pair/phase` и `recent_pulses`; клиент видит вспышку импульса — `test_special_stars_snapshot_roundtrip`.

## Волны
| Волна | Сессия | Владеет | Зависит |
|---|---|---|---|
| A | **SS-1 Ядро** | `scripts/core/star_state.gd`, `balance.gd`, `star_graph.gd`, `level_io.gd`, `sim.gd`, `tests/unit/test_special_*.gd`, `tests/unit/test_upgrade_lvl3.gd`, `data/levels/test/special.json` | master со встречным боем |
| B | **SS-2 ИИ** | `scripts/core/ai.gd`, `tools/ai_tournament.gd`, `tests/unit/test_ai*.gd` | SS-1 |
| B | **SS-3 Генератор** | `scripts/core/mapgen.gd`, `scripts/mapgen/**`, `tools/mapgen_cli.gd`, `scripts/ui/random_battle*.gd`, `scenes/menus/RandomBattle.tscn`, `tests/unit/test_mapgen*.gd` | SS-1 |
| B | **SS-4 Вид и интерфейс** 🖥 | `scripts/game/views/**` (новый `special_star_view.gd` или в `star_view.gd`), `scripts/game/fx/**`, `scripts/game/hud.gd` (тултип), радиальное меню апгрейда (3-й уровень), `docs/shots/special_*.png` | SS-1 |
| B | **SS-5 Туториал** | `scripts/tutorial/**`, `data/tutorial/**`, `scenes/tutorial/**` | SS-1 |
| C | **SS-6 Кампания** | `data/levels/campaign/c12..c30.json`, `tools/campaign_check.gd` (только если нужно) | SS-2, SS-3 |

Координатор: после A — слияние и `run_checks`; после B — слияние по одному, `run_checks` на неподвижном master; после C — сумма, `campaign_check`, турнир, пересборка exe, чистка.

---

### SS-1: ядро
**Produces (контракт для волны B):**
```gdscript
# StarState
enum Kind { NORMAL, PULSAR, TELEPORT, TRAP, BLOCKER }
var kind: Kind = Kind.NORMAL; var pair: int = -1; var phase: float = 0.0
# JSON: "kind": "normal"|"pulsar"|"teleport"|"trap"|"blocker", "pair": int, "phase": float
# Balance
const UPGRADE_COST := [0, 20, 40, 60]; const PROD_MULT := [1.0, 1.5, 2.0, 2.5]; const SHIELD_MULT := [1.0, 1.5, 2.0, 2.5]
const PULSAR_PERIOD := 20.0; const PULSAR_LOSS := 0.3; const PULSAR_RADIUS := 180.0
const TRAP_SPEED_MULT := 0.5; const BLOCKER_OPEN := 15.0; const BLOCKER_CLOSED := 8.0
static func blocker_open(star: StarState, t: float) -> bool
static func pulsar_time_to_pulse(star: StarState, t: float) -> float
static func lane_speed_mult(a: StarState, b: StarState) -> float   # 0.5, если a или b — TRAP
# StarGraph
func shortest_path(from: int, to: int, positions: Dictionary, passable: Callable, edge_passable: Callable = Callable()) -> PackedInt32Array
# Sim
var recent_pulses: Array[Dictionary]   # {"star": id, "at": elapsed}; хранится Balance.CLASH_FX_TIME
func path_time(path: PackedInt32Array) -> float   # с учётом ловушек и варп-рёбер (0)
func lane_open(a: int, b: int) -> bool              # с учётом блокираторов на концах
```
Варп-ребро: в графе пути пара телепортов связана ребром длины 0, проходимым, только если обе звезды — свои (для отправителя). Флот на варп-ребре переходит мгновенно (не рисуется летящим).
- [ ] Тесты (падают): 5 из Review Focus + `test_upgrade_level3_cost_and_mult`, `test_pulsar_period_and_phase`, `test_pulsar_loss_floor_and_remove_empty`, `test_teleport_instant_transit`, `test_cannot_send_into_enemy_teleport_via_warp`, `test_blocker_cycle`, `test_send_detours_closed_blocker`, `test_send_denied_when_only_path_closed`, `test_waypoint_waits_while_closed_then_resumes`, `test_levelio_teleport_pair_must_be_mutual`, `test_levelio_unknown_kind_rejected`, `test_old_level_without_kind_loads`, `test_old_snapshot_without_new_fields_applies`.
- [ ] Реализация; все старые тесты зелёные; `data/levels/test/special.json` (по одному каждого типа + пара телепортов).
- [ ] Полный `run_checks` exit 0; коммит `Особые звёзды: ядро`.

### SS-2: ИИ
- [ ] Правила из дизайна §«ИИ»; использовать `sim.path_time`, `sim.lane_open`, `Balance.pulsar_time_to_pulse`.
- [ ] Тесты: `test_ai_moves_surplus_off_pulsar_before_pulse`, `test_ai_values_teleport_pair`, `test_ai_waits_for_closed_blocker`, `test_ai_path_time_accounts_trap`, `test_ai_uses_level3_upgrade`.
- [ ] Турнир на `special_stars = FEW` (после SS-3 — если её ещё нет в master, временно расставь особые звёзды в турнире сам по seed и опиши): Hard/Easy ≥ 90 %, Normal/Easy ≥ 70 %. Числа баланса не трогать; не выходит — остановись и сообщи.
- [ ] `run_checks` exit 0; коммит `Особые звёзды: ИИ`.

### SS-3: генератор
- [ ] `MapGen.Params.special_stars: int` (0 NONE / 1 FEW ≈10 % / 2 MANY ≈20 %), не на стартах; телепорты парами по правилу «Уточнения 4»; `phase` пульсаров/блокираторов — случайная по seed.
- [ ] `fairness` учитывает особые звёзды (вес: пульсар −, ловушка/блокиратор −, телепорт + у ближнего конца) — допуск ≤ 10 % на 100 сидах для 2, 3, 4 игроков.
- [ ] Окно MapGen: параметр и ручная правка типа звезды (ПКМ-меню) + выбор пары для телепорта; CLI `--special none|few|many`; «Случайная битва»: выпадающий список «Особые звёзды».
- [ ] Тесты: `test_special_none_has_only_normal`, `test_special_few_ratio`, `test_teleports_in_mutual_pairs`, `test_fairness_with_specials_100_seeds`, `test_same_seed_same_specials`.
- [ ] Скриншот MapGen с особыми звёздами → `docs/shots/mapgen_special.png`; `run_checks` exit 0; коммит `Особые звёзды: генератор`.

### SS-4: вид и интерфейс 🖥
- [ ] Вид каждого типа (дизайн §«Вид»), таймер пульсара/блокиратора, вспышка импульса из `recent_pulses`, закрытые рёбра блокиратора — красные полосы, рёбра ловушки — «вязкий» штрих, дуга телепорт-пары; режим для дальтоников.
- [ ] Тултип при наведении: тип + таймер (HUD).
- [ ] Радиальное меню/хоткеи апгрейда понимают уровень 3; индикация уровня 3 на звезде.
- [ ] Тест: `test_pulse_fx_once_per_record`, `test_tooltip_text_per_kind`.
- [ ] Скриншоты `docs/shots/special_default.png`, `special_colorblind.png`, `special_blocker_closed.png` — посмотреть, описать; FPS ≥ 58 на карте MANY 60 звёзд.
- [ ] `run_checks` exit 0; коммит `Особые звёзды: вид`.

### SS-5: туториал
- [ ] 6-й шаг по «Уточнению 5»: уровень `data/tutorial/special.json` (все 4 типа), шаг засчитан после наведения на каждый тип + «Дальше». Тексты короткие, по-русски.
- [ ] Тест: `test_tutorial_step6_requires_hover_all_kinds`.
- [ ] `run_checks` exit 0; коммит `Особые звёзды: туториал`.

### SS-6: кампания
- [ ] c12 — пульсар, c14 — ловушка, c16 — блокиратор, c19 — пара телепортов, c21+ — смешанно; править JSON существующих уровней, не пересоздавать.
- [ ] `campaign_check` 30/30, монотонность сохранена, цели `challenges` пересчитаны (`--write`).
- [ ] `run_checks` exit 0; коммит `Особые звёзды: кампания`.
