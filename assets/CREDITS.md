# Ассеты Expansion: источники и лицензии

Из оригинальной игры Little Stars и её трейлера ничего не взято; подражания конкретным трекам нет.

## Собственные файлы

| Файл | Источник | Лицензия | Что это |
|---|---|---|---|
| `icon.svg` | собственная работа проекта | CC0 1.0 | иконка игры |
| `shaders/background.gdshader` | собственная работа проекта | CC0 1.0 | шейдер фона |
| `shaders/star_glow.gdshader` | собственная работа проекта | CC0 1.0 | шейдер свечения звезды |
| `shaders/galaxy_spiral.gdshader` | собственная работа проекта | CC0 1.0 | шейдер фона-спирали экрана галактики |

## Музыка (`assets/music/`)

| Файл | Название и автор | Источник | Лицензия | Изменения |
|---|---|---|---|---|
| `menu.ogg` | «Exploration Theme», Cleyton Kauffman (https://soundcloud.com/cleytonkauffman) | https://opengameart.org/content/exploration-theme (файл `exploration_theme.zip` → `Exploration Theme.wav`) | CC0 1.0 | усиление +7,10 дБ (−18 LUFS), перекодировано в Ogg Vorbis q5, метаданные убраны |
| `battle.ogg` | «Claimed by the Void» (loop), vitalezzz | https://opengameart.org/content/claimed-by-the-void (файл `claimed_by_the_void_loop.flac`) | CC0 1.0 | усиление −8,10 дБ (−18 LUFS), перекодировано в Ogg Vorbis q5, метаданные убраны |
| `finale.ogg` | «Space Battle», MintoDog | https://opengameart.org/content/space-battle (файл `space_battle_bpm130_0.ogg`) | CC0 1.0 | усиление −6,50 дБ (−18 LUFS), перекодировано в Ogg Vorbis q5, метаданные убраны |

CC0 не требует указания авторства; авторы названы из благодарности.
Все треки зациклены авторами, длина при перекодировании не меняется (в Godot включить `loop`).

## Звуковые эффекты (`assets/sfx/`)

Все сгенерированы `tools/sfx_gen/gen.py` (процедурный синтез, собственная работа проекта, CC0 1.0). −14 LUFS, WAV 44,1 кГц, 16 бит, моно.

| Файл | Источник | Лицензия | Что это |
|---|---|---|---|
| `select.wav` | сгенерировано `tools/sfx_gen/gen.py`, функция `select` | CC0 1.0 | двойной мягкий тон ля–ми, 0,14 с (W21: октавой ниже, без звона) |
| `send.wav` | сгенерировано `tools/sfx_gen/gen.py`, функция `send` | CC0 1.0 | мягкий тональный «пик» ми→соль, 0,16 с, быстрое затухание (W21: вместо шумового whoosh) |
| `capture.wav` | сгенерировано `tools/sfx_gen/gen.py`, функция `capture` | CC0 1.0 | арпеджио до мажор |
| `lose.wav` | сгенерировано `tools/sfx_gen/gen.py`, функция `lose` | CC0 1.0 | низкий тон со скольжением вниз |
| `deny.wav` | сгенерировано `tools/sfx_gen/gen.py`, функция `deny` | CC0 1.0 | два коротких низких гудка, мягкая атака (W21) |
| `victory.wav` | сгенерировано `tools/sfx_gen/gen.py`, функция `victory` | CC0 1.0 | фанфары |
| `defeat.wav` | сгенерировано `tools/sfx_gen/gen.py`, функция `defeat` | CC0 1.0 | нисходящий ход и ля-минорный аккорд |
| `click.wav` | сгенерировано `tools/sfx_gen/gen.py`, функция `click` | CC0 1.0 | клик интерфейса, 900→650 Гц (W21: ниже и мягче) |

## Пересборка

```powershell
python tools/sfx_gen/gen.py --music <папка с оригиналами>
```

Без `--music` пересоздаются только эффекты. Оригиналы треков в репозиторий не входят; `.zip` нужно предварительно распаковать, а `space_battle_bpm130_0.ogg` сохранить как `space_battle_bpm130.ogg`.

## Шрифты (`assets/fonts/`)

| Файл | Название и автор | Источник | Лицензия | Изменения |
|---|---|---|---|---|
| `Exo2-Variable.ttf` | Exo 2, The Exo 2 Project Authors (https://github.com/googlefonts/Exo-2.0) | https://github.com/google/fonts/tree/main/ofl/exo2 (файл `Exo2[wght].ttf`) | SIL OFL 1.1, текст — `assets/fonts/OFL.txt` | только переименован |
