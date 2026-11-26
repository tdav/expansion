# Expansion-Game: спецификация и план реализации клона «Little Stars for Little Wars 2» на Godot 4.7 + Claude Code

Игра по id `com.mkarpenko.lsflw2` — это **«Little Stars 2.0 – Sci-fi Strategy» (она же «Little Stars for Little Wars 2»)** Максима Карпенко (Mako Mako / MakoMako Limited, автор WorldBox). Это минималистичная RTS в духе Galcon: звёзды производят корабли, игрок отправляет флоты и захватывает чужие системы.\[1\]\[2\] Её реально воспроизвести на Godot 4.7.2 силами Claude Code: при работе вечерами MVP получится за 2–3 недели, полировка займёт ещё 2–3. Делать стоит на **GDScript со статической типизацией**, с собственным названием и графикой.

## TL;DR
- **Что за игра.** Little Stars 2.0 (v2.2.0, обновлена 28.11.2018, $1.99 + IAP, 500K+ установок, рейтинг 4.2, 7,29 тыс. отзывов). Цель — «capture and conquer all enemy star systems». Апгрейды двух типов (щит или производство), вейпоинты (drag), регулятор скорости игры, 162+ уровня в нескольких «галактиках», случайные битвы, хотсит до 3 игроков, челленджи «время/эффективность» на уровень. Точных чисел (скорость производства, стоимость апгрейдов, правила боя) в открытых источниках **нет**: в отчёте они даны как допущения, и их нужно замерить в оригинале.
- **Стек.** Godot **4.7.2 stable** (4.8 пока в бете), GDScript и GUT 9.7.1 для тестов. Claude Code ставится нативным установщиком, проект ведётся через `CLAUDE.md`, опционально подключается MCP-сервер `@coding-solo/godot-mcp`. Агент проверяет работу через `godot --headless`: импорт, парсинг, тесты, бот-прогон. Скриншоты делаются только с реальным рендером, не в headless.
- **План.** 10 этапов (M0–M9), примерно 60–90 часов вашего времени. Порядок: core-симуляция (чистый код плюс тесты) → ввод и HUD → ИИ → уровни и генератор → меню, прогрессия, сохранения → полировка → экспорт. Графику, звук, название и тексты оригинала не копировать: механики воспроизводить можно, ассеты нельзя.

---

## A. Обзор оригинала

### A.1. Факты (подтверждено)

| Параметр | Значение | Источник |
|---|---|---|
| Название в Google Play | «Little Stars 2.0 - Sci-fi Stra[tegy]»; в описании — «Little Stars for Little Wars 2» | страница Google Play |
| Разработчик | Mako Mako (MakoMako Limited, Гонконг), лично Maxim Karpenko; он же автор WorldBox | Google Play, mkarpenko.org\[1\] |
| Жанр | real-time space strategy (RTS), теги Strategy / Casual / Single player / Abstract / Offline | Google Play\[1\] |
| Версия / дата | 2.2.0, обновлена 28 Nov 2018 | Google Play\[1\] |
| Цена / метрики | $1.99, есть In-app purchases; 500K+ загрузок; 4.2★, 7,29 тыс. отзывов | Google Play\[3\] |
| Сбор данных | «No data collected», «No data shared» | Google Play, Data safety\[1\] |
| iOS | «Little Stars for Little Wars 2», id1397453494, $1.99, iOS 8.1+, 75,4 МБ, v2.1.7, слоган «Be the MASTER of five galaxies» | App Store\[4\] |
| IAP (iOS, US) | Special Offer $4.99, Deep Cosmos $1.99, Special Offer 2 $2.99, A Song of Quasars $1.99, The Dance of Pulsars $1.99; скины Wakka $2.99, The Thorns $1.99, Skull $2.99, Heart $1.99, Happy Star $1.99 | App Store\[4\] |
| Steam / web / itch | Для LS2 **не найдено**. Есть только 1-я часть во Flash на Kongregate | поиск\[5\] |
| Музыка | «atmospheric electronic soundtrack by Trevor Golas» | описание App Store / APK-каталоги\[6\] |
| Трейлер / видео | Трейлер в Play: `4FMx1u_tAWc`; «Gameplay Video»: `youtu.be/wQ_znGCET-M` (2012, версия 1.x) | Google Play, форум AndroidCentral\[7\] |

### A.2. История серии

| Год | Событие | Источник |
|---|---|---|
| 19.04.2010 | **Little Stars for Little Wars** (Flash, Kongregate, автор «Kendja», рейтинг 3.8). Управление: клик по своей системе, затем по цели; drag от системы к системе создаёт маркер автопересылки; пробел — пауза; кнопка процента отправки | Kongregate\[5\] |
| 21.11.2011 – 16.02.2012 | Анонс и релиз **LSFLW2** на Android (демо и полная версия): 54 уровня, pinch-zoom, auto-paths, апгрейды (оборона / производство), смена цветов | форум AndroidCentral\[7\] |
| 03.2012, v1.2.03 | 3 уровня сложности, скорость игры; «Upgrades are now cleared after the capture», «Upgrades can be changed now» | там же\[8\] |
| 04.2012, v1.3.02 | Случайные («custom») уровни; «Percent is changed to 100% before the start now» | там же\[8\]\[9\] |
| 2014, v1.4.05 → 1.4.09 | Defense-апгрейд сначала замедлял вражеские корабли, затем вместо этого стал ускорять свои корабли, летящие в защищённую систему | changelog apps112\[10\] |
| 15.07.2017, v2.0 | «New engine, new levels! New everything!» | Reddit (Kendja), Google Play\[1\]\[11\] |
| 2.1.0 «Space Echoes» | хотсит на одном устройстве, меню «how to play» | changelog\[10\] |
| 2.1.2 «Stephen» | реальные имена звёзд при выделении, пропуск уровней (нужно заработать), анимация окна победы | changelog\[10\] |
| 2.2.0 | исправления custom battles, «added timer for anomalies» | Google Play\[1\]\[12\] |

### A.3. Отзывы игроков

