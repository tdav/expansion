# W2-D2 → волна 3: звук

Ветка `x-/w2d2-audio-service-0ce4e0`, коммит `W2-D2`. run_checks exit 0, 27/27.

- `AudioService.play_music(&"menu"|&"battle"|&"finale")` пока никто не вызывает: это делают меню/игровая сцена W3.
- `play_sfx(&"select")` и эмит `Events.ui_click/deny/star_captured/fleet_sent/game_over` — тоже на вызывающей стороне.
- `set_bus_volume_db(&"Master"|&"Music"|&"SFX", db)`; ползунок 0..1 → `linear_to_db(v)`. Сохранение — W3-C.
- `project.godot`: добавлена секция `[audio]` (значение совпадает с дефолтом Godot — редактор может убрать строку при сохранении, это безвредно).
