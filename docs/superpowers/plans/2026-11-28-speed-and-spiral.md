# Скорость перед игрой и фон-спираль — план

**Цель:** скорость игры выбирается перед стартом (три ступени, без ползунка в бою); под созвездиями на
экране галактики лежит рисованная кодом спираль.

**Дизайн:** `docs/superpowers/specs/2026-11-28-speed-and-spiral-design.md` — исполнители читают его целиком.

**Волна W18, две параллельные сессии, файлы не пересекаются.**

| Сессия | Модель | Почему |
|---|---|---|
| W18-A — скорость перед игрой | opus | контракт сохранения галактики, сеть, шесть экранов |
| W18-B — фон-спираль | opus | вид экрана, критичный по красоте и FPS |

## Общие ограничения

- Godot 4.7.2, типы везде, табы; числа баланса — только в `scripts/core/balance.gd`.
- Контракты (формат сохранения галактики, снимок, сетевой протокол) расширять можно, менять нельзя.
- Интерфейс только на русском. Модальные окна: кнопки справа, основная крайняя справа.
- Запрещены фото-туманность и пунктирные кольца.
- Готово = `pwsh tools/run_checks.ps1` зелёный, в `build/run_checks.log` нет `SCRIPT ERROR`.

## Review Focus

1. Старое сохранение завоевания без поля скорости открывается и идёт на «Нормальной».
2. Способа сменить темп в бою не осталось: ни ползунка, ни горячих клавиш, ни в одном режиме.
3. Сетевой клиент идёт в темпе хоста; хост без выбора в лобби получает «Нормальную».
4. Инструменты (`tools/bot_run*`, `tools/conquest_bot.gd`, турнир ИИ, замеры) не замедлились: они ставят
   `sim.game_speed` напрямую.
5. Фон не снижает читаемость точек и подписей и не роняет худший кадр выше ~17 мс.

## Task W18-A: скорость перед игрой

**Файлы:** `scripts/core/balance.gd`, `scripts/game/game.gd`, `scripts/game/hud.gd`,
`scripts/autoload/settings_service.gd`, `scripts/ui/random_battle.gd`, `scripts/ui/level_select.gd`,
`scripts/ui/conquest/conquest_setup.gd`, `scripts/core/galaxy.gd`, `scripts/autoload/conquest_service.gd`,
`scripts/ui/net_lobby.gd`, `scripts/net/net_game_controller.gd`, `project.godot` (только действия
`speed_up`/`speed_down`/`speed_reset`), тесты, которые опираются на ползунок и `GAME_SPEED_*`.

**Интерфейсы.**
- `Balance.GAME_SPEEDS: Array[float] = [0.25, 0.5, 1.0]`, `Balance.GAME_SPEED_TITLES: Array[String] =
  ["Медленная", "Нормальная", "Очень быстрая"]`, `Balance.GAME_SPEED_DEFAULT := 1` (индекс).
  `GAME_SPEED_MIN/MAX/STEP` удаляются.
- `SettingsService.game_speed: int` — индекс последней выбранной ступени, сохраняется.
- `Game.set_speed(value: float)` принимает только значения из `Balance.GAME_SPEEDS` (иное — ближайшая
  ступень); скорость приходит в `Game` через `options` так же, как остальные параметры партии.
- `Galaxy`: поле скорости в параметрах партии, в `to_dict`/`from_dict` — необязательное, по умолчанию
  `GAME_SPEED_DEFAULT`; `battle_params` отдаёт его бою.

**Шаги.**
- [ ] Тесты (сначала падающие): `set_speed` приводит к ступени; галактика сохраняет/читает скорость;
      сохранение без поля читается как «Нормальная»; в HUD нет ползунка, есть подпись; действия
      `speed_*` отсутствуют в `InputMap`; настройки запоминают выбор; сетевой матч идёт на скорости хоста.
- [ ] `balance.gd`, `settings_service.gd`, `game.gd`, `hud.gd`.
- [ ] Поле «Скорость» на `random_battle.gd`, `conquest_setup.gd`, `level_select.gd`, `net_lobby.gd`.
- [ ] `galaxy.gd`, `conquest_service.gd`; `net_game_controller.gd` (убрать `SPEED_ACTIONS`).
- [ ] Скриншоты четырёх экранов с новым полем и HUD боя; `run_checks`; коммит `W18-A: скорость выбирается
      перед игрой`.

## Task W18-B: фон-спираль галактики

**Файлы:** `assets/shaders/galaxy_spiral.gdshader`, `scripts/ui/conquest/galaxy_backdrop.gd` (новые),
`scripts/ui/conquest/galaxy_screen.gd`, `scripts/ui/conquest/galaxy_view.gd` (если нужно для порядка
слоёв), `tools/conquest_shots.gd`, `tests/integration/test_galaxy_screen.gd`, `docs/shots/conquest/`.

**Образец:** ветка `refs/heads/x-/spiral-spike-7a8008` — `assets/shaders/spiral_spike.gdshader`
(варианты 2 и 5), `docs/shots/conquest/spiral_spike/v2_fit.png`, `v2_zoom.png`, `v5_fit.png`.
Читать через `git show`, код не переносить как есть.

**Шаги.**
- [ ] Тест: на экране галактики есть узел фона под `GalaxyView`; его параметры детерминированы зерном
      галактики (одно зерно — один рисунок, разные зёрна — разный поворот).
- [ ] Один шейдер без веток-вариантов: рукава варианта 2, тёплое ядро варианта 5; цвета вне палитры
      игроков; фон привязан к прямоугольнику карты и движется с камерой.
- [ ] Скриншоты 1280×720 и 1600×900: вся галактика, приближение, режим для дальтоников.
- [ ] Замер `tools/perf_conquest.gd` в обоих размерах; `run_checks`; коммит `W18-B: фон-спираль галактики`.