| Хвалят | Жалуются |
|---|---|
| «simple, fun, and offers a challenge», чистый визуал без шума; «The time dial is probably the main thing that makes this game so fun» | Покупки разблокировки не срабатывают\[3\] |
| Длинная кампания: «almost 51 hours of gameplay» | Хотсит: «if you touch ANYTHING it starts their turn», нужна отдельная кнопка\[1\] |
| Сложнее оригинала, есть смысл перепроходить на hard | Лидерборды не переносятся, нет облачной синхронизации\[1\]\[13\] |
| | «The black stars with the countdowns confuse me»; непонятно, как получить звезду за аномалии\[13\] |
| | Хотят многоуровневые апгрейды, а не один; шаги скорости 210/220% слишком мелкие\[14\] |

**Вывод для дизайна.** Сохраняем: минимализм, регулятор скорости, челленджи. Исправляем: понятный туториал по аномалиям и чёрным звёздам, явная кнопка «Начать ход» в хотсите, 2–3 уровня апгрейда.

### A.4. Референсы для скринов
- На странице Google Play 8 скриншотов 526×296. Прямые ссылки имеют вид `https://play-lh.googleusercontent.com/s9et5ubx-…=w526-h296`; замените суффикс на `=w1920`, чтобы получить крупнее.
- Видео:
  - трейлер `youtube.com/watch?v=4FMx1u_tAWc` (версия 2.x): поле боя, вейпоинты, регулятор скорости;
  - `wQ_znGCET-M` (1.x, 2012);
  - прохождения канала «mlc rip» с пометкой «Speed And max move count achieved» — эталон темпа и числа ходов: `SB15j3B9yy4` (эп. 1, ур. 1–5), `advHyi0ikaU` (1-18), `vDYrgKbM_aQ` (2-7), `KpZMvujaF_Q` (2-6, 5:20), `t7rkHSBV9rc` (2-13);
  - японские прохождения «Galaxy Reborn» на normal/hard: `Tm3G_kakxKA`, `mP3dIfFXh74`.
- **Важно.** Просмотреть видео я не смог, поэтому таймкодов здесь нет: инструмент отдаёт только метаданные YouTube. Точные таймкоды отметьте сами по чек-листу из раздела H.2.

---

## B. Game Design Document

Обозначения: ✅ — подтверждено источником, ⚠️ — косвенно (отзывы, старые версии), 🔧 — допущение (значение по умолчанию, вынесено в `balance.gd`).

### B.1. Core loop
1. ✅ Звёзды (системы) принадлежат игроку, ИИ или нейтралам и производят корабли.
2. ✅ Игрок выбирает свою звезду (или несколько) и цель; отправляется **процент** кораблей (по умолчанию 100%).
3. ✅ Флот летит по прямой; при прибытии подкрепляет свою звезду или атакует чужую.
4. ✅ Апгрейд звезды: **щит** (оборона) или **производство**; при захвате сбрасывается.\[14\]
5. ✅ Вейпоинты (auto-paths): постоянная пересылка производимых кораблей с одной звезды на другую.\[8\]
6. ✅ Победа — захвачены все вражеские системы. ⚠️ Из отзыва: «if the enemy has no Systems I will win as soon as their Ships land» — значит, у врага без звёзд не учитываются флоты в полёте.\[14\]
7. 🔧 Поражение — у игрока нет ни звёзд, ни флотов.

### B.2. Сущности

| Сущность | Поля | Статус |
|---|---|---|
| `Star` | id, pos, radius (размер S/M/L/XL), owner (0 = нейтрал, 1..4), ships: float, upgrade {NONE, SHIELD, PROD}, upgrade_level, waypoint_target, name | ✅ сущность и апгрейды; 🔧 размеры |
| `Fleet` | owner, count:int, from, to, pos, speed | ✅ (флоты летят), 🔧 модель |
| `Player` | id, color, is_ai, difficulty, send_percent | ✅ проценты и сложность |
| `Anomaly` | pos, timer, effect | ⚠️ Существует, с 2.2.0 у неё есть таймер; эффект неизвестен\[1\] |
| `BlackStar` | «чёрная звезда» с обратным отсчётом; собираются для открытия скинов | ⚠️ Механика неясна\[1\] |
| `LevelChallenge` | time_limit_s, max_moves | ⚠️ «Time and efficiency challenges»; «max move count» в названиях видео\[1\]\[15\] |

### B.3. Формулы и баланс (🔧 по умолчанию, всё в `res://scripts/core/balance.gd`)

| Параметр | Значение | Комментарий |
|---|---|---|
| Производство | `prod = BASE_PROD[size]`: S=0.5, M=1.0, L=1.5, XL=2.0 кораблей/с | у нейтралов производства нет |
| Лимит | `cap = 50 * size_factor` (S=1, M=2, L=3, XL=4) | при `ships ≥ cap` производство стоп |
| Скорость флота | 90 px/с при масштабе 1 | расстояние до 1500 px ≈ 15 с |
| Бой | 1:1, мгновенно при прибытии | классика жанра |
| Щит | защитник считается как ×1.5 (ур. 1), ×2.0 (ур. 2) | улучшение относительно оригинала |
| Апгрейд производства | ×1.5 (ур. 1), ×2.0 (ур. 2) | |
| Цена апгрейда | ур. 1 = 20 кораблей, ур. 2 = 40, списываются со звезды | сброс при захвате ✅ |
| Нейтральный гарнизон | 5–40 по уровню | |
| Скорость игры | 0.5×–3.0×, шаг 0.25 | ⚠️ отзыв упоминает 300% |
| Процент отправки | 25 / 50 / 75 / 100 %, по умолчанию 100 % | ✅ 100 % по умолчанию |

```gdscript
# res://scripts/core/battle.gd — чистая логика, без Node
class_name Battle

static func arrive(star: StarState, owner: int, ships: int) -> void:
	if star.owner == owner:
		star.ships += ships
		return
	var mult := Balance.shield_mult(star)          # 1.0 / 1.5 / 2.0
	var defenders := star.ships * mult
	if ships > defenders:
		star.owner = owner
		star.ships = ships - defenders
		star.upgrade = StarState.Upgrade.NONE          # ✅ сброс при захвате
		star.upgrade_level = 0
		star.waypoint_target = -1
	else:
		star.ships = (defenders - ships) / mult
```

