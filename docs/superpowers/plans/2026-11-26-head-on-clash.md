# Встречный бой флотов — план

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. Steps use `- [ ]`.

**Goal:** вражеские флоты, встретившиеся на одном маршруте встречным курсом, уничтожают друг друга 1:1, остаток летит дальше; в точке встречи короткая анимация, видимая и в сети.
**Spec:** `docs/superpowers/specs/2026-11-26-head-on-clash-design.md`
**Tech:** Godot 4.7.2, GDScript (строгая типизация), GUT.

## Global Constraints
- Из `CLAUDE.md` проекта и `docs/superpowers/plans/2026-11-26-expansion-game.md` (Global Constraints): ядро без Node, баланс только в `balance.gd`, `git add` по точным путям, коммиты на русском.
- Сигнатуры существующего контракта `Sim` не менять, только добавлять.
- Снимок: новое поле `"clashes"`; старый снимок без него применяется без ошибок.

## Review Focus
1. Флот, погибший в одной встрече, не участвует во второй в том же тике — `test_dead_fleet_not_reused_in_second_clash`.
2. Флот на ребре пересадки (транзит через свою звезду, `leg` сменился в этом тике) встречает врага на новом ребре — `test_clash_after_transit_leg_change`.
3. Встреча и прибытие в одном тике: если сумма пути ≥ длины и один флот уже долетел — сначала встреча, потом прибытие остатка — `test_clash_resolved_before_arrival`.
4. Клиент сети видит вспышку: `recent_clashes` переживает `to_snapshot`/`apply_snapshot` — `test_clashes_in_snapshot`.
5. Большой `dt` (30 шагов за вызов) не пропускает встречу — `test_clash_not_skipped_on_large_dt`.

### Task 1: правило встречи в ядре
**Files:** Modify `scripts/core/sim.gd`; Test `tests/unit/test_sim_clash.gd`.
**Produces:** `var recent_clashes: Array[Dictionary]` (`{"pos":Vector2,"owners":[int,int],"at":float}`), константа `Balance.CLASH_FX_TIME := 0.6`; снимок `"clashes"`.
- [ ] Тесты (падают): `test_head_on_30_vs_20_leaves_10_continuing`, `test_equal_forces_both_removed`, `test_same_owner_no_clash`, `test_different_lanes_no_clash`, `test_same_direction_no_clash`, `test_clash_not_counted_as_move`, + 5 из Review Focus.
- [ ] Реализация: после `_move` всех флотов в `_tick` — поиск встречных пар по ребру (ключ ребра `min,max`), сортировка по точке встречи, вычитание, удаление пустых, запись в `recent_clashes`, чистка записей старше `CLASH_FX_TIME`. Встреча раньше прибытия: прибытие флота, у которого `progress ≥ length`, проверяется после встреч (если нужно — двухфазный `_move`).
- [ ] Тесты зелёные + все старые `test_sim*.gd` зелёные; коммит `Встречный бой: правило в ядре`.

### Task 2: анимация
**Files:** Create `scripts/game/fx/clash_fx.gd` (или в существующем fx-слое W4-D); minimal Modify `scripts/game/game.gd` (создать слой).
- [ ] Слой каждый кадр читает `sim.recent_clashes`, для новых записей (по `at`) запускает вспышку-кольцо двух цветов владельцев (`Palette`) ~0.4 с + искры; не дублирует одну запись дважды.
- [ ] Тест: `test_clash_fx_spawns_once_per_record` (headless, без рендера — проверка числа созданных эффектов).
- [ ] Скриншот момента встречи → `docs/shots/clash.png` (`tools/screenshot.gd`/скриптовый сценарий), посмотреть и описать.
- [ ] Полный `tools/run_checks.ps1` exit 0; коммит `Встречный бой: анимация`.