### B.4. ИИ (🔧 утилитарный, тик раз в N секунд)

```
для каждой своей звезды S с ships > reserve:
  для каждой цели T (не своя):
    need  = T.ships * shield_mult(T) + T.prod * travel_time(S,T) + margin
    score = value(T) / (dist(S,T) + 1) * (1.5 если T принадлежит лидеру)
  выбрать max score, где S.ships * send_pct > need → отправить
  иначе, если S в тылу и есть фронтовая звезда → переслать (подкрепление)
  апгрейд: тыл → PROD, фронт под угрозой → SHIELD
```

| Сложность | Тик ИИ | margin | reserve | Апгрейды | Видит флоты врага |
|---|---|---|---|---|---|
| Easy | 2.0 с | +40 % | 30 % | нет | нет |
| Normal | 1.0 с | +20 % | 15 % | да | да |
| Hard | 0.5 с | +10 % | 10 % | да, + бонус производства ×1.1 | да, + координирует атаки с 2 звёзд |

ИИ в FFA атакуют и друг друга. Чтобы у ИИ были разные «характеры», введите параметр `aggression` на игрока.

### B.5. Режимы, уровни, прогрессия

| Режим | Содержание | Статус |
|---|---|---|
| Кампания | 3 галактики × 18–54 уровней; у вас для MVP — 1 галактика × 30 уровней | ✅ Оригинал: «Galaxy Reborn», «Deep Cosmos», «A Song of Quasars», «The Dance of Pulsars»; всего 162+\[16\]\[17\] |
| Random Free Battle | Генератор: число звёзд, игроков (2–4), сложность, размер карты, seed; кнопка «NEW» | ✅\[8\] |
| Хотсит | 2–3 человека на одном ПК. Для десктопа лучше одновременная игра (мышь + клавиатура) или поочерёдные ходы с кнопкой «Начать ход» | ✅ режим, 🔧 формат |
| Челленджи | На уровень 3 «звезды»: победа, время ≤ T, ходов ≤ M | ⚠️ |
| Пропуск уровня | Токены пропуска за 3★ | ✅ (2.1.2) |
| Скины | Открываются за челленджи (в оригинале — за чёрные звёзды и IAP) | 🔧 |
| Монетизация | **Не нужна**: IAP, Special Offers, лидерборды Google Play убрать | — |

### B.6. Визуальный стиль и звук (свой, не копия)
- Тёмный космический фон с параллаксом из 2–3 слоёв звёздной пыли.
- Звёзды — круги с glow-аурой цвета владельца, число кораблей по центру. Корабли — мелкие треугольники или точки, флот виден как рой.
- Палитра (🔧): игрок `#4FC3F7`, враги `#EF5350` / `#FFCA28` / `#AB47BC`, нейтрал `#9E9E9E`, фон `#0B0E1A`. Обязателен режим для дальтоников. В оригинале была «Color Customization».
- Эффекты: вспышка при захвате, кольцо щита, пульсация при производстве, пунктир вейпоинта со стрелками.
- Звук: эмбиент-электроника (CC0/CC-BY), SFX отправки, захвата, победы, клика.

---

## C. UX-спецификация

### C.1. Экраны и переходы

```
Boot → MainMenu ─┬─ Campaign → GalaxySelect → LevelSelect → [Briefing] → Game
                 ├─ FreeBattle (настройки генератора) ─────────────────→ Game
                 ├─ Hotseat (игроки/цвета) ────────────────────────────→ Game
                 ├─ HowToPlay (интерактивный туториал, 5 шагов)
                 ├─ Skins/Stats
                 ├─ Settings
                 └─ Quit
Game ─ Esc → PauseMenu (Resume / Restart / Settings / Exit to menu)
Game → Victory (★★★, время, ходы, Next/Replay/Menu) | Defeat (Retry/Menu)
```

### C.2. Управление (десктоп)

| Действие | Мобильный оригинал | Десктоп |
|---|---|---|
| Выбрать звезду | tap | ЛКМ по своей звезде; Shift+ЛКМ — добавить в выделение; рамка ЛКМ-drag по пустому месту; Ctrl+A — все свои |
| Отправить флот | tap источник → tap цель | ЛКМ по цели при наличии выделения; вариант: drag от своей звезды к цели и отпустить |
| Процент отправки | кнопка процента | клавиши `1`–`4` = 25/50/75/100 %, колесо мыши при зажатом Shift; индикатор в HUD |
| Вейпоинт | touch & drag ✅ | **ПКМ-drag** от своей звезды к цели (в 1-й части был drag); ПКМ по звезде с вейпоинтом — снять |
| Апгрейд | меню звезды | двойной клик по своей звезде → радиальное меню (Щит/Произв.); хоткеи `Q` — щит, `E` — производство |
| Скорость игры | свайп по низу экрана ✅ | `+`/`-` или колесо над слайдером; `F` — сброс в 1× |
| Пауза | back-кнопка ✅ | `Space` — пауза (как в 1-й части) |
| Камера | pinch-zoom ✅ | колесо — zoom к курсору (0.5–2.0); СКМ-drag или WASD — pan; `Home` — вписать карту |
| Меню | back | `Esc` |
| Окно | — | F11 — полноэкранный режим; минимум 1280×720, stretch `canvas_items`, aspect `expand` |

### C.3. Wireframes

**Игровой HUD:**
```
┌───────────────────────────────────────────────────────────────┐
│ [II] 02:31   Уровень 1-7   ★ цели: ≤3:00 | ≤12 ходов   [⚙]   │
│                                                               │
│      (12)●─ ─ ─ ─ ─►(30)●          ○(8)                       │
│          ▲ вейпоинт                    · · ·▸ флот (14)       │
│   (45)◉ выделена              ●(22) враг                      │
│                    ○(5) нейтрал        ✦ аномалия 0:12        │
│                                                               │
│ [25%][50%][75%][■100%]   Ходы: 7   Силы: ▇▇▇▇▇▅▅▂ (бар игроков)│
│ ◄──────────── скорость 1.0× ─────────────►                    │
└───────────────────────────────────────────────────────────────┘
```

**Главное меню:** логотип по центру сверху; вертикальный список из 7 кнопок (Кампания, Свободная битва, Хотсит, Как играть, Скины/Статистика, Настройки, Выход); на фоне идёт демо-бой двух ИИ.

**LevelSelect:** сетка 6×5 карточек: номер, 0–3★, замок; сверху вкладки галактик; снизу «Пропусков: N».

**Victory:** модальное окно с анимацией (✅ в 2.1.2 была анимация окна победы): 3 звезды загораются последовательно, затем время, ходы, кнопки «Дальше» (Enter), «Ещё раз» (R), «Меню».

**Settings:** громкость (Master/Music/SFX), полноэкранный режим, VSync, масштаб UI (100–150 %), палитра для дальтоников, язык (RU/EN), «Сбросить прогресс» (в отзывах это просили).

### C.4. Обратная связь

| Событие | Визуал | Звук |
|---|---|---|
| Наведение на звезду | обводка + подсказка (имя, корабли, прод./с, апгрейд) | — |
| Выделение | пульсирующее кольцо | тихий клик |
| Отправка | линия-превью от источника к курсору, число отправляемых | «whoosh» |
| Захват | вспышка, смена цвета за 0.3 с, всплывающий «+звезда» | аккорд |
| Потеря звезды | красная вспышка, тряска 2 px | низкий тон |
| Недостаточно кораблей для апгрейда | мигание числа красным | «deny» |
| Последняя звезда врага | slow-mo 0.5× на 1 с | фанфары |

---

## D. Техническая спецификация (Godot 4.7.2)

### D.1. Версия
Последняя стабильная — **Godot 4.7.2**: по анонсу godotengine.org «Maintenance release: Godot 4.7.2» (18.08.2026) это патч, в котором «39 contributors submitted 57 fixes» и «no known incompatibilities with the previous Godot 4.7.1 release». Ветка 4.7 вышла 18.06.2026, 4.8 пока в бете. Ставьте 4.7.2 standard (не .NET), если выбираете GDScript.

### D.2. GDScript или C#

| Критерий | GDScript | C# (.NET) |
|---|---|---|
| Ваш опыт | новый, но простой (≈Python) | родной |
| Web-экспорт (itch.io в браузере) | ✅ | ❌ docs.godotengine.org («Exporting for the Web», «C# basics»): «Projects written in C# using Godot 4 currently cannot be exported to the web»; там же: «Godot 4 can only target WebGL 2.0 (using the Compatibility rendering method)» |
| Цикл агента | нет сборки; `--check-only` ловит ошибки за секунды | нужен dotnet build, плюс ошибки MSBuild |
| Тесты | GUT 9.7.1 (для 4.7.x), GdUnit4 | GdUnit4 (C# API) |
| Производительность | достаточна (сотни звёзд, тысячи кораблей при MultiMesh) | выше, но здесь не нужно |

**Рекомендация: GDScript со строгой типизацией** (`untyped_declaration = error`). Решает web-демо на itch и быстрый цикл «правка → проверка» для агента. C#-опыт пригодится в архитектуре: чистое ядро без Node, сервисы-автолоады, тесты. Если всё же выбрать C#, придётся отказаться от web и ставить .NET-сборку Godot и .NET SDK.

### D.3. Структура репозитория

```
Expansion-Game/
├─ CLAUDE.md                # правила для агента (см. E.3)
├─ docs/GDD.md, docs/UX.md, docs/refs/ (скрины оригинала — НЕ в билд)
├─ project.godot
├─ addons/gut/
├─ assets/{fonts,sfx,music,shaders,textures}/
├─ data/levels/galaxy1/L01.json …   # уровни — JSON (агенту проще, чем .tres)
├─ scenes/
│  ├─ main/Main.tscn          # корень + SceneRouter
│  ├─ menus/{MainMenu,LevelSelect,Settings,Pause,Result}.tscn
│  └─ game/{Game,StarView,FleetLayer,Hud}.tscn
├─ scripts/
│  ├─ core/   # ЧИСТАЯ логика: sim.gd, star_state.gd, fleet_state.gd, battle.gd, balance.gd, ai.gd, mapgen.gd
│  ├─ game/   # отображение и ввод: game.gd, star_view.gd, fleet_layer.gd, input_controller.gd, camera_rig.gd
│  ├─ autoload/ # events.gd, save_service.gd, settings_service.gd, audio_service.gd, scene_router.gd
│  └─ ui/
├─ tests/unit/ , tests/integration/
└─ tools/{run_checks.sh, run_checks.ps1, screenshot.gd, bot_playthrough.gd}
```

### D.4. Архитектура
- **Ядро `Sim` (RefCounted, без Node).** Состояние (`stars[]`, `fleets[]`, `players[]`) и `step(dt)` с фиксированным шагом 1/60 с, `dt_eff = dt * game_speed`. Команды `send(src_ids, dst, pct)`, `set_waypoint`, `upgrade`. Детерминированно (seed RNG), поэтому тестируется без сцены.
- **Отображение.** `Game.tscn` читает `Sim` каждый кадр. `StarView` (Node2D + `_draw()`/шейдер) — по одному на звезду. Флоты рисуются через `MultiMeshInstance2D` (один на игрока), чтобы тысячи кораблей шли одним draw call.
- **Автолоады:**

| Имя | Роль |
|---|---|
| `Events` | глобальные сигналы: `star_captured(id, owner)`, `game_over(winner)`, `fleet_sent` |
| `SaveService` | прогресс: `user://save.json` |
| `SettingsService` | настройки: `ConfigFile` → `user://settings.cfg` |
| `AudioService` | шины Master / Music / SFX |
| `SceneRouter` | переходы с фейдом |

- **State machine игры:** `LOADING → BRIEFING → PLAYING ⇄ PAUSED → (VICTORY | DEFEAT)` — enum и `match` в `game.gd`.
- **Ввод:** `InputMap`-действия (`select`, `command`, `waypoint`, `pause`, `speed_up`, `speed_down`, `pct_1..4`, `upgrade_shield`, `upgrade_prod`), их можно переназначить.

### D.5. Формат уровня (JSON)

```json
{
  "id": "g1_l07", "name": "Двойная звезда", "size": [1920, 1080], "seed": 7,
  "players": [{"id":1,"ai":false},{"id":2,"ai":true,"difficulty":"normal","aggression":0.6}],
  "stars": [
    {"id":0,"pos":[200,540],"size":"L","owner":1,"ships":30},
    {"id":1,"pos":[1720,540],"size":"L","owner":2,"ships":30},
    {"id":2,"pos":[960,300],"size":"M","owner":0,"ships":15}
  ],
  "anomalies": [{"pos":[960,780],"spawn_at":60,"duration":30,"effect":"bonus_ships"}],
  "challenges": {"time_s": 180, "max_moves": 12}
}
```
Сохранение: `{"version":1,"levels":{"g1_l07":{"stars":3,"best_time":142.5,"best_moves":9}},"skips":2,"skins":["default"]}`. Поле `version` нужно для миграций.

### D.6. Алгоритмы
- **Pathfinding не нужен**: полёт по прямой. 🔧 Опционально — облёт звёзд через steering.
- **Генератор карт.** Poisson-disk (минимальное расстояние 140 px), старты игроков максимально удалены друг от друга (или зеркальная симметрия для 2 игроков). Нейтральный гарнизон `= 5 + dist_to_nearest_start * k`. Проверка честности: разница суммарной «ценности» в радиусе R от стартов ≤ 10 %.
- **Ход** (для челленджа «эффективность») — одна команда отправки или вейпоинта. 🔧 Определение нужно проверить в оригинале.

### D.7. Рендер и производительность
- Renderer — **Compatibility** (нужен для web, хватает для 2D). Glow — HDR 2D + `WorldEnvironment` или шейдер ауры. Частицы — `CPUParticles2D` (безопаснее в Compatibility).
- Бюджет: 60 FPS при 60 звёздах и 3000 кораблях. Проверяется бот-прогоном через `Performance.get_monitor`.

### D.8. Экспорт
- Пресеты «Windows Desktop», «Linux», «macOS», «Web» в `export_presets.cfg` (закоммитить).
- CLI: `godot --headless --path . --export-release "Windows Desktop" build/win/Expansion.exe`.\[18\]
- Иконка и название — свои. macOS-сборку без подписи придётся открывать через «Открыть всё равно».

### D.9. Тестирование и проверки для агента

| Проверка | Команда |
|---|---|
| Импорт ассетов / кеш классов | `godot --headless --path . --import`\[18\] |
| Парс скрипта | `godot --headless --path . --check-only -s res://scripts/core/sim.gd` \[19\] |
| Юнит-тесты (GUT) | `godot --headless --path . -s addons/gut/gut_cmdln.gd -gdir=res://tests -gexit` (exit ≠ 0 при падении)\[20\] |
| Бот-прогон | `godot --headless --path . --fixed-fps 60 --quit-after 3600 -- --bot`\[21\] |
| Скриншот | **не в headless**: `godot --path . -s tools/screenshot.gd -- res://scenes/game/Game.tscn out.png` (на Linux через `xvfb-run -a`)\[22\] |

Важные грабли:
1. Godot возвращает exit 0 даже после `SCRIPT ERROR` (issue #71 в sinikebe/godot-launcher-template: при «SCRIPT ERROR: Parse Error» Godot «prints the error and exits 0»; см. также godotengine/godot #88055 — «SceneTree.quit() ignores given exit code with --script»). Скрипт `run_checks` должен грепать лог на `SCRIPT ERROR|Parse Error` и вызывать `get_tree().quit(1)` в боте при провале.
2. В headless симулированные клики не нажимают `Button`. UI-тесты гоняйте через xvfb или вручную, а ядро тестируйте без UI.\[23\]
3. GdUnit4 6.2.3 без `--ignoreHeadlessMode` завершается кодом 103. Это ещё одна причина взять GUT.\[20\]\[24\]

---

## E. Работа с Claude Code

### E.1. Окружение (Windows; на macOS и Linux аналогично)
1. Git, затем Godot 4.7.2 (zip). Положите в `C:\Tools\Godot\` и добавьте в PATH под именем `godot` (переименуйте exe или создайте `.cmd`-обёртку).
2. Claude Code: `irm https://claude.ai/install.ps1 | iex` (macOS/Linux: `curl -fsSL https://claude.ai/install.sh | bash`). Проверка: `claude --version`.\[25\]\[26\]
3. `git init Expansion-Game`, `.gitignore`: `.godot/`, `build/`. **Коммитить** `*.uid`, `*.import`, `export_presets.cfg`.
4. Опционально MCP: `claude mcp add godot -e GODOT_PATH="C:\Tools\Godot\godot.exe" -- npx @coding-solo/godot-mcp` (нужен Node 18+). Даёт запуск, остановку проекта и чтение debug-вывода.\[27\] Альтернативы со скриншотами и вводом в запущенную игру: Godot MCP Pro ($15 разово по странице на itch.io; на сайте вендора — «$15 one-time purchase · Lifetime updates»), GDAI MCP ($19 разово по сравнению в Erodenn/godot-mcp-runtime), signalcompose/godot-mcp. Проверка: `claude mcp list`.\[28\] MCP не обязателен: CLI-команд из D.9 достаточно.
5. В корне — `CLAUDE.md` (ниже), `docs/GDD.md` (разделы B и C этого документа), `docs/refs/` с вашими скринами.

### E.2. Как давать задачи
- Одна задача — один этап или подэтап. Формат: «Цель → файлы → критерии приёмки → команда проверки».
- Сначала план (Plan mode / «составь план, не пиши код»), потом реализация, потом `tools/run_checks` и коммит.
- Скрины-референсы перетаскивайте прямо в чат Claude Code или указывайте путь `docs/refs/xxx.png`.
- Когда агент повторяет ошибку дважды, добавьте правило в `CLAUDE.md`: документация Claude Code («How Claude remembers your project») называет поводом именно случай «Claude makes the same mistake a second time» и советует держать каждый файл «under 200 lines».

### E.3. Готовый CLAUDE.md

```markdown
# Expansion-Game — правила проекта
Godot 4.7.2 (standard), GDScript со строгой типизацией. Клон механик жанра «Galcon/Little Stars».
Спеки: docs/GDD.md (геймдизайн), docs/UX.md (экраны, управление). Баланс только в scripts/core/balance.gd.

## Архитектура
- scripts/core/* — чистая логика (RefCounted), БЕЗ Node/SceneTree; детерминизм через seed.
- scripts/game/*, scenes/* — только отображение и ввод, читают Sim.
- Глобальные сигналы — только через autoload Events.
- Уровни — JSON в data/levels; сохранения — user://save.json, настройки — user://settings.cfg.

## Правила кода
- Godot 4 синтаксис: @export, @onready, await (не yield). Всегда типы: `var x: int`, `-> void`. Табы.
- Сцены .tscn — минимальные; узлы предпочтительно создавать в коде (_ready). Не править вручную uid=, ext_resource id, .import, .godot/.
- Новый скрипт или ассет → запустить `godot --headless --path . --import`, закоммитить появившиеся *.uid.
- Никаких ассетов, имён и текстов оригинальной игры (Little Stars). Только CC0/свои.

## Проверка (обязательно перед "готово")
- `./tools/run_checks.sh` (Windows: `tools\run_checks.ps1`): import → check-only → GUT → bot 60 c.
- Godot возвращает 0 даже при SCRIPT ERROR — смотри вывод run_checks, он грепает ошибки.
- Новая логика в core → новый тест в tests/unit (GUT, файл test_*.gd).
- Визуальные изменения → `godot --path . -s tools/screenshot.gd -- <scene> docs/shots/<name>.png` и приложи путь.

## Git
- Маленькие коммиты, сообщение: "M<номер>: <что сделано>". Не коммитить build/ и .godot/.
```

### E.4. Типичные проблемы агентов с Godot

| Проблема | Профилактика |
|---|---|
| Битые `.tscn` (неверные `ext_resource`, `uid://`) | Собирать дерево в коде; если сцена нужна — создавать её через редактор или MCP |
| `.uid`-файлы не закоммичены → «invalid UID» | Правило в CLAUDE.md; `--import` после добавления файлов |
| API Godot 3 (`yield`, `KinematicBody2D`, `export var`) | Правило в CLAUDE.md; `--check-only` ловит |
| Ложная «зелёная» проверка (exit 0) | Грепать лог (D.9) |
| Попытка снять скриншот в headless | Только с рендером (xvfb / обычный запуск) |

---

## F. План реализации (milestones)

Оценка — ваше время (постановка задач, ревью, плейтест); агент пишет код.

| # | Этап | Критерии приёмки | Часы |
|---|---|---|---|
| M0 | Каркас: проект, папки, автолоады, GUT, run_checks, CLAUDE.md | `run_checks` зелёный, 1 тест-заглушка проходит | 3–4 |
| M1 | Ядро Sim: звёзды, производство, флоты, бой, победа | ≥15 юнит-тестов (бой, захват, лимит, сброс апгрейда); симуляция 2 ИИ-заглушек доходит до победы | 6–8 |
| M2 | Отрисовка и ввод: StarView, MultiMesh-флоты, выделение, отправка, %, камера | Можно пройти тестовый уровень мышью; 60 FPS при 3000 кораблей | 8–10 |
| M3 | Вейпоинты, апгрейды, скорость, пауза, HUD | Все действия из C.2 работают; хоткеи переназначаемы | 6–8 |
| M4 | ИИ трёх уровней | Hard обыгрывает Easy в ≥90 % из 50 headless-матчей (seed 1..50) | 6–8 |
| M5 | Уровни JSON, загрузчик, генератор Free Battle | 10 ручных уровней; генератор выдаёт честные карты (тест на баланс ≤10 %) | 6–8 |
| M6 | Меню, LevelSelect, результаты, 3★-челленджи, сохранения, настройки | Прогресс переживает перезапуск; миграция save v1 | 8–10 |
| M7 | Аномалии, скины, пропуски, хотсит, туториал | Туториал из 5 шагов проходится новичком без подсказок | 8–10 |
| M8 | Полировка: шейдеры, частицы, звук, музыка, анимации UI, локализация RU/EN | Чек-лист C.4 выполнен; громкости сохраняются | 8–12 |
| M9 | Экспорт Win/Linux/macOS/Web, иконка, страница itch | Билды запускаются на чистой машине; web-сборка на itch | 3–5 |

**Промпты** (вставлять по очереди; каждый заканчивается фразой «запусти tools/run_checks и покажи результат, затем закоммить»):

- **M0:** «Прочитай CLAUDE.md и docs/GDD.md. Создай каркас Godot 4.7 проекта по структуре из GDD §D.3: project.godot (Compatibility renderer, окно 1600×900, stretch canvas_items/expand), автолоады Events/SaveService/SettingsService/AudioService/SceneRouter (пустые с сигнатурами), установи GUT 9.7.1 в addons/gut, создай tools/run_checks.sh и .ps1 (import → check-only всех .gd → GUT → греп SCRIPT ERROR → ненулевой exit при ошибке) и один тест-заглушку.»
- **M1:** «Реализуй scripts/core: StarState, FleetState, Balance (значения из GDD §B.3), Battle.arrive, Sim.step(dt) с фиксированным шагом, Sim.send(src_ids, dst, pct), условие победы (B.1 п.6–7). Никаких Node. Напиши тесты: производство до лимита, бой равными силами, захват с остатком, сброс апгрейда при захвате, щит ×1.5, победа при отсутствии звёзд у врага.»
- **M2:** «Сделай scenes/game/Game.tscn: загрузка уровня из data/levels/test.json, StarView (круг+аура шейдером, число кораблей), флоты через MultiMeshInstance2D по игроку, InputController по таблице docs/UX.md §C.2, CameraRig (зум колесом к курсору 0.5–2.0, pan СКМ/WASD, Home). Сделай скриншот tools/screenshot.gd.»
- **M3:** «Добавь вейпоинты (ПКМ-drag, пунктир со стрелками, авто-пересылка), апгрейды (двойной клик → радиальное меню, Q/E), скорость 0.5–3.0× шаг 0.25, пауза Space, HUD по wireframe из docs/UX.md §C.3.»
- **M4:** «Реализуй scripts/core/ai.gd по GDD §B.4. Добавь tools/ai_tournament.gd: 50 headless-матчей Hard vs Easy, печать winrate, exit 1 если <90 %.»
- **M5:** «Загрузчик JSON-уровней со схемой из GDD §D.5 + валидация. Сгенерируй 10 обучающих уровней по нарастающей. Реализуй mapgen.gd (Poisson-disk, симметричные старты, тест честности).»
- **M6:** «Меню и флоу по docs/UX.md §C.1, LevelSelect (сетка 6×5), Victory/Defeat с последовательным появлением ★, SaveService (save.json c version), Settings (ConfigFile).»
- **M7:** «Аномалии (таймер, эффект bonus_ships), скины (открываются за ★), токены пропуска, хотсит (кнопка "Начать ход"), туториал из 5 шагов.»
- **M8:** «Полировка по таблице §C.4: частицы, glow, тряска, slow-mo финала, звуки, музыка с кроссфейдом, локализация CSV (RU/EN).»
- **M9:** «Создай export_presets.cfg для Windows/Linux/macOS/Web, иконку из assets/icon.svg, скрипт tools/build_all, проверь web-сборку локально (python -m http.server).»

---

## G. Ассеты и юридический аспект

| Ассет | Источник |
|---|---|
| Звёзды, корабли, UI-рамки | рисовать кодом и шейдерами (круги, треугольники); при желании Kenney «Space Shooter Redux», «UI Pack» (CC0) |
| Шрифт | Google Fonts (OFL): Orbitron для латиницы, Exo 2 для кириллицы |
| SFX | Kenney «Sci-fi Sounds», «Interface Sounds» (CC0); freesound.org (фильтр CC0); sfxr/jsfxr |
| Музыка | OpenGameArt (CC0/CC-BY, указывать автора) |
| Иконка/логотип | свой (SVG) |

Юридически (по праву США) правила и механики — захват звёзд, проценты, апгрейды — не охраняются. US Copyright Office (FL-108 «Copyright Registration of Games») формулирует: «Copyright does not protect the idea for a game, its name or title, or the method or methods for playing it». Название при этом может охраняться как товарный знак. **Графика, музыка (Trevor Golas), тексты, имена уровней («Galaxy Reborn», «Deep Cosmos»…), название «Little Stars» и иконка — охраняются.** Не используйте их даже как плейсхолдеры в публичном репозитории; держите референсы в `docs/refs/` вне билда и вне публичного git. Для публикации нужно своё название (например, «Expansion: Star Drift»), свой стиль и проверка товарного знака. При этом сам жанр давно занят Galcon и Auralux, так что это не юридическая, а маркетинговая проблема. Для itch и Steam добавьте в титры лицензии CC-BY-ассетов.

---

## H. Риски, открытые вопросы, чек-лист наблюдений

### H.1. Риски

| Риск | Вероятность | Митигация |
|---|---|---|
| Баланс «не тот» из-за отсутствия чисел оригинала | высокая | замеры по H.2; все числа в `balance.gd`; турнир ИИ |
| Агент ломает .tscn / UID | средняя | сцены в коде, `--import`, run_checks |
| Перегрузка экрана в поздних уровнях («THERE'S TOO MUCH GOING ON!» — отзыв к 1-й части) | средняя | агрегировать флот в «рой» с числом, лимит видимых кораблей |
| Паттерн «бесконечных догонялок» ИИ (жалоба на Reddit) | средняя | ИИ добивает слабые звёзды, таймаут ничьей |
| Скоуп-крип (162 уровня) | высокая | MVP = 30 уровней + генератор |

### H.2. Что проверить в оригинале самому

**Как снимать.** Android-телефон по USB → `scrcpy --record=lsflw2.mp4` (запись экрана на ПК). Либо Android Studio Emulator (лицензию игры через Play Store нужно купить, $1.99). Скриншоты: `adb exec-out screencap -p > shot.png`. Включите «Показывать касания» в режиме разработчика, чтобы на видео были видны жесты.

**Скрины в `docs/refs/`:**
- [ ] главное меню
- [ ] выбор галактики и уровня
- [ ] HUD в начале, середине и конце боя
- [ ] меню апгрейда
- [ ] вейпоинт
- [ ] пауза
- [ ] победа и поражение
- [ ] настройки
- [ ] экран «How to play» (все страницы — **текст туториала = первоисточник правил**)
- [ ] custom battle: все опции
- [ ] хотсит
- [ ] скины и статистика
- [ ] аномалия и чёрная звезда крупно

**Замеры (секундомер, покадрово в записи):**
- [ ] Производство: сколько кораблей за 10 с у звезды каждого размера; есть ли лимит; производят ли нейтралы.
- [ ] Скорость флота: время пролёта между двумя звёздами.
- [ ] Бой: 20 атакующих против 10 защитников без щита — остаток 10? Со щитом?
- [ ] Апгрейд: цена (сколько кораблей списалось), эффект (производство до/после за 10 с), число уровней.
- [ ] Процент отправки: доступные значения, где переключатель.
- [ ] Вейпоинт: отправляются ли накопленные корабли или только новые; цепочки вейпоинтов.
- [ ] Скорость игры: мин/макс/шаг (в отзывах есть 210 %, 220 %, 300 %).
- [ ] Челленджи: что считается «ходом», лимиты времени и ходов на 3–5 уровнях.
- [ ] Аномалия: когда появляется, сколько живёт (таймер), что даёт, как «взять».
- [ ] Чёрная звезда: где появляется, что означает обратный отсчёт.
- [ ] ИИ: время реакции на старте; атакует ли нейтралов первым; нападают ли ИИ друг на друга.
- [ ] Сложности: что меняется между Easy, Normal и Hard.
- [ ] Условия конца: учитываются ли флоты в полёте; есть ли таймаут.
- [ ] Число звёзд и игроков на уровнях 1-1, 1-10, 2-1, 3-18 (для кривой сложности).

### H.3. Ограничения этого отчёта
- Все числа в B.3 и B.4 — допущения, не данные оригинала. Подробный «How to play», полные патчноуты (bit.ly-ссылка) и правила аномалий и чёрных звёзд в открытом доступе найти не удалось.
- Сведения о версиях 1.x (сброс апгрейдов, эффект defense-апгрейда) взяты из старых патчноутов: в 2.x поведение могло измениться.
- Таймкодов видео нет: видео не просматривались. Данные об актуальных версиях GUT, GdUnit4 и о поведении headless частично взяты из сторонних технических блогов (ziva.sh, openredsoftware.com), а не из официальной документации. Перепроверьте при установке.

## Источники

1. [Little Stars 2.0 - Sci-fi Stra - Apps on Google Play](https://play.google.com/store/apps/details?id=com.mkarpenko.lsflw2)
2. [Galcon 2](https://en.wikipedia.org/wiki/Galcon_2)
3. [Little Stars 2.0 - Sci-fi Stra – Apps on Google Play](https://play.google.com/store/apps/details?id=com.mkarpenko.lsflw2&hl=en_GB&gl=US)
4. [Little Stars for Little Wars 2 App - App Store](https://apps.apple.com/us/app/little-stars-for-little-wars-2/id1397453494)
5. [Little Stars for Little Wars](https://www.kongregate.com/en/games/kendja/little-stars-for-little-wars)
6. [Little Stars for Little Wars 2 App - App Store](https://apps.apple.com/gb/app/little-stars-for-little-wars-2/id1397453494)
7. [\[strategy\] Little Stars for Little Wars 2](https://forums.androidcentral.com/threads/strategy-little-stars-for-little-wars-2.135357/)
8. [\[strategy\] Little Stars for Little Wars 2](https://forum.earlybird.club/threads/strategy-little-stars-for-little-wars-2.449360/)
9. [\[GAME\]\[2.1+\]\[RTS\] Little Stars for Little Wars 2](https://forum.xda-developers.com/t/game-2-1-rts-little-stars-for-little-wars-2.1356479/)
10. [Little Stars 2.0 - Sci-fi Stra Download](https://little-stars-for-little-wars-2.apps112.com/)
11. [What is Reddit's opinion of Little Stars for Little Wars 2.0?](https://redditfavorites.com/android_apps/little-stars-for-little-wars-2-0)
12. [Little Stars 2.0 - Sci-fi Stra](https://play.google.com/store/apps/details/Little_Stars_2_0_Sci_fi_Stra?id=com.mkarpenko.lsflw2&hl=en_IE)
13. [Little Stars 2.0 - Sci-fi Stra by Maxim Karpenko - more detailed information than App Store & Google Play by AppGrooves - Strategy Games - 2 Similar Apps & 7,224 Reviews](https://appgrooves.com/app/little-stars-for-little-wars-20-by-stefanxo-limited)
14. [Little Stars 2.0 - Sci-fi Stra - Apps on Google Play](https://play.google.com/store/apps/details?id=com.mkarpenko.lsflw2&hl=en_US)
15. [1.1-5 Little Stars For Little Wars 2.0 gameplay - YouTube](https://www.youtube.com/watch?v=SB15j3B9yy4)
16. [Little Stars for Little Wars 2 - Download](https://little-stars-for-little-wars-2-ios.apps112.com/)
17. [Little Stars 2.0 - Sci-fi Stra Achievements - Google Play - Exophase.com](https://www.exophase.com/game/little-stars-for-little-wars-2-android/achievements/)
18. [Godot from the command line - Northpier](https://northpier.eu/en/knowledge/godot/)
19. [Command line tutorial — Godot Engine (latest) documentation in English](https://docs.godotengine.org/en/latest/tutorials/editor/command_line_tutorial.html)
20. [How to run Godot unit tests from the command line with GUT and GdUnit4](https://www.openredsoftware.com/blog/run-godot-unit-tests-command-line/)
21. [How to automate playtesting in Godot: simulated input, bots, MCP servers and AI agents](https://ziva.sh/blogs/godot-automated-playtesting)
22. [How to take a screenshot of a Godot scene from the command line](https://www.openredsoftware.com/blog/godot-screenshot-command-line/)
23. [How to simulate keyboard and mouse input in GUT and GdUnit4 (tested on Godot 4.7.2) - DEV Community](https://dev.to/ziva/how-to-simulate-keyboard-and-mouse-input-in-gut-and-gdunit4-tested-on-godot-472-4c51)
24. [How to simulate keyboard and mouse input in GUT and GdUnit4 (tested on Godot 4.7.2)](https://ziva.sh/blogs/godot-gut-gdunit4-simulate-input)
25. [How to Install Claude Code on Mac, Windows, Linux (2026)](https://www.ai-toolbox.co/claude-management-and-productivity/how-to-install-claude-code-2026)
26. [Claude Code Native Installer: Skip Node.js Entirely](https://claudefa.st/blog/guide/native-installer)
27. [GitHub - Coding-Solo/godot-mcp: MCP server for interfacing with Godot game engine. Provides tools for launching the editor, running projects, and capturing debug output. · GitHub](https://github.com/Coding-Solo/godot-mcp)
28. [Godot MCP Setup with Claude Code: Step-by-Step Guide (2026)](https://godotawesome.com/godot-mcp-claude-code-setup/)
